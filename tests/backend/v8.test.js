// Students and dental nurses: hosts choose who each slot is for; only verified dentists post.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createClient } from '@supabase/supabase-js';

const URL = process.env.API_URL;
const ANON = process.env.ANON_KEY || process.env.PUBLISHABLE_KEY;
const SERVICE = process.env.SERVICE_ROLE_KEY || process.env.SECRET_KEY;
const opts = { auth: { persistSession: false, autoRefreshToken: false } };
const service = createClient(URL, SERVICE, opts);
const run = `${Date.now()}v8`;
const inHours = (h) => new Date(Date.now() + h * 36e5).toISOString();
const IMAGE = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==', 'base64');

function ok({ error, data }, step) {
  if (error) throw new Error(`${step}: ${error.message}`);
  return data;
}
async function fails(promise, text, step) {
  const { error } = await promise;
  assert.ok(error, `${step}: expected an error containing "${text}"`);
  assert.match(error.message, new RegExp(text, 'i'), step);
}
async function member(name, role, status = 'unverified') {
  const c = createClient(URL, ANON, opts);
  const { data, error } = await c.auth.signUp({ email: `${name}-${run}@example.com`, password: 'password123' });
  if (error) throw error;
  const id = data.user.id;
  ok(await c.from('profiles').update({ full_name: `${name} ${run}`, phone: '01099990000', role, area: 'dokki' }).eq('id', id), `${name} basics`);
  if (status !== 'unverified') {
    ok(await service.from('profiles').update({
      status, syndicate_no: '1', card_path: `${id}/c.jpg`, id_path: `${id}/i.jpg`,
    }).eq('id', id), `${name} status`);
  }
  return { c, id };
}
const slot = (host, fields) => ({
  host_id: host.id, title: `Roles ${run}`, description: '', area: 'dokki', address: '3 Tahrir St',
  capacity: 3, price_egp: 300, need_role: null, photo_paths: [], starts_at: inHours(6), ends_at: inHours(8), ...fields,
});

test('Students, nurses and who each slot is for', async () => {
  const host = await member('host', 'dentist', 'approved');
  const student = await member('student', 'student');
  const nurse = await member('nurse', 'assistant');
  const dentist = await member('dentist', 'dentist');

  ok(await student.c.from('slot_alerts').insert({ kinds: null, area: null }), 'student alert');

  const observe = ok(await host.c.from('slots').insert(slot(host, { kind: 'observe', title: `Watch ${run}` })).select().single(), 'observe for all');
  const chair = ok(await host.c.from('slots').insert(slot(host, { kind: 'rent', title: `Chair ${run}`, open_to: ['dentist'], capacity: 1 })).select().single(), 'chair for dentists');
  const assist = ok(await host.c.from('slots').insert(slot(host, { kind: 'cover', title: `Assist ${run}`, need_role: 'assistant', open_to: ['dentist', 'student'] })).select().single(), 'assist');
  assert.deepEqual(assist.open_to, ['assistant'], 'cover follows the role it needs');
  assert.deepEqual(observe.open_to.sort(), ['assistant', 'dentist', 'student']);

  // Each group sees what is for them
  const titles = async (who) => ok(await who.c.rpc('get_feed', { p_query: run }), 'feed').map((s) => s.title).sort();
  assert.deepEqual(await titles(student), [`Watch ${run}`]);
  assert.deepEqual(await titles(nurse), [`Assist ${run}`, `Watch ${run}`]);
  assert.deepEqual(await titles(dentist), [`Chair ${run}`, `Watch ${run}`]);
  assert.equal((await titles(host)).length, 3, 'hosts always see their own');

  // Booking follows the same rule
  ok(await student.c.rpc('book_slot', { p_slot: observe.id, p_message: '' }), 'student books a case to watch');
  await fails(student.c.rpc('book_slot', { p_slot: chair.id, p_message: '' }), 'role mismatch', 'student cannot rent a chair');
  ok(await nurse.c.rpc('book_slot', { p_slot: assist.id, p_message: '' }), 'nurse offers to assist');
  await fails(dentist.c.rpc('book_slot', { p_slot: assist.id, p_message: '' }), 'role mismatch', 'dentist cannot take a nurse shift');

  // Alerts only for slots the person could book
  const notes = ok(await student.c.from('notifications').select('slot_id').eq('type', 'new_slot'), 'student alerts');
  const alerted = notes.map((n) => n.slot_id);
  assert.ok(alerted.includes(observe.id));
  assert.ok(!alerted.includes(chair.id) && !alerted.includes(assist.id));

  // Shared preview says who it's for
  const anon = createClient(URL, ANON, opts);
  assert.deepEqual(ok(await anon.rpc('public_slot', { p_slot: chair.id }), 'preview')[0].open_to, ['dentist']);

  // Students send a student card and ID; verified students still can't post
  await fails(student.c.from('profiles').update({ id_path: `${student.id}/national_id.jpg`, status: 'pending' }).eq('id', student.id),
    'documents missing', 'student needs a student card');
  for (const f of ['syndicate_card.jpg', 'national_id.jpg']) {
    ok(await student.c.storage.from('verification').upload(`${student.id}/${f}`, IMAGE, { upsert: true, contentType: 'image/png' }), `upload ${f}`);
  }
  ok(await student.c.from('profiles').update({
    card_path: `${student.id}/syndicate_card.jpg`, id_path: `${student.id}/national_id.jpg`, syndicate_no: 'Cairo University', status: 'pending',
  }).eq('id', student.id), 'student sends papers');
  ok(await service.from('profiles').update({ status: 'approved' }).eq('id', student.id), 'approve student');
  await fails(student.c.from('slots').insert(slot(student, { kind: 'observe' })), 'row-level security|policy', 'verified student cannot post');
  ok(await service.from('profiles').update({ status: 'approved', id_path: `${nurse.id}/i.jpg` }).eq('id', nurse.id), 'approve nurse');
  await fails(nurse.c.from('slots').insert(slot(nurse, { kind: 'course' })), 'row-level security|policy', 'verified nurse cannot post');
});
