-- 1. Test accounts: when both the guest and the host are marked as testers by an admin, their bookings use
--    held payments with the test gateway (no real money), even while held payments are off for everyone else.
--    Nobody else can get the test gateway, and a test payment for anyone else is refused.
-- 2. Check-in codes for every accepted booking (paid directly or in the app). Held bookings show the code
--    once paid. The host's check-in is the record that the guest came.

alter table public.profiles add column if not exists is_tester boolean not null default false;

create or replace function public.test_pair(p_guest uuid, p_host uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((select is_tester from public.profiles where id = p_guest), false)
     and coalesce((select is_tester from public.profiles where id = p_host), false);
$$;

create or replace function public.admin_set_tester(p_user uuid, p_on boolean)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'admins only'; end if;
  update public.profiles set is_tester = coalesce(p_on, false) where id = p_user;
end;
$$;

-- ---------------------------------------------------------------------------
-- Accepting: held for everyone when switched on, or for a pair of testers; a check-in code either way
-- ---------------------------------------------------------------------------
create or replace function public.respond_booking(p_booking uuid, p_accept boolean)
returns public.bookings
language plpgsql security definer set search_path = public as $$
declare
  b public.bookings;
  s public.slots;
  accepted int;
  st public.app_settings;
  v_slot uuid;
  held boolean;
begin
  select x.slot_id into v_slot from public.bookings x where x.id = p_booking;
  if v_slot is null then raise exception 'booking not found'; end if;
  select * into s from public.slots where id = v_slot for update;
  select * into b from public.bookings where id = p_booking for update;
  if s.host_id <> auth.uid() then raise exception 'not your slot'; end if;
  if b.status <> 'pending' then raise exception 'already answered'; end if;
  if s.starts_at <= now() then raise exception 'already started'; end if;

  if p_accept then
    select count(*) into accepted from public.bookings where slot_id = s.id and status = 'accepted';
    if accepted >= s.capacity then raise exception 'slot full'; end if;
    select * into st from public.app_settings;
    held := (st.payments_mode = 'held' or public.test_pair(b.user_id, s.host_id))
            and s.kind <> 'cover' and b.price_egp > 0;
    update public.bookings
       set status = 'accepted', updated_at = now(),
           fee_egp = case when s.kind = 'cover' then 0 else round(b.price_egp * coalesce(st.fee_percent, 0) / 100) end,
           pay_mode = case when held then 'held' else 'direct' end,
           money = case when held then 'awaiting' else 'none' end,
           pay_due_at = case when held then
             greatest(least(now() + interval '24 hours', s.starts_at - interval '1 hour'),
                      least(now() + interval '15 minutes', s.starts_at)) end
     where id = b.id returning * into b;
    insert into public.checkins (booking_id, code) values (b.id, public.new_code())
    on conflict (booking_id) do update set code = excluded.code, attempts = 0, checked_in_at = null;
    perform public.notify(b.user_id, case when held then 'booking_accepted_pay' else 'booking_accepted' end, s.id, b.id);
  else
    update public.bookings set status = 'declined', fee_egp = 0, updated_at = now() where id = b.id returning * into b;
    perform public.notify(b.user_id, 'booking_declined', s.id, b.id);
  end if;
  return b;
end;
$$;

-- Testers' bookings pay through the test gateway; everyone else through the real one
create or replace function public.start_payment(p_booking uuid)
returns table (payment_id uuid, amount_egp int, provider text)
language plpgsql security definer set search_path = public, private as $$
#variable_conflict use_column
declare
  b public.bookings;
  s public.slots;
  v_provider text;
  pay public.payments;
begin
  select x.slot_id into s.id from public.bookings x where x.id = p_booking and x.user_id = auth.uid();
  if s.id is null then raise exception 'booking not found'; end if;
  select * into s from public.slots where id = s.id for update;
  select * into b from public.bookings where id = p_booking for update;
  if b.status <> 'accepted' or b.pay_mode <> 'held' or b.money <> 'awaiting' then raise exception 'nothing to pay'; end if;
  if b.pay_due_at <= now() or s.starts_at <= now() then raise exception 'payment window over'; end if;
  if public.test_pair(b.user_id, s.host_id) then
    v_provider := 'test';
  else
    select value into v_provider from private.config where key = 'payments_provider';
    if v_provider = 'test' then v_provider := null; end if;  -- the test gateway is only ever for testers
  end if;
  if v_provider is null or v_provider = '' then raise exception 'payments not set up'; end if;
  perform public.throttle('pay', 20, interval '1 hour');
  update public.payments set status = 'abandoned' where booking_id = b.id and status = 'created';
  insert into public.payments (booking_id, slot_id, guest_id, host_id, amount_egp, provider, note)
  values (b.id, s.id, b.user_id, s.host_id, b.price_egp, v_provider, case when v_provider = 'test' then 'test' else '' end)
  returning * into pay;
  return query select pay.id, pay.amount_egp, pay.provider;
end;
$$;

-- A test payment only counts between testers; the code made at acceptance is kept
create or replace function public.payment_succeeded(p_payment uuid, p_ref text, p_amount_egp int)
returns text language plpgsql security definer set search_path = public as $$
declare
  pay public.payments;
  b public.bookings;
  s public.slots;
begin
  select * into pay from public.payments where id = p_payment;
  if pay.id is null then raise exception 'payment not found'; end if;
  if pay.slot_id is not null then select * into s from public.slots where id = pay.slot_id for update; end if;
  if pay.booking_id is not null then select * into b from public.bookings where id = pay.booking_id for update; end if;
  select * into pay from public.payments where id = p_payment for update;

  if pay.status in ('paid', 'released', 'refund_due', 'refunded') then return 'already'; end if;
  if pay.provider = 'test' and not public.test_pair(pay.guest_id, pay.host_id) then
    update public.payments set status = 'failed', note = 'test payment outside testers' where id = pay.id;
    perform public.notify_admins('payment_problem', pay.slot_id, pay.booking_id);
    return 'not a tester';
  end if;
  if p_amount_egp is distinct from pay.amount_egp then
    update public.payments set status = 'failed', note = 'amount mismatch: ' || coalesce(p_amount_egp::text, 'null') where id = pay.id;
    perform public.notify_admins('payment_problem', pay.slot_id, pay.booking_id);
    return 'amount mismatch';
  end if;

  update public.payments set status = 'paid', paid_at = now(), provider_ref = coalesce(provider_ref, left(p_ref, 200))
   where id = pay.id;

  if b.id is not null and b.status = 'accepted' and b.money = 'awaiting' then
    update public.bookings set money = 'held', pay_due_at = null, updated_at = now() where id = b.id;
    insert into public.checkins (booking_id, code) values (b.id, public.new_code()) on conflict (booking_id) do nothing;
    perform public.notify(b.user_id, 'payment_received', b.slot_id, b.id);
    perform public.notify(s.host_id, 'booking_paid', b.slot_id, b.id);
    return 'held';
  end if;

  update public.payments set status = 'refund_due', note = trim(note || ' not needed when it arrived') where id = pay.id;
  if pay.guest_id is not null then perform public.notify(pay.guest_id, 'refund_coming', pay.slot_id, pay.booking_id); end if;
  perform public.notify_admins('refund_to_send', pay.slot_id, pay.booking_id);
  return 'refund';
end;
$$;

-- ---------------------------------------------------------------------------
-- Check-in for every accepted booking
-- ---------------------------------------------------------------------------
create or replace function public.my_checkin_code(p_booking uuid)
returns text language plpgsql stable security definer set search_path = public as $$
declare
  c text;
begin
  select k.code into c from public.checkins k join public.bookings b on b.id = k.booking_id
   where k.booking_id = p_booking and b.user_id = auth.uid() and b.status = 'accepted' and k.checked_in_at is null
     and (b.pay_mode = 'direct' or b.money = 'held');
  return c;
end;
$$;

create or replace function public.check_in(p_booking uuid, p_code text)
returns text language plpgsql security definer set search_path = public as $$
declare
  b public.bookings;
  s public.slots;
  k public.checkins;
begin
  select x.slot_id into s.id from public.bookings x where x.id = p_booking;
  if s.id is null then raise exception 'booking not found'; end if;
  select * into s from public.slots where id = s.id for update;
  if s.host_id <> auth.uid() then raise exception 'not your slot'; end if;
  select * into b from public.bookings where id = p_booking for update;
  if b.status <> 'accepted' or (b.pay_mode = 'held' and b.money not in ('held', 'disputed', 'released')) then
    raise exception 'nothing to check in';
  end if;
  if now() < s.starts_at - interval '3 hours' or now() > s.ends_at + interval '12 hours' then raise exception 'not now'; end if;
  select * into k from public.checkins where booking_id = b.id for update;
  if k.booking_id is null then raise exception 'nothing to check in'; end if;
  if k.checked_in_at is not null then return 'ok'; end if;
  if k.attempts >= 5 then return 'locked'; end if;
  if trim(coalesce(p_code, '')) <> k.code then
    update public.checkins set attempts = attempts + 1 where booking_id = b.id;
    return case when k.attempts + 1 >= 5 then 'locked' else 'wrong' end;
  end if;
  update public.checkins set checked_in_at = now() where booking_id = b.id;
  perform public.notify(b.user_id, 'checked_in', s.id, b.id);
  return 'ok';
end;
$$;

-- Bookings already accepted and still to come get their code now
insert into public.checkins (booking_id, code)
select b.id, public.new_code() from public.bookings b join public.slots s on s.id = b.slot_id
 where b.status = 'accepted' and s.ends_at > now()
on conflict (booking_id) do nothing;

-- ---------------------------------------------------------------------------
-- Admin: members show whether they're testers; test money is labelled and kept out of the totals
-- ---------------------------------------------------------------------------
drop function if exists public.admin_members(text, text, text);
create function public.admin_members(p_status text default null, p_role text default null, p_query text default null)
returns table (
  id uuid, full_name text, phone text, role public.member_role, area text, status public.verification_status,
  is_admin boolean, avatar_path text, rejection_reason text, created_at timestamptz, syndicate_no text,
  posts int, bookings int, rating numeric, reviews int, reports int, strikes int, paused boolean, is_tester boolean
)
language plpgsql stable security definer set search_path = public as $$
declare
  q text := nullif(trim(coalesce(p_query, '')), '');
begin
  if not public.is_admin() then raise exception 'admins only'; end if;
  return query
    select p.id, p.full_name, p.phone, p.role, p.area, p.status, p.is_admin, p.avatar_path, p.rejection_reason,
           p.created_at, p.syndicate_no,
           (select count(*)::int from public.slots s where s.host_id = p.id),
           (select count(*)::int from public.bookings b where b.user_id = p.id and b.status = 'accepted'),
           r.rating, r.reviews,
           (select count(*)::int from public.reports x where x.member_id = p.id),
           public.strikes_count(p.id, 'host_late_cancel') + public.strikes_count(p.id, 'guest_late_cancel'),
           public.strikes_count(p.id, 'host_late_cancel') >= 2 or public.strikes_count(p.id, 'guest_late_cancel') >= 3,
           p.is_tester
    from public.profiles p
    cross join lateral public.member_rating(p.id) r
    where char_length(p.full_name) > 0
      and (p_status is null or p.status::text = p_status)
      and (p_role is null or p.role::text = p_role)
      and (q is null or p.full_name ilike '%' || q || '%' or p.phone ilike '%' || q || '%')
    order by p.created_at desc
    limit 300;
end;
$$;

create or replace function public.admin_money()
returns json language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'admins only'; end if;
  return json_build_object(
    'mode', (select payments_mode from public.app_settings),
    'held_egp', (select coalesce(sum(p.amount_egp), 0) from public.payments p where p.status = 'paid' and p.provider <> 'test'),
    'testers', (select count(*) from public.profiles where is_tester),
    'disputes', coalesce((
      select json_agg(row_to_json(x) order by x.created_at) from (
        select d.booking_id, d.reason, d.note, d.host_note, d.created_at, s.title, s.starts_at,
               g.full_name as guest_name, h.full_name as host_name, p.amount_egp, p.provider = 'test' as test,
               (select k.checked_in_at from public.checkins k where k.booking_id = d.booking_id) as checked_in_at
          from public.disputes d
          left join public.bookings b on b.id = d.booking_id
          left join public.slots s on s.id = b.slot_id
          left join public.profiles g on g.id = d.guest_id
          left join public.profiles h on h.id = d.host_id
          left join public.payments p on p.id = d.payment_id
         where d.resolved_at is null
         limit 200) x), '[]'::json),
    'payouts', coalesce((
      select json_agg(row_to_json(x) order by x.created_at) from (
        select o.id, o.gross_egp, o.fee_egp, o.net_egp, o.created_at, s.title, h.full_name as host_name,
               h.instapay, h.status = 'approved' as verified, pm.provider = 'test' as test,
               greatest(o.created_at, coalesce(h.instapay_changed_at + interval '48 hours', o.created_at)) as send_after
          from public.payouts o
          join public.payments pm on pm.id = o.payment_id
          left join public.slots s on s.id = o.slot_id
          left join public.profiles h on h.id = o.host_id
         where o.status = 'due'
         limit 300) x), '[]'::json),
    'refunds', coalesce((
      select json_agg(row_to_json(x) order by x.created_at) from (
        select p.id, p.amount_egp, p.created_at, p.paid_at, p.provider, p.provider_ref, p.note, s.title,
               g.full_name as guest_name, g.phone as guest_phone, g.instapay as guest_instapay, p.provider = 'test' as test
          from public.payments p
          left join public.slots s on s.id = p.slot_id
          left join public.profiles g on g.id = p.guest_id
         where p.status = 'refund_due'
         limit 300) x), '[]'::json)
  );
end;
$$;

revoke execute on function public.test_pair from public, anon, authenticated;
grant execute on function public.admin_set_tester, public.admin_members, public.admin_money, public.respond_booking,
  public.start_payment, public.my_checkin_code, public.check_in to authenticated;
revoke execute on function public.admin_set_tester, public.admin_members, public.admin_money, public.start_payment,
  public.my_checkin_code, public.check_in from anon;
grant execute on function public.payment_succeeded to service_role;
revoke execute on function public.payment_succeeded from public, anon, authenticated;
