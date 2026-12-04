// Waitlist: join a full slot, get told when a place opens, leave, and no waitlist while places are left.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createClient } from '@supabase/supabase-js';

const URL = process.env.API_URL;
const ANON = process.env.ANON_KEY || process.env.PUBLISHABLE_KEY;
const SERVICE = process.env.SERVICE_ROLE_KEY || process.env.SECRET_KEY;
const opts = { auth: { persistSession: false, autoRefreshToken: false } };
const service = createClient(URL, SERVICE, opts);
const run = `${Date.now()}v17`;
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
  return { c, id, name };
}
const notes = async (who, type) =>
  ok(await service.from('notifications').select('type, slot_id').eq('user_id', who.id).eq('type', type), 'notes');

test('Waitlist', async () => {
  const host = await member('host');
  const a = await member('a');
  const b = await member('b');
  const slot = ok(await host.c.from('slots').insert({
    host_id: host.id, description: '', kind: 'course', area: 'giza', address: 'Clinic 5', capacity: 1,
    price_egp: 700, need_role: null, photo_paths: [], starts_at: inHours(48), ends_at: inHours(50), title: `One seat ${run}`,
  }).select().single(), 'post');

  // Places left: no waitlist yet
  const early = await b.c.rpc('join_waitlist', { p_slot: slot.id });
  assert.match(early.error?.message ?? '', /places left/);

  const booking = ok(await a.c.rpc('book_slot', { p_slot: slot.id, p_message: '' }), 'a books the only seat');
  ok(await b.c.rpc('join_waitlist', { p_slot: slot.id }), 'b joins');
  ok(await b.c.rpc('join_waitlist', { p_slot: slot.id }), 'b joins again: no error');
  const mine = ok(await b.c.from('waitlist').select('slot_id'), 'b sees own place in line');
  assert.equal(mine.length, 1);
  assert.equal(ok(await a.c.from('waitlist').select('slot_id'), 'a sees nothing').length, 0);

  // A on the waitlist can't also hold the seat
  const own = await a.c.rpc('join_waitlist', { p_slot: slot.id });
  assert.match(own.error?.message ?? '', /already booked/);

  // The seat frees up: b is told and leaves the line
  ok(await a.c.rpc('cancel_booking', { p_booking: booking.id }), 'a cancels');
  const told = await notes(b, 'waitlist_spot');
  assert.equal(told.length, 1);
  assert.equal(told[0].slot_id, slot.id);
  assert.equal(ok(await b.c.from('waitlist').select('slot_id'), 'line emptied').length, 0);

  // Leaving works too
  ok(await a.c.rpc('book_slot', { p_slot: slot.id, p_message: '' }), 'a books again');
  ok(await b.c.rpc('join_waitlist', { p_slot: slot.id }), 'b joins again');
  ok(await b.c.rpc('leave_waitlist', { p_slot: slot.id }), 'b leaves');
  assert.equal(ok(await b.c.from('waitlist').select('slot_id'), 'gone').length, 0);
});
