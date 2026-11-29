// Held payments: DentPass holds the money until the session happens, then pays the host less the fee.
// Paying, check-in codes, "all good", problems and admin decisions, refunds, unpaid seats, late payments,
// payouts held after a change of InstaPay, and the races between them.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createClient } from '@supabase/supabase-js';

const URL = process.env.API_URL;
const ANON = process.env.ANON_KEY || process.env.PUBLISHABLE_KEY;
const SERVICE = process.env.SERVICE_ROLE_KEY || process.env.SECRET_KEY;
const opts = { auth: { persistSession: false, autoRefreshToken: false } };
const service = createClient(URL, SERVICE, opts);
const run = `${Date.now()}v14`;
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
    syndicate_no: '1', card_path: `${id}/c.jpg`, id_path: `${id}/i.jpg`, is_tester: true, ...extra,
  }).eq('id', id), name);
  return { c, id, name };
}
const post = async (host, fields) =>
  ok(await host.c.from('slots').insert({
    host_id: host.id, description: '', kind: 'observe', area: 'giza',
    address: 'Clinic 9', capacity: 3, price_egp: 1000, need_role: null, photo_paths: [],
    starts_at: inHours(48), ends_at: inHours(50), ...fields, title: `${fields.title} ${run}`,
  }).select().single(), `post ${fields.title}`);
const book = async (guest, slot) => ok(await guest.c.rpc('book_slot', { p_slot: slot.id, p_message: '' }), `${guest.name} books`);
const accept = async (host, b) => ok(await host.c.rpc('respond_booking', { p_booking: b.id, p_accept: true }), 'accept');
const booking = async (id) => ok(await service.from('bookings').select('*').eq('id', id).single(), 'booking');
const payment = async (id) => ok(await service.from('payments').select('*').eq('id', id).single(), 'payment');
const types = async (who) => ok(await service.from('notifications').select('type').eq('user_id', who.id), 'notes').map((n) => n.type);
const start = async (guest, b) => {
  const rows = ok(await guest.c.rpc('start_payment', { p_booking: b.id }), `${guest.name} starts paying`);
  return rows[0];
};
const gatewaySays = async (payId, amount) =>
  ok(await service.rpc('payment_succeeded', { p_payment: payId, p_ref: `ref-${payId}`, p_amount_egp: amount }), 'gateway');
const paid = async (guest, b) => {
  const p = await start(guest, b);
  assert.equal(await gatewaySays(p.payment_id, p.amount_egp), 'held');
  return p;
};
// The scheduled steps and moving time are done as the system (the service key)
const moveSlot = async (slot, startH, endH) =>
  ok(await service.from('slots').update({ starts_at: inHours(startH), ends_at: inHours(endH) }).eq('id', slot.id), 'move slot');
const jobs = async () => ok(await service.rpc('money_jobs', {}), 'money jobs');

test('Held payments', async () => {
  const admin = await member('admin', { is_admin: true });
  const host = await member('host', { instapay: 'host.v14@instapay' });
  const other = await member('otherhost', { instapay: 'other.v14@instapay' });
  const g = [];
  for (let i = 0; i < 7; i++) g.push(await member(`g${i}`, { instapay: `g${i}.v14@instapay` }));

  // ---- Switching on: only through the admin switch, and only once the gateway is set up (CI sets it)
  await fails(admin.c.from('app_settings').update({ payments_mode: 'held' }).eq('id', true), 'payments switch', 'no switching around the check');
  await fails(g[0].c.rpc('admin_set_payments_mode', { p_mode: 'held' }), 'admins only', 'members cannot switch');
  ok(await admin.c.rpc('admin_set_payments_mode', { p_mode: 'held' }), 'admin switches held payments on');
  ok(await service.from('app_settings').update({ fee_percent: 5 }).eq('id', true), 'fee 5%');

  try {
    // ---- Accepting opens a window to pay; nothing is revealed until it's paid
    const a = await post(host, { title: 'Implant day', starts_at: inHours(1.5), ends_at: inHours(3.5) });
    const b0 = await accept(host, await book(g[0], a));
    assert.equal(b0.pay_mode, 'held');
    assert.equal(b0.money, 'awaiting');
    assert.equal(b0.fee_egp, 50, '5% of 1000');
    assert.ok(new Date(b0.pay_due_at) <= new Date(a.starts_at), 'pay before the start');
    let seen = ok(await g[0].c.rpc('get_slot', { p_slot: a.id }), 'slot before paying')[0];
    assert.equal(seen.address, '', 'no address before paying');
    assert.equal(seen.host_phone, null, 'no phone before paying');
    assert.equal(seen.host_instapay, null, "the host's InstaPay isn't shown: you pay DentPass");
    assert.ok((await types(g[0])).includes('booking_accepted_pay'));
    await fails(g[0].c.rpc('mark_paid', { p_booking: b0.id }), 'pay in the app', 'no "I paid the host" in held mode');
    await fails(g[1].c.rpc('start_payment', { p_booking: b0.id }), 'not found', "no paying someone else's booking");
    await fails(g[0].c.rpc('payment_succeeded', { p_payment: b0.id, p_ref: 'x', p_amount_egp: 1000 }), 'permission|not find', 'members cannot say they paid');

    // A gateway reporting the wrong amount changes nothing
    const p1 = await start(g[0], b0);
    assert.equal(p1.amount_egp, 1000);
    assert.equal(await gatewaySays(p1.payment_id, 10), 'amount mismatch');
    assert.equal((await payment(p1.payment_id)).status, 'failed');
    assert.equal((await booking(b0.id)).money, 'awaiting');

    // Paying for real; the same message twice is harmless; a late "success" for the failed try is owed back
    const p2 = await start(g[0], b0);
    assert.equal(await gatewaySays(p2.payment_id, 1000), 'held');
    assert.equal(await gatewaySays(p2.payment_id, 1000), 'already', 'the gateway repeating itself');
    assert.equal(await gatewaySays(p1.payment_id, 1000), 'refund', 'a second payment goes back');
    assert.equal((await payment(p1.payment_id)).status, 'refund_due');
    assert.equal((await booking(b0.id)).money, 'held');
    assert.ok((await types(host)).includes('booking_paid'));
    await fails(g[0].c.rpc('start_payment', { p_booking: b0.id }), 'nothing to pay', 'no paying twice');
    seen = ok(await g[0].c.rpc('get_slot', { p_slot: a.id }), 'slot after paying')[0];
    assert.equal(seen.address, 'Clinic 9', 'address once paid');

    // ---- Check-in code: only the guest sees it; the host types it
    const code = ok(await g[0].c.rpc('my_checkin_code', { p_booking: b0.id }), 'my code');
    assert.match(code, /^\d{4}$/);
    assert.equal(ok(await host.c.rpc('my_checkin_code', { p_booking: b0.id }), 'host asks for the code'), null, "the host can't read it");
    const peek = await host.c.from('checkins').select('*');
    assert.ok(peek.error || peek.data.length === 0, "the host can't read the codes table");
    await fails(other.c.rpc('check_in', { p_booking: b0.id, p_code: code }), 'not your slot', 'only the host checks in');
    const wrong = code === '0000' ? '1111' : '0000';
    assert.equal(ok(await host.c.rpc('check_in', { p_booking: b0.id, p_code: wrong }), 'wrong code'), 'wrong');
    assert.equal(ok(await host.c.rpc('check_in', { p_booking: b0.id, p_code: code }), 'right code'), 'ok');
    assert.ok((await types(g[0])).includes('checked_in'));

    // "All good" only once it has started
    await fails(g[0].c.rpc('release_payment', { p_booking: b0.id }), 'not started', 'not before the start');
    await fails(g[0].c.rpc('report_problem', { p_booking: b0.id, p_reason: 'host_no_show' }), 'not started', 'no problem before the start');
    await moveSlot(a, -0.5, 1.5);
    await fails(host.c.rpc('release_payment', { p_booking: b0.id }), 'not found', 'only the guest releases');
    ok(await g[0].c.rpc('release_payment', { p_booking: b0.id }), 'guest: all good');
    assert.equal((await booking(b0.id)).money, 'released');
    const payout0 = ok(await service.from('payouts').select('*').eq('booking_id', b0.id).single(), 'payout');
    assert.deepEqual([payout0.gross_egp, payout0.fee_egp, payout0.net_egp], [1000, 50, 950], 'host gets 950, DentPass 50');
    assert.ok((await types(host)).includes('payment_released'));
    await fails(g[0].c.rpc('report_problem', { p_booking: b0.id, p_reason: 'other', p_note: 'changed my mind' }), 'nothing to report', 'no problem after "all good"');
    const { error: back } = await service.from('bookings').update({ money: 'held' }).eq('id', b0.id);
    assert.match(back?.message ?? '', /invalid money change/, 'even the system cannot take released money back');

    // Lockout after 5 wrong codes
    const lock = await post(host, { title: 'Lockout', starts_at: inHours(1), ends_at: inHours(2) });
    const bl = await accept(host, await book(g[1], lock));
    await paid(g[1], bl);
    const lcode = ok(await g[1].c.rpc('my_checkin_code', { p_booking: bl.id }), 'code');
    const bad = lcode === '9999' ? '8888' : '9999';
    const answers = [];
    for (let i = 0; i < 5; i++) answers.push(ok(await host.c.rpc('check_in', { p_booking: bl.id, p_code: bad }), 'guess'));
    assert.deepEqual(answers, ['wrong', 'wrong', 'wrong', 'wrong', 'locked'], '5 tries');
    assert.equal(ok(await host.c.rpc('check_in', { p_booking: bl.id, p_code: lcode }), 'right code after lockout'), 'locked', 'no more guessing');

    // ---- A problem: held until an admin decides
    const d = await post(host, { title: 'Disputed', starts_at: inHours(30), ends_at: inHours(32) });
    const bd = await accept(host, await book(g[2], d));
    const pd = await paid(g[2], bd);
    await moveSlot(d, -1, 1);
    await fails(g[2].c.rpc('report_problem', { p_booking: bd.id, p_reason: 'other', p_note: '' }), 'reason needed', 'say what happened');
    ok(await g[2].c.rpc('report_problem', { p_booking: bd.id, p_reason: 'host_no_show' }), 'host did not come');
    assert.equal((await booking(bd.id)).money, 'disputed');
    assert.ok((await types(host)).includes('payment_disputed'));
    assert.ok((await types(admin)).includes('dispute_opened'));
    ok(await host.c.rpc('dispute_reply', { p_booking: bd.id, p_note: 'I was there all day' }), 'host replies');
    await fails(host.c.rpc('dispute_reply', { p_booking: bd.id, p_note: 'again' }), 'already replied', 'one reply');
    await moveSlot(d, -30, -28);
    await jobs();
    assert.equal((await booking(bd.id)).money, 'disputed', 'a disputed payment is not released by the clock');
    const reqs = ok(await host.c.rpc('get_slot_requests', { p_slot: d.id }), 'host sees the problem');
    assert.equal(reqs[0].dispute_reason, 'host_no_show');
    await fails(host.c.rpc('admin_resolve_dispute', { p_booking: bd.id, p_outcome: 'host' }), 'admins only', 'hosts cannot decide');
    let money = ok(await admin.c.rpc('admin_money', {}), 'admin money');
    assert.ok(money.disputes.some((x) => x.booking_id === bd.id));
    ok(await admin.c.rpc('admin_resolve_dispute', { p_booking: bd.id, p_outcome: 'guest', p_note: 'no check-in' }), 'refund the guest');
    assert.equal((await booking(bd.id)).money, 'refund_due');
    assert.equal((await payment(pd.payment_id)).status, 'refund_due');
    const strikes = ok(await service.from('strikes').select('kind').eq('user_id', host.id), 'strikes');
    assert.equal(strikes.length, 1, 'a no-show counts against the host');
    await fails(admin.c.rpc('admin_mark_refund_sent', { p_payment: pd.payment_id, p_ref: 'x' }), 'reference needed', 'refunds need the transfer reference');
    ok(await admin.c.rpc('admin_mark_refund_sent', { p_payment: pd.payment_id, p_ref: 'IPN-778812' }), 'refund sent');
    assert.equal((await booking(bd.id)).money, 'refunded');
    assert.ok((await types(g[2])).includes('refund_sent'));
    await fails(admin.c.rpc('admin_mark_refund_sent', { p_payment: pd.payment_id, p_ref: 'IPN-778812' }), 'not due', 'no refunding twice');

    // ---- Nobody reports anything: released after the session + 24 hours
    const c = await post(host, { title: 'Quiet day', starts_at: inHours(20), ends_at: inHours(22) });
    const bc = await accept(host, await book(g[3], c));
    await paid(g[3], bc);
    await moveSlot(c, -10, -8);
    await jobs();
    assert.equal((await booking(bc.id)).money, 'held', 'not before the 24 hours');
    await moveSlot(c, -27, -25);
    await jobs();
    assert.equal((await booking(bc.id)).money, 'released');

    // ---- Not paid in time: the seat goes back
    const u = await post(host, { title: 'One seat', capacity: 1 });
    const bu = await accept(host, await book(g[4], u));
    await fails(g[5].c.rpc('book_slot', { p_slot: u.id, p_message: '' }), 'slot full', 'an unpaid seat is still held');
    ok(await service.from('bookings').update({ pay_due_at: inHours(-0.1) }).eq('id', bu.id), 'window passes');
    await fails(g[4].c.rpc('start_payment', { p_booking: bu.id }), 'payment window over', 'too late to pay');
    await jobs();
    const bu2 = await booking(bu.id);
    assert.deepEqual([bu2.status, bu2.cancelled_by, bu2.money], ['cancelled', 'system', 'none']);
    assert.ok((await types(g[4])).includes('payment_missed'));
    await book(g[5], u);

    // ---- Paid after cancelling (or after the seat went): owed back
    const f = await post(host, { title: 'Changed mind' });
    const bf = await accept(host, await book(g[6], f));
    const pf = await start(g[6], bf);
    ok(await g[6].c.rpc('cancel_booking', { p_booking: bf.id }), 'cancel before paying');
    assert.equal((await booking(bf.id)).money, 'none');
    assert.equal(await gatewaySays(pf.payment_id, 1000), 'refund', 'the money arrived after cancelling');
    money = ok(await admin.c.rpc('admin_money', {}), 'admin money');
    assert.ok(money.refunds.some((x) => x.id === pf.payment_id), 'admin sees the refund to send');

    // ---- Guests cancelling: in time → back; under 24 hours → to the host
    const e1 = await post(host, { title: 'Early cancel' });
    const be1 = await accept(host, await book(g[1], e1));
    await paid(g[1], be1);
    ok(await g[1].c.rpc('cancel_booking', { p_booking: be1.id }), 'cancel 2 days ahead');
    assert.equal((await booking(be1.id)).money, 'refund_due');
    const e2 = await post(host, { title: 'Late cancel', starts_at: inHours(5), ends_at: inHours(7) });
    const be2 = await accept(host, await book(g[3], e2));
    await paid(g[3], be2);
    ok(await g[3].c.rpc('cancel_booking', { p_booking: be2.id }), 'cancel 5 hours ahead');
    assert.equal((await booking(be2.id)).money, 'released', 'a late cancel is paid to the host');
    assert.ok(ok(await service.from('payouts').select('id').eq('booking_id', be2.id), 'payout').length === 1);

    // ---- The host cancels: everyone paid gets it back, unpaid seats just end
    const h = await post(other, { title: 'Host cancels' });
    const bh1 = await accept(other, await book(g[4], h));
    await paid(g[4], bh1);
    const bh2 = await accept(other, await book(g[5], h));
    ok(await other.c.rpc('cancel_slot', { p_slot: h.id, p_reason: 'emergency' }), 'host cancels');
    assert.equal((await booking(bh1.id)).money, 'refund_due');
    assert.equal((await booking(bh2.id)).money, 'none');
    assert.ok((await types(g[4])).includes('refund_coming'));

    // ---- Races: the gateway reports two payments for one booking at the same moment
    const r = await post(other, { title: 'Race' });
    const br = await accept(other, await book(g[2], r));
    const ra = await start(g[2], br);
    const rb = await start(g[2], br);
    const both = await Promise.all([ra, rb].map((p) =>
      service.rpc('payment_succeeded', { p_payment: p.payment_id, p_ref: `race-${p.payment_id}`, p_amount_egp: 1000 })));
    assert.deepEqual(both.map((x) => x.data).sort(), ['held', 'refund'], 'one holds the seat, the other goes back');
    // …and the guest cancels while the payment lands
    const r2 = await post(other, { title: 'Race 2' });
    const br2 = await accept(other, await book(g[6], r2));
    const rp = await start(g[6], br2);
    const [cancelled, landed] = await Promise.all([
      g[6].c.rpc('cancel_booking', { p_booking: br2.id }),
      service.rpc('payment_succeeded', { p_payment: rp.payment_id, p_ref: 'race2', p_amount_egp: 1000 }),
    ]);
    assert.ok(!cancelled.error && !landed.error, 'both go through');
    const after = await booking(br2.id);
    const rpState = (await payment(rp.payment_id)).status;
    assert.equal(after.status, 'cancelled');
    assert.ok(['none', 'refund_due'].includes(after.money) && rpState === 'refund_due', 'whichever came first, the money goes back');

    // ---- Payouts: held for 48 hours after the host changes their InstaPay
    ok(await host.c.from('profiles').update({ instapay: 'new.host.v14@instapay' }).eq('id', host.id), 'host changes InstaPay');
    assert.ok((await types(host)).includes('payout_details_changed'));
    await fails(admin.c.rpc('admin_mark_payout_sent', { p_payout: payout0.id, p_ref: 'IPN-1234' }), 'just changed', 'a new InstaPay waits 48 hours');
    ok(await service.from('profiles').update({ instapay_changed_at: inHours(-49) }).eq('id', host.id), '48 hours pass');
    await fails(host.c.rpc('admin_mark_payout_sent', { p_payout: payout0.id, p_ref: 'IPN-1234' }), 'admins only', 'hosts cannot mark their own payout');
    ok(await admin.c.rpc('admin_mark_payout_sent', { p_payout: payout0.id, p_ref: 'IPN-1234' }), 'payout sent');
    const sent = ok(await service.from('payouts').select('*').eq('id', payout0.id).single(), 'sent payout');
    assert.equal(sent.sent_to, 'new.host.v14@instapay');
    await fails(admin.c.rpc('admin_mark_payout_sent', { p_payout: payout0.id, p_ref: 'IPN-1234' }), 'not due', 'no paying out twice');
    const mine = ok(await host.c.rpc('host_payouts', {}), 'host payouts');
    assert.ok(mine.some((x) => x.id === payout0.id && x.status === 'sent'));
    assert.ok(ok(await g[0].c.rpc('host_payouts', {}), 'guest payouts').length === 0, "nobody sees someone else's payouts");

    // Monthly fees are for direct bookings only (held ones were taken from the payout)
    const stmt = ok(await host.c.rpc('host_statement', {}), 'statement');
    assert.equal(stmt.reduce((n, m) => n + m.fee_egp, 0), 0, 'nothing to settle monthly');

    // Money in flight: the account can't be deleted
    await fails(host.c.rpc('delete_my_account', {}), 'money pending', 'host with payouts due');
    await fails(g[1].c.rpc('delete_my_account', {}), 'money pending', 'guest owed a refund');

    // ---- Cover shifts stay direct (the host pays the person covering)
    const cover = await post(host, { title: 'Cover', kind: 'cover', need_role: 'dentist', capacity: 1 });
    const bcv = await accept(host, await book(g[5], cover));
    assert.equal(bcv.pay_mode, 'direct');
  } finally {
    ok(await admin.c.rpc('admin_set_payments_mode', { p_mode: 'direct' }), 'back to direct');
    ok(await service.from('app_settings').update({ fee_percent: 0 }).eq('id', true), 'fee back to 0');
  }

  // Back in direct mode, new acceptances are direct again (for anyone who isn't a tester)
  const plain = await member('plain', { is_tester: false });
  const z = await post(other, { title: 'Direct again' });
  const bz = await accept(other, await book(plain, z));
  assert.deepEqual([bz.pay_mode, bz.money], ['direct', 'none']);
});
