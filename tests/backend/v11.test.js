// Security: internal functions closed, columns locked, limits per person, files private, push only to real services.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createClient } from '@supabase/supabase-js';

const URL = process.env.API_URL;
const ANON = process.env.ANON_KEY || process.env.PUBLISHABLE_KEY;
const SERVICE = process.env.SERVICE_ROLE_KEY || process.env.SECRET_KEY;
const opts = { auth: { persistSession: false, autoRefreshToken: false } };
const service = createClient(URL, SERVICE, opts);
const run = `${Date.now()}v11`;
const inHours = (h) => new Date(Date.now() + h * 36e5).toISOString();
const IMAGE = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==', 'base64');

function ok({ error, data }, step) {
  if (error) throw new Error(`${step}: ${error.message}`);
  return data;
}
async function denied(promise, step) {
  const { error, data } = await promise;
  const empty = Array.isArray(data) && data.length === 0;
  assert.ok(error || empty, `${step}: should be refused`);
}
async function member(name, verified = true) {
  const c = createClient(URL, ANON, opts);
  const { data, error } = await c.auth.signUp({ email: `${name}-${run}@example.com`, password: 'password123' });
  if (error) throw error;
  const id = data.user.id;
  ok(await service.from('profiles').update({
    full_name: `${name} ${run}`, phone: '01099990000', role: 'dentist', area: 'giza',
    ...(verified ? { status: 'approved', syndicate_no: '1', card_path: `${id}/c.jpg`, id_path: `${id}/i.jpg` } : {}),
  }).eq('id', id), name);
  return { c, id };
}

test('Security', async () => {
  const anon = createClient(URL, ANON, opts);
  const a = await member('a');
  const b = await member('b', false);

  // Internal functions can't be called by anyone from outside
  for (const [fn, args] of [
    ['notify', { p_user: b.id, p_type: 'booking_accepted', p_slot: null, p_booking: null }],
    ['send_reminders', {}],
    ['throttle', { p_kind: 'x', p_max: 1, p_window: '1 day' }],
    ['slot_taken', { p_slot: a.id }],
  ]) {
    await denied(anon.rpc(fn, args), `signed out: ${fn}`);
    await denied(a.c.rpc(fn, args), `member: ${fn}`);
  }
  const fake = ok(await service.from('notifications').select('id').eq('user_id', b.id).eq('type', 'booking_accepted'), 'no fake notification');
  assert.equal(fake.length, 0);

  // Signed out: nothing readable, only a shared slot's basics
  for (const table of ['profiles', 'slots', 'bookings', 'notifications', 'reviews', 'reports', 'app_settings', 'push_subscriptions', 'fee_settlements', 'slot_alerts', 'rate_events']) {
    await denied(anon.from(table).select('*').limit(1), `signed out reads ${table}`);
  }
  await denied(anon.rpc('get_feed', {}), 'signed out feed');

  // Members can't read other people's private rows
  await denied(a.c.from('profiles').select('phone').eq('id', b.id), "someone else's phone");
  await denied(a.c.from('push_subscriptions').select('*').eq('user_id', b.id), "someone else's devices");
  await denied(a.c.from('rate_events').select('*'), 'limits table');

  // Bookkeeping columns are locked
  await denied(b.c.from('profiles').update({ status_before_suspension: 'approved' }).eq('id', b.id).select(), 'set status before suspension');
  await denied(b.c.from('profiles').update({ is_admin: true }).eq('id', b.id).select(), 'make myself admin');
  await denied(b.c.from('profiles').update({ status: 'approved' }).eq('id', b.id).select(), 'approve myself');
  await denied(b.c.from('profiles').update({ phone: '<script>' }).eq('id', b.id).select(), 'phone must be a number');
  await denied(b.c.from('profiles').update({ id_path: `${a.id}/national_id.jpg` }).eq('id', b.id).select(), "point my profile at someone else's ID");
  await denied(b.c.from('profiles').update({ avatar_path: `${a.id}/avatar.jpg` }).eq('id', b.id).select(), "use someone else's photo");
  const s = ok(await a.c.from('slots').insert({
    host_id: a.id, title: `Sec ${run}`, description: '', kind: 'observe', area: 'giza', address: 'x',
    capacity: 2, price_egp: 100, need_role: null, photo_paths: [], starts_at: inHours(4), ends_at: inHours(5),
  }).select().single(), 'post');
  await denied(a.c.from('slots').update({ host_id: b.id }).eq('id', s.id).select(), 'give my slot to someone else');
  await denied(a.c.from('slots').update({ photo_paths: [`${b.id}/x.jpg`] }).eq('id', s.id).select(), "use someone else's photos");
  await denied(b.c.from('slots').select('address').eq('id', s.id), "read a slot's address directly");
  await denied(b.c.from('slots').update({ title: 'Hacked' }).eq('id', s.id).select(), "edit someone else's slot");
  ok(await b.c.rpc('book_slot', { p_slot: s.id, p_message: '' }), 'book');
  const note = ok(await a.c.from('notifications').select('id').eq('user_id', a.id).limit(1).single(), 'my notification');
  await denied(a.c.from('notifications').update({ type: 'verification_approved' }).eq('id', note.id).select(), 'change a notification');
  ok(await a.c.from('notifications').update({ read: true }).eq('id', note.id), 'mark read still works');
  await denied(b.c.from('bookings').update({ status: 'accepted' }).eq('slot_id', s.id).select(), 'accept my own booking');

  // Push only to real push services
  await denied(a.c.rpc('save_push_subscription', { p_endpoint: 'https://evil.example.com/x', p_p256dh: 'k', p_auth: 'a', p_lang: 'ar' }), 'push to any address');

  // Papers are private to their owner and admins
  ok(await b.c.storage.from('verification').upload(`${b.id}/national_id.jpg`, IMAGE, { contentType: 'image/png' }), 'upload my ID');
  const { data: peek } = await a.c.storage.from('verification').download(`${b.id}/national_id.jpg`);
  assert.equal(peek, null, "can't open someone else's ID");
  const { error: wrongFolder } = await a.c.storage.from('verification').upload(`${b.id}/x.jpg`, IMAGE, { contentType: 'image/png' });
  assert.ok(wrongFolder, "can't put files in someone else's folder");
  const { error: notImage } = await a.c.storage.from('slot-photos').upload(`${a.id}/x.html`, Buffer.from('<script>alert(1)</script>'), { contentType: 'text/html' });
  assert.ok(notImage, 'only images');

  // Limits per person
  let reports = 0;
  let stopped = false;
  for (let i = 0; i < 12; i++) {
    const { error } = await b.c.from('reports').insert({ reporter_id: b.id, member_id: a.id, reason: 'other', details: `r${i}` });
    if (error) { assert.match(error.message, /too many/); stopped = true; break; }
    reports++;
  }
  assert.ok(stopped && reports === 10, `reports stop at 10 a day (got ${reports})`);
  for (let i = 0; i < 20; i++) {
    const { error } = await b.c.from('slot_alerts').insert({ kinds: ['observe'], area: `area${i}` });
    if (error) { assert.match(error.message, /too many alerts/); break; }
  }
  const alerts = ok(await b.c.from('slot_alerts').select('id'), 'alerts');
  assert.equal(alerts.length, 20, 'at most 20 alerts');
});
