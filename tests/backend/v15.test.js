// Test accounts (fake payments only between two testers) and check-in codes for every accepted booking.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createClient } from '@supabase/supabase-js';

const URL = process.env.API_URL;
const ANON = process.env.ANON_KEY || process.env.PUBLISHABLE_KEY;
const SERVICE = process.env.SERVICE_ROLE_KEY || process.env.SECRET_KEY;
const opts = { auth: { persistSession: false, autoRefreshToken: false } };
const service = createClient(URL, SERVICE, opts);
const run = `${Date.now()}v15`;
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
    host_id: host.id, description: '', kind: 'observe', area: 'giza', address: 'Clinic 5', capacity: 3,
    price_egp: 700, need_role: null, photo_paths: [], starts_at: inHours(48), ends_at: inHours(50),
    ...fields, title: `${fields.title} ${run}`,
  }).select().single(), `post ${fields.title}`);
const book = async (guest, slot) => ok(await guest.c.rpc('book_slot', { p_slot: slot.id, p_message: '' }), `${guest.name} books`);
const accept = async (host, b) => ok(await host.c.rpc('respond_booking', { p_booking: b.id, p_accept: true }), 'accept');

test('Testers and check-in codes', async () => {
  const admin = await member('admin', { is_admin: true });
  const host = await member('host');
  const guest = await member('guest');
  const t1 = await member('tester1');
  const t2 = await member('tester2');

  // ---- Only admins mark testers
  await fails(t1.c.from('profiles').update({ is_tester: true }).eq('id', t1.id).select(), 'permission', 'no marking myself');
  await fails(t1.c.rpc('admin_set_tester', { p_user: t1.id, p_on: true }), 'admins only', 'members cannot');
  ok(await admin.c.rpc('admin_set_tester', { p_user: t1.id, p_on: true }), 'admin marks tester 1');
  ok(await admin.c.rpc('admin_set_tester', { p_user: t2.id, p_on: true }), 'admin marks tester 2');
  const listed = ok(await admin.c.rpc('admin_members', { p_query: 'tester1' }), 'members list');
  assert.equal(listed[0].is_tester, true);

  // ---- Direct bookings get a check-in code too
  const a = await post(host, { title: 'Direct', starts_at: inHours(1), ends_at: inHours(3) });
  const pending = await book(guest, a);
  assert.equal(ok(await guest.c.rpc('my_checkin_code', { p_booking: pending.id }), 'code while pending'), null, 'no code before acceptance');
  const b = await accept(host, pending);
  assert.deepEqual([b.pay_mode, b.money], ['direct', 'none']);
  const code = ok(await guest.c.rpc('my_checkin_code', { p_booking: b.id }), 'code');
  assert.match(code, /^\d{4}$/);
  assert.equal(ok(await host.c.rpc('my_checkin_code', { p_booking: b.id }), 'host asks'), null, "the host can't read it");
  const wrong = code === '0000' ? '1111' : '0000';
  assert.equal(ok(await host.c.rpc('check_in', { p_booking: b.id, p_code: wrong }), 'wrong'), 'wrong');
  assert.equal(ok(await host.c.rpc('check_in', { p_booking: b.id, p_code: code }), 'right'), 'ok');
  const reqs = ok(await host.c.rpc('get_slot_requests', { p_slot: a.id }), 'requests');
  assert.ok(reqs[0].checked_in_at, 'the host sees who came');
  assert.equal(ok(await guest.c.rpc('my_checkin_code', { p_booking: b.id }), 'after check-in'), null, 'code gone once used');
  const notes = ok(await service.from('notifications').select('type').eq('user_id', guest.id), 'notes').map((n) => n.type);
  assert.ok(notes.includes('checked_in'));
  // Too early: check-in opens 3 hours before
  const later = await post(host, { title: 'Later' });
  const bl = await accept(host, await book(guest, later));
  const lcode = ok(await guest.c.rpc('my_checkin_code', { p_booking: bl.id }), 'code');
  await fails(host.c.rpc('check_in', { p_booking: bl.id, p_code: lcode }), 'not now', 'not two days early');

  // ---- Two testers: held payments with the test gateway, even while held payments are off
  const s = await post(t1, { title: 'Tester slot' });
  const tb = await accept(t1, await book(t2, s));
  assert.deepEqual([tb.pay_mode, tb.money], ['held', 'awaiting']);
  assert.equal(ok(await t2.c.rpc('my_checkin_code', { p_booking: tb.id }), 'code before paying'), null, 'code shows once paid');
  const pay = ok(await t2.c.rpc('start_payment', { p_booking: tb.id }), 'tester pays')[0];
  assert.equal(pay.provider, 'test');
  assert.equal(ok(await service.rpc('payment_succeeded', { p_payment: pay.payment_id, p_ref: 'x', p_amount_egp: 700 }), 'paid'), 'held');
  assert.match(ok(await t2.c.rpc('my_checkin_code', { p_booking: tb.id }), 'code after paying'), /^\d{4}$/);
  const money = ok(await admin.c.rpc('admin_money', {}), 'admin money');
  assert.equal(money.held_egp, 0, 'test money is not counted as held');

  // A tester with a real member: normal rules (direct while held payments are off)
  const mixed = await accept(t1, await book(guest, s));
  assert.equal(mixed.pay_mode, 'direct');

  // A test payment for anyone else is refused, even if one is forced in
  const fake = ok(await service.from('payments').insert({
    booking_id: b.id, slot_id: a.id, guest_id: guest.id, host_id: host.id, amount_egp: 700, provider: 'test',
  }).select().single(), 'forced test payment');
  assert.equal(ok(await service.rpc('payment_succeeded', { p_payment: fake.id, p_ref: 'y', p_amount_egp: 700 }), 'refused'), 'not a tester');
  assert.equal(ok(await service.from('payments').select('status').eq('id', fake.id).single(), 'status').status, 'failed');

  // With held payments on for everyone but no real gateway, real members can't fall onto the test gateway
  ok(await admin.c.rpc('admin_set_payments_mode', { p_mode: 'held' }), 'held on');
  try {
    const r = await post(host, { title: 'Real member held' });
    const rb = await accept(host, await book(guest, r));
    assert.equal(rb.pay_mode, 'held');
    await fails(guest.c.rpc('start_payment', { p_booking: rb.id }), 'payments not set up', 'no test gateway for real members');
  } finally {
    ok(await admin.c.rpc('admin_set_payments_mode', { p_mode: 'direct' }), 'held off');
  }
});
