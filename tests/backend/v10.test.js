// Home in one request: includes a finished booking to rate, until it's rated.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createClient } from '@supabase/supabase-js';

const URL = process.env.API_URL;
const ANON = process.env.ANON_KEY || process.env.PUBLISHABLE_KEY;
const SERVICE = process.env.SERVICE_ROLE_KEY || process.env.SECRET_KEY;
const opts = { auth: { persistSession: false, autoRefreshToken: false } };
const service = createClient(URL, SERVICE, opts);
const run = `${Date.now()}v10`;
const inHours = (h) => new Date(Date.now() + h * 36e5).toISOString();

function ok({ error, data }, step) {
  if (error) throw new Error(`${step}: ${error.message}`);
  return data;
}
async function member(name) {
  const c = createClient(URL, ANON, opts);
  const { data, error } = await c.auth.signUp({ email: `${name}-${run}@example.com`, password: 'password123' });
  if (error) throw error;
  const id = data.user.id;
  ok(await service.from('profiles').update({
    full_name: `${name} ${run}`, phone: '01099990000', role: 'dentist', area: 'giza', status: 'approved',
    syndicate_no: '1', card_path: `${id}/c.jpg`, id_path: `${id}/i.jpg`,
  }).eq('id', id), name);
  return { c, id };
}

test('Home includes a booking to rate', async () => {
  const host = await member('host');
  const guest = await member('guest');
  const s = ok(await host.c.from('slots').insert({
    host_id: host.id, title: `Rate me ${run}`, description: '', kind: 'observe', area: 'giza', address: 'x',
    capacity: 2, price_egp: 100, need_role: null, photo_paths: [], starts_at: inHours(2), ends_at: inHours(3),
  }).select().single(), 'post');
  const b = ok(await guest.c.rpc('book_slot', { p_slot: s.id, p_message: '' }), 'book');
  ok(await host.c.rpc('respond_booking', { p_booking: b.id, p_accept: true }), 'accept');

  let home = ok(await guest.c.rpc('my_home'), 'home before');
  assert.equal(home.to_rate, null, 'nothing to rate before it happens');
  assert.equal(home.next.slot_id, s.id);

  // It took place yesterday
  ok(await service.from('slots').update({ starts_at: inHours(-26), ends_at: inHours(-24) }).eq('id', s.id), 'move to the past');
  home = ok(await guest.c.rpc('my_home'), 'home after');
  assert.equal(home.to_rate.booking_id, b.id);
  assert.equal(home.to_rate.title, `Rate me ${run}`);

  ok(await guest.c.rpc('submit_review', { p_booking: b.id, p_stars: 5, p_comment: 'Great' }), 'rate');
  home = ok(await guest.c.rpc('my_home'), 'home after rating');
  assert.equal(home.to_rate, null, 'gone once rated');
});
