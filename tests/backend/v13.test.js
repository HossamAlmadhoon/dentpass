// Rules for cancelling and changing: hosts and guests, late cancellations, pauses, confirmations, refunds.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createClient } from '@supabase/supabase-js';

const URL = process.env.API_URL;
const ANON = process.env.ANON_KEY || process.env.PUBLISHABLE_KEY;
const SERVICE = process.env.SERVICE_ROLE_KEY || process.env.SECRET_KEY;
const opts = { auth: { persistSession: false, autoRefreshToken: false } };
const service = createClient(URL, SERVICE, opts);
const run = `${Date.now()}v13`;
const inHours = (h) => new Date(Date.now() + h * 36e5).toISOString();

function ok({ error, data }, step) {
  if (error) throw new Error(`${step}: ${error.message}`);
  return data;
}
async function fails(promise, text, step) {
  const { error } = await promise;
  assert.ok(error, `${step}: expected an error containing "${text}"`);
  assert.match(error.message, new RegExp(text, 'i'), step);
}
async function member(name, extra = {}) {
  const c = createClient(URL, ANON, opts);
  const { data, error } = await c.auth.signUp({ email: `${name}-${run}@example.com`, password: 'password123' });
  if (error) throw error;
  const id = data.user.id;
  ok(await service.from('profiles').update({
    full_name: `${name} ${run}`, phone: '01099990000', role: 'dentist', area: 'giza', status: 'approved',
    syndicate_no: '1', card_path: `${id}/c.jpg`, id_path: `${id}/i.jpg`, ...extra,
  }).eq('id', id), name);
  return { c, id, name };
}
const post = async (host, fields) =>
  ok(await host.c.from('slots').insert({
    host_id: host.id, title: `${fields.title} ${run}`, description: '', kind: 'observe', area: 'giza',
    address: 'Clinic 1', capacity: 3, price_egp: 500, need_role: null, photo_paths: [],
    starts_at: inHours(48), ends_at: inHours(50), ...fields, title: `${fields.title} ${run}`,
  }).select().single(), `post ${fields.title}`);
const book = async (guest, slot) => ok(await guest.c.rpc('book_slot', { p_slot: slot.id, p_message: '' }), `${guest.name} books`);
const accept = async (host, b) => ok(await host.c.rpc('respond_booking', { p_booking: b.id, p_accept: true }), 'accept');
const booking = async (id) => ok(await service.from('bookings').select('*').eq('id', id).single(), 'booking');
const types = async (who) => ok(await service.from('notifications').select('type').eq('user_id', who.id), 'notes').map((n) => n.type);

test('Rules for cancelling and changing', async () => {
  const host = await member('host');
  const admin = await member('admin', { is_admin: true });
  const [g1, g2, g3] = [await member('g1'), await member('g2'), await member('g3')];

  // ---- Once anyone has asked, a host cancels (with a reason) instead of deleting
  const a = await post(host, { title: 'Two days away' });
  const b1 = await book(g1, a);
  await accept(host, b1);
  ok(await g1.c.rpc('mark_paid', { p_booking: b1.id }), 'g1 paid');
  const b2 = await book(g2, a);
  await fails(host.c.from('slots').delete().eq('id', a.id), 'use cancel', 'no deleting once people asked');
  await fails(host.c.rpc('cancel_slot', { p_slot: a.id, p_reason: null }), 'reason needed', 'a reason is required');
  await fails(host.c.rpc('cancel_slot', { p_slot: a.id, p_reason: 'other', p_note: '' }), 'reason needed', '"other" needs a few words');
  await fails(host.c.from('slots').update({ cancelled_at: new Date().toISOString() }).eq('id', a.id), 'not allowed|permission', 'no cancelling around the rules');
  await fails(g1.c.rpc('cancel_slot', { p_slot: a.id, p_reason: 'patient' }), 'not your slot', "only the host cancels");
  ok(await host.c.rpc('cancel_slot', { p_slot: a.id, p_reason: 'patient', p_note: 'Patient postponed' }), 'host cancels');
  const after1 = await booking(b1.id);
  assert.equal(after1.status, 'cancelled');
  assert.equal(after1.cancelled_by, 'host');
  assert.equal(after1.refund_due, true, 'paid guest is owed a refund');
  assert.equal((await booking(b2.id)).refund_due, false, 'unpaid request owes nothing');
  assert.ok((await types(g1)).includes('slot_cancelled_by_host'));
  assert.ok((await types(g2)).includes('slot_cancelled_by_host'));
  assert.ok(!(await types(host)).some((t) => t.startsWith('strike_')), 'two days ahead is not late');
  const page = ok(await g1.c.rpc('get_slot', { p_slot: a.id }), 'cancelled slot')[0];
  assert.equal(page.cancel_reason, 'patient');
  assert.equal(page.cancel_note, 'Patient postponed');
  await fails(g3.c.rpc('book_slot', { p_slot: a.id, p_message: '' }), 'slot closed', 'no requests on a cancelled slot');
  await fails(host.c.from('slots').update({ is_open: true }).eq('id', a.id), 'slot cancelled', 'a cancelled slot stays cancelled');
  await fails(host.c.rpc('cancel_slot', { p_slot: a.id, p_reason: 'patient' }), 'slot cancelled', 'no cancelling twice');
  ok(await g1.c.rpc('confirm_refund', { p_booking: b1.id }), 'g1 got the money back');
  assert.ok((await booking(b1.id)).refunded_at);
  assert.ok((await types(host)).includes('refund_confirmed'));

  // A slot nobody asked for can still be deleted
  const empty = await post(host, { title: 'Nobody asked' });
  ok(await host.c.from('slots').delete().eq('id', empty.id), 'delete an empty slot');

  // ---- After acceptance: price and audience are locked; date/time/place can change once, and must be confirmed
  const c = await post(host, { title: 'Change me' });
  const cb = await book(g1, c);
  await accept(host, cb);
  const pending = await book(g2, c);
  await fails(host.c.from('slots').update({ price_egp: 900 }).eq('id', c.id), 'locked after acceptance', 'price locked');
  await fails(host.c.from('slots').update({ open_to: ['dentist'] }).eq('id', c.id), 'locked after acceptance', 'audience locked');
  ok(await host.c.from('slots').update({ title: `Better title ${run}`, description: 'More detail' }).eq('id', c.id), 'wording changes freely');
  ok(await host.c.from('slots').update({ starts_at: inHours(72), ends_at: inHours(74) }).eq('id', c.id), 'move it once');
  assert.equal((await booking(cb.id)).confirm_needed, true, 'accepted guest must confirm');
  assert.ok((await types(g1)).includes('slot_changed_confirm'));
  assert.ok((await types(g2)).includes('slot_updated'), 'people who only asked are told');
  await fails(host.c.from('slots').update({ address: 'Clinic 2' }).eq('id', c.id), 'only one change', 'one change only');
  ok(await g1.c.rpc('confirm_booking', { p_booking: cb.id }), 'g1 confirms');
  assert.equal((await booking(cb.id)).confirm_needed, false);
  assert.equal((await booking(pending.id)).status, 'pending');

  // A guest who doesn't confirm is released 12 hours before, free (and refunded if paid)
  const d = await post(host, { title: 'Release' });
  const db = await book(g3, d);
  await accept(host, db);
  ok(await g3.c.rpc('mark_paid', { p_booking: db.id }), 'g3 paid');
  ok(await host.c.from('slots').update({ starts_at: inHours(30), ends_at: inHours(32) }).eq('id', d.id), 'host moves it');
  ok(await service.from('slots').update({ starts_at: inHours(10), ends_at: inHours(12) }).eq('id', d.id), 'time passes: 10 hours to go');
  ok(await service.rpc('expire_requests'), 'job runs');
  const released = await booking(db.id);
  assert.equal(released.status, 'cancelled');
  assert.equal(released.cancelled_by, 'system');
  assert.equal(released.refund_due, true);
  assert.ok((await types(g3)).includes('booking_released'));

  // ---- The last 24 hours: nothing important changes
  const soon = await post(host, { title: 'Tonight', starts_at: inHours(10), ends_at: inHours(12) });
  await fails(host.c.from('slots').update({ starts_at: inHours(11), ends_at: inHours(13) }).eq('id', soon.id), 'too close to start', 'no moving it on the day');
  await fails(host.c.from('slots').update({ price_egp: 1 }).eq('id', soon.id), 'too close to start', 'no price change on the day');
  ok(await host.c.from('slots').update({ description: 'Bring loupes' }).eq('id', soon.id), 'wording is fine');

  // ---- Guests: late cancellations are recorded; three in 90 days pause new requests
  const late = [];
  for (let i = 0; i < 3; i++) {
    const s = await post(host, { title: `Late ${i}`, starts_at: inHours(5 + i), ends_at: inHours(6 + i) });
    const x = await book(g2, s);
    await accept(host, x);
    late.push({ s, x });
  }
  ok(await g2.c.rpc('cancel_booking', { p_booking: late[0].x.id }), 'late cancel 1');
  ok(await g2.c.rpc('cancel_booking', { p_booking: late[1].x.id }), 'late cancel 2');
  assert.ok((await types(g2)).includes('strike_guest'));
  ok(await g2.c.rpc('cancel_booking', { p_booking: late[2].x.id }), 'late cancel 3');
  assert.ok((await types(g2)).includes('paused_guest'));
  assert.ok((await types(admin)).includes('member_strike'), 'admins hear about it');
  const next = await post(host, { title: 'After pause' });
  await fails(g2.c.rpc('book_slot', { p_slot: next.id, p_message: '' }), 'booking paused', 'paused');
  const requests = ok(await host.c.rpc('get_slot_requests', { p_slot: late[0].s.id }), 'host sees the record');
  assert.equal(requests[0].late_cancels, 3);
  // A pending request cancelled at any time is not late; a guest released by a host change is not late either
  const g1Strikes = ok(await service.from('strikes').select('id').eq('user_id', g1.id), 'g1 strikes');
  assert.equal(g1Strikes.length, 0);

  // Admin reviews and lifts the pause
  const listed = ok(await admin.c.rpc('admin_members', { p_query: `g2 ${run}` }), 'admin list')[0];
  assert.equal(listed.paused, true);
  await fails(g2.c.rpc('admin_clear_strikes', { p_user: g2.id }), 'admins only', 'members cannot lift their own pause');
  ok(await admin.c.rpc('admin_clear_strikes', { p_user: g2.id }), 'admin lifts it');
  ok(await g2.c.rpc('book_slot', { p_slot: next.id, p_message: '' }), 'g2 can ask again');

  // ---- Hosts: two late cancellations in 90 days pause posting
  for (let i = 0; i < 2; i++) {
    const s = await post(host, { title: `Host late ${i}`, starts_at: inHours(8 + i), ends_at: inHours(9 + i) });
    await accept(host, await book(g1, s));
    ok(await host.c.rpc('cancel_slot', { p_slot: s.id, p_reason: 'emergency' }), `late host cancel ${i}`);
  }
  assert.ok((await types(host)).includes('strike_host'));
  assert.ok((await types(host)).includes('paused_host'));
  const { error: paused } = await host.c.from('slots').insert({
    host_id: host.id, title: `Blocked ${run}`, description: '', kind: 'observe', area: 'giza', address: 'x',
    capacity: 1, price_egp: 1, need_role: null, photo_paths: [], starts_at: inHours(50), ends_at: inHours(51),
  });
  assert.match(paused?.message ?? '', /posting paused/);
  const card = ok(await g1.c.rpc('get_member', { p_user: host.id }), 'host page')[0];
  assert.ok(card.host_cancelled >= 3, 'cancellations show on the host page');
  ok(await admin.c.rpc('admin_clear_strikes', { p_user: host.id }), 'admin lifts the host pause');
  await post(host, { title: 'Back' });
});
