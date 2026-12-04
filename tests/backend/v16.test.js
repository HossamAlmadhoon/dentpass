// Visitors browse open slots before signing up: only public details, no test accounts, no past or closed slots.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createClient } from '@supabase/supabase-js';

const URL = process.env.API_URL;
const ANON = process.env.ANON_KEY || process.env.PUBLISHABLE_KEY;
const SERVICE = process.env.SERVICE_ROLE_KEY || process.env.SECRET_KEY;
const opts = { auth: { persistSession: false, autoRefreshToken: false } };
const service = createClient(URL, SERVICE, opts);
const run = `${Date.now()}v16`;
const inHours = (h) => new Date(Date.now() + h * 36e5).toISOString();

function ok({ error, data }, step) {
  if (error) throw new Error(`${step}: ${error.message}`);
  return data;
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
  ok(await service.from('slots').insert({
    host_id: host.id, description: '', kind: 'observe', area: 'giza', address: 'Clinic 5, secret street', capacity: 3,
    price_egp: 700, need_role: null, photo_paths: [], starts_at: inHours(48), ends_at: inHours(50),
    ...fields, title: `${fields.title} ${run}`,
  }).select().single(), `post ${fields.title}`);

test('Visitors can browse open slots', async () => {
  const host = await member('host');
  const tester = await member('tester', { is_tester: true });
  await post(host, { title: 'Open case' });
  await post(host, { title: 'Course', kind: 'course', area: 'maadi' });
  await post(host, { title: 'Closed', is_open: false });
  await post(tester, { title: 'Tester slot' });

  const visitor = createClient(URL, ANON, opts);
  const all = ok(await visitor.rpc('public_slots', { p_limit: 60 }), 'visitor lists').filter((s) => s.title.endsWith(run));
  const titles = all.map((s) => s.title.replace(` ${run}`, '')).sort();
  assert.deepEqual(titles, ['Course', 'Open case'], 'only open slots of real hosts');
  for (const s of all) {
    assert.equal(s.address, undefined, 'no address');
    assert.equal(s.host_id, undefined, 'no host id');
    assert.equal(s.host_phone, undefined, 'no phone');
    assert.equal(s.host_name, `host ${run}`);
  }
  const courses = ok(await visitor.rpc('public_slots', { p_kind: 'course', p_limit: 60 }), 'by kind').filter((s) => s.title.endsWith(run));
  assert.deepEqual(courses.map((s) => s.kind), ['course']);
  const maadi = ok(await visitor.rpc('public_slots', { p_area: 'maadi', p_limit: 60 }), 'by area').filter((s) => s.title.endsWith(run));
  assert.deepEqual(maadi.map((s) => s.area), ['maadi']);
  // Visitors still can't read the slots table itself
  const direct = await visitor.from('slots').select('address').limit(1);
  assert.ok(direct.error || direct.data.length === 0, 'no direct reads');
});
