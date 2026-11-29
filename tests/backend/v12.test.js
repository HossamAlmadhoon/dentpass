// The whole booking lifecycle with several hosts and guests at once:
// simultaneous requests and answers, double taps, allowed steps only, time rules, expiry,
// deleting accounts, fees, reviews.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createClient } from '@supabase/supabase-js';

const URL = process.env.API_URL;
const ANON = process.env.ANON_KEY || process.env.PUBLISHABLE_KEY;
const SERVICE = process.env.SERVICE_ROLE_KEY || process.env.SECRET_KEY;
const opts = { auth: { persistSession: false, autoRefreshToken: false } };
const service = createClient(URL, SERVICE, opts);
const run = `${Date.now()}v12`;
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
async function member(name, role = 'dentist') {
  const c = createClient(URL, ANON, opts);
  const { data, error } = await c.auth.signUp({ email: `${name}-${run}@example.com`, password: 'password123' });
  if (error) throw error;
  const id = data.user.id;
  ok(await service.from('profiles').update({
    full_name: `${name} ${run}`, phone: '01099990000', role, area: 'giza', status: 'approved',
    syndicate_no: '1', card_path: `${id}/c.jpg`, id_path: `${id}/i.jpg`,
  }).eq('id', id), name);
  return { c, id, name };
}
const post = async (host, fields) =>
  ok(await host.c.from('slots').insert({
    host_id: host.id, title: `${fields.title ?? 'Slot'} ${run}`, description: '', kind: 'observe', area: 'giza',
    address: 'Clinic 1', capacity: 2, price_egp: 500, need_role: null, photo_paths: [],
    starts_at: inHours(6), ends_at: inHours(8), ...fields,
  }).select().single(), `post ${fields.title ?? ''}`);
const statusOf = async (id) => ok(await service.from('bookings').select('status').eq('id', id).single(), 'status').status;
const notesOf = async (who, type) =>
  ok(await service.from('notifications').select('type, slot_id, booking_id').eq('user_id', who.id).eq('type', type), `notes ${type}`);
const moveToPast = async (slotId) =>
  ok(await service.from('slots').update({ starts_at: inHours(-3), ends_at: inHours(-1) }).eq('id', slotId), 'slot took place');

test('Booking lifecycle with many members', async () => {
  const [hostA, hostB] = [await member('hostA'), await member('hostB')];
  const guests = [];
  for (let i = 0; i < 5; i++) guests.push(await member(`guest${i}`));
  const nurses = [await member('nurse0', 'assistant'), await member('nurse1', 'assistant'), await member('nurse2', 'assistant')];

  // ---- Five people ask for two seats at the same moment: exactly two get in
  const seats = await post(hostA, { title: 'Two seats' });
  const tries = await Promise.all(guests.map((g) => g.c.rpc('book_slot', { p_slot: seats.id, p_message: '' })));
  const won = tries.filter((r) => !r.error);
  assert.equal(won.length, 2, 'only as many requests as seats');
  for (const r of tries.filter((r) => r.error)) assert.match(r.error.message, /slot full/);

  // The host accepts both at the same moment: both go through, no seat counted twice
  const [w0, w1] = won.map((r) => r.data.id);
  const answers = await Promise.all([w0, w1].map((id) => hostA.c.rpc('respond_booking', { p_booking: id, p_accept: true })));
  assert.ok(answers.every((r) => !r.error), 'both accepted');
  const taken = ok(await guests[0].c.rpc('get_slot', { p_slot: seats.id }), 'slot')[0].taken;
  assert.equal(taken, 2);

  // ---- Three nurses offer for one shift; the host taps accept on all three at once: one wins
  const shift = await post(hostB, { title: 'Shift', kind: 'cover', need_role: 'assistant', capacity: 1 });
  const offers = [];
  for (const n of nurses) offers.push(ok(await n.c.rpc('book_slot', { p_slot: shift.id, p_message: '' }), `${n.name} offers`).id);
  const accepts = await Promise.all(offers.map((id) => hostB.c.rpc('respond_booking', { p_booking: id, p_accept: true })));
  assert.equal(accepts.filter((r) => !r.error).length, 1, 'one nurse gets the shift');
  for (const r of accepts.filter((r) => r.error)) assert.match(r.error.message, /slot full/);

  // ---- Double taps change nothing
  const course = await post(hostB, { title: 'Course', kind: 'course', capacity: 5 });
  const g = guests[4];
  const twice = await Promise.all([1, 2].map(() => g.c.rpc('book_slot', { p_slot: course.id, p_message: '' })));
  assert.equal(twice.filter((r) => !r.error).length, 1, 'one request from a double tap');
  const myReq = twice.find((r) => !r.error).data.id;
  ok(await hostB.c.rpc('respond_booking', { p_booking: myReq, p_accept: true }), 'accept course');
  const paidTwice = await Promise.all([1, 2].map(() => g.c.rpc('mark_paid', { p_booking: myReq })));
  assert.ok(paidTwice.every((r) => !r.error));
  assert.equal(paidTwice[0].data.paid_at, paidTwice[1].data.paid_at, 'paid once');
  await fails(hostB.c.rpc('respond_booking', { p_booking: myReq, p_accept: false }), 'already answered', 'no answering twice');

  // ---- Only the allowed steps
  const chair = await post(hostA, { title: 'Chair', kind: 'rent', capacity: 1, open_to: ['dentist'] });
  const r1 = ok(await guests[2].c.rpc('book_slot', { p_slot: chair.id, p_message: '' }), 'ask for chair');
  ok(await guests[2].c.rpc('cancel_booking', { p_booking: r1.id }), 'change of mind');
  await fails(hostA.c.rpc('respond_booking', { p_booking: r1.id, p_accept: true }), 'already answered', 'no accepting a cancelled request');
  await fails(guests[2].c.rpc('cancel_booking', { p_booking: r1.id }), 'cannot cancel', 'no cancelling twice');
  const r2 = ok(await guests[2].c.rpc('book_slot', { p_slot: chair.id, p_message: 'again' }), 'ask again');
  assert.equal(r2.id, r1.id, 'same booking, asked again');
  ok(await hostA.c.rpc('respond_booking', { p_booking: r2.id, p_accept: false }), 'host declines');
  await fails(guests[2].c.rpc('cancel_booking', { p_booking: r2.id }), 'cannot cancel', 'no cancelling a declined request');
  ok(await guests[2].c.rpc('book_slot', { p_slot: chair.id, p_message: 'please' }), 'ask after a decline');
  // A seat that guest 2 doesn't hold (who won the race above is random)
  const notMine = tries.find((r, i) => !r.error && i !== 2).data.id;
  await fails(guests[2].c.rpc('cancel_booking', { p_booking: notMine }), 'not found', "no cancelling someone else's booking");
  const { error: direct } = await service.from('bookings').update({ status: 'pending' }).eq('id', w0);
  assert.match(direct?.message ?? '', /invalid status change/, 'even the system cannot skip steps (accepted → pending)');

  // ---- Edits: not into the past, not below accepted
  await fails(hostA.c.from('slots').update({ starts_at: inHours(-5), ends_at: inHours(-4) }).eq('id', seats.id), 'time in the past', 'no moving into the past');
  await fails(hostA.c.from('slots').update({ capacity: 1 }).eq('id', seats.id), 'capacity below accepted', 'no dropping accepted people');

  // ---- Once a slot has taken place
  const watch = await post(hostA, { title: 'Watch', capacity: 3 });
  const acc = ok(await guests[0].c.rpc('book_slot', { p_slot: watch.id, p_message: '' }), 'request 1');
  const pend = ok(await guests[1].c.rpc('book_slot', { p_slot: watch.id, p_message: '' }), 'request 2');
  ok(await hostA.c.rpc('respond_booking', { p_booking: acc.id, p_accept: true }), 'accept 1');
  await moveToPast(watch.id);
  await fails(guests[0].c.rpc('cancel_booking', { p_booking: acc.id }), 'already started', 'no cancelling after it happened');
  await fails(hostA.c.rpc('respond_booking', { p_booking: pend.id, p_accept: true }), 'already started', 'no accepting after it started');
  await fails(hostA.c.from('slots').update({ price_egp: 1 }).eq('id', watch.id), 'already started', 'no rewriting the price');
  ok(await hostA.c.from('slots').update({ description: 'Thanks for coming' }).eq('id', watch.id), 'wording can still change');
  await fails(hostA.c.from('slots').delete().eq('id', watch.id), 'slot already happened', 'no deleting what took place');
  await fails(guests[3].c.rpc('book_slot', { p_slot: watch.id, p_message: '' }), 'slot closed', 'no new requests');

  // Unanswered requests expire, and the person hears about it
  ok(await service.rpc('expire_requests'), 'expiry job');
  assert.equal(await statusOf(pend.id), 'expired');
  assert.equal((await notesOf(guests[1], 'booking_expired')).filter((n) => n.booking_id === pend.id).length, 1);
  assert.equal(await statusOf(acc.id), 'accepted', 'accepted bookings stay');
  ok(await service.rpc('expire_requests'), 'expiry job again');
  assert.equal((await notesOf(guests[1], 'booking_expired')).filter((n) => n.booking_id === pend.id).length, 1, 'told once');

  // Reviews: both sides once it's over; nobody else
  ok(await guests[0].c.rpc('submit_review', { p_booking: acc.id, p_stars: 5, p_comment: 'Great' }), 'guest rates host');
  ok(await hostA.c.rpc('submit_review', { p_booking: acc.id, p_stars: 4, p_comment: 'On time' }), 'host rates guest');
  await fails(guests[1].c.rpc('submit_review', { p_booking: acc.id, p_stars: 1, p_comment: '' }), 'not your booking', 'outsiders cannot rate');
  ok(await guests[0].c.rpc('submit_review', { p_booking: acc.id, p_stars: 4, p_comment: 'Changed my mind' }), 'rating again updates it');
  const ratings = ok(await service.from('reviews').select('id').eq('booking_id', acc.id), 'reviews');
  assert.equal(ratings.length, 2, 'one review each way');

  // Fees: a month can only be marked paid once it's over
  const thisMonth = new Date().toISOString().slice(0, 7) + '-01';
  await fails(hostA.c.rpc('mark_fees_paid', { p_month: thisMonth }), 'month not over', 'not before the month ends');

  // ---- Deleting accounts tells the people affected
  const later = await post(hostB, { title: 'Later', capacity: 3 });
  const gb = ok(await guests[3].c.rpc('book_slot', { p_slot: later.id, p_message: '' }), 'guest books later slot');
  ok(await hostB.c.rpc('respond_booking', { p_booking: gb.id, p_accept: true }), 'accepted');
  const leaving = guests[3];
  ok(await leaving.c.rpc('delete_my_account'), 'guest deletes account');
  assert.ok((await notesOf(hostB, 'booking_cancelled')).some((n) => n.slot_id === later.id), 'host told the guest cancelled');

  const g2 = ok(await guests[2].c.rpc('book_slot', { p_slot: later.id, p_message: '' }), 'another guest books');
  ok(await hostB.c.rpc('respond_booking', { p_booking: g2.id, p_accept: true }), 'accepted');
  await moveToPast(shift.id); // hostB also has a shift that took place
  ok(await hostB.c.rpc('delete_my_account'), 'host deletes account, past slots included');
  assert.ok((await notesOf(guests[2], 'slot_cancelled')).length >= 1, 'guest told the slot is cancelled');
  const gone = ok(await service.from('slots').select('id').eq('host_id', hostB.id), 'host slots');
  assert.equal(gone.length, 0);
});
