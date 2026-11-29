// Community: hosts directory, member counts behind an admin switch, admin members list.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createClient } from '@supabase/supabase-js';

const URL = process.env.API_URL;
const ANON = process.env.ANON_KEY || process.env.PUBLISHABLE_KEY;
const SERVICE = process.env.SERVICE_ROLE_KEY || process.env.SECRET_KEY;
const opts = { auth: { persistSession: false, autoRefreshToken: false } };
const service = createClient(URL, SERVICE, opts);
const run = `${Date.now()}v9`;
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
async function member(name, role, extra = {}) {
  const c = createClient(URL, ANON, opts);
  const { data, error } = await c.auth.signUp({ email: `${name}-${run}@example.com`, password: 'password123' });
  if (error) throw error;
  const id = data.user.id;
  ok(await service.from('profiles').update({ full_name: `${name} ${run}`, phone: '01099990000', role, area: 'giza', ...extra }).eq('id', id), name);
  return { c, id };
}
const verified = (id) => ({ status: 'approved', syndicate_no: '1', card_path: `${id}/c.jpg`, id_path: `${id}/i.jpg` });

test('Community', async () => {
  const host = await member('host', 'dentist');
  ok(await service.from('profiles').update(verified(host.id)).eq('id', host.id), 'verify host');
  const quiet = await member('quiet', 'dentist');
  ok(await service.from('profiles').update(verified(quiet.id)).eq('id', quiet.id), 'verify quiet');
  const student = await member('student', 'student');
  const admin = await member('admin', 'dentist', { is_admin: true });

  ok(await host.c.from('slots').insert({
    host_id: host.id, title: `Host ${run}`, description: '', kind: 'rent', area: 'giza', address: 'x',
    capacity: 1, price_egp: 100, need_role: null, photo_paths: [], starts_at: inHours(5), ends_at: inHours(7),
    open_to: ['dentist'],
  }), 'host posts');

  // Hosts directory: only dentists who posted; upcoming counts what the viewer can book
  const forStudent = ok(await student.c.rpc('get_hosts', { p_query: run }), 'student hosts');
  assert.deepEqual(forStudent.map((h) => h.id), [host.id], 'only dentists who have posted');
  assert.equal(forStudent[0].hosted, 1);
  assert.equal(forStudent[0].upcoming, 0, 'a chair for dentists is not upcoming for a student');
  const forQuiet = ok(await quiet.c.rpc('get_hosts', { p_query: run }), 'dentist hosts');
  assert.equal(forQuiet[0].upcoming, 1);
  assert.ok(!('phone' in forQuiet[0]), 'no phone numbers in the directory');
  await fails(createClient(URL, ANON, opts).rpc('get_hosts', {}), 'permission|not approved', 'signed-out people see no directory');

  // Counts stay hidden until an admin switches them on
  assert.deepEqual(ok(await student.c.rpc('member_counts'), 'hidden'), { show: false });
  const adminView = ok(await admin.c.rpc('member_counts'), 'admin always sees counts');
  assert.equal(adminView.show, false);
  assert.ok(adminView.students >= 1);
  ok(await admin.c.from('app_settings').update({ show_member_count: true }).eq('id', true), 'switch on');
  try {
    const shown = ok(await student.c.rpc('member_counts'), 'shown');
    assert.equal(shown.show, true);
    assert.ok(shown.members >= 4 && shown.dentists >= 3 && shown.hosts >= 1);
  } finally {
    await service.from('app_settings').update({ show_member_count: false }).eq('id', true);
  }

  // Admin members list with activity and filters
  await fails(student.c.rpc('admin_members', {}), 'admins only', 'members cannot list everyone');
  const students = ok(await admin.c.rpc('admin_members', { p_role: 'student', p_query: run }), 'students');
  assert.deepEqual(students.map((m) => m.id), [student.id]);
  const hosts = ok(await admin.c.rpc('admin_members', { p_status: 'approved', p_query: `host ${run}` }), 'host row');
  assert.equal(hosts[0].posts, 1);
  const o = ok(await admin.c.rpc('admin_overview'), 'overview');
  for (const k of ['dentists', 'nurses', 'students', 'new_7d', 'hosts', 'all_members']) assert.ok(k in o, k);
});
