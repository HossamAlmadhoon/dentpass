-- Booking lifecycle: one set of allowed steps, enforced by the database whatever the app sends.
--
--   (new) ──request──▶ pending ──accept──▶ accepted ──cancel (before start)──▶ cancelled
--                         │  └──decline──▶ declined
--                         │  └──cancel───▶ cancelled
--                         └──slot starts─▶ expired
--   declined / cancelled / expired ──request again (before start)──▶ pending
--
-- Slots: details can't be rewritten once the slot has started, and a slot that took place with
-- people accepted can't be deleted (its history, reviews and fees stay).

-- ---------------------------------------------------------------------------
-- 1. Allowed booking steps
-- ---------------------------------------------------------------------------
create or replace function public.bookings_status_guard()
returns trigger language plpgsql as $$
begin
  if new.status = old.status then return new; end if;
  if not (
       (old.status = 'pending' and new.status::text in ('accepted', 'declined', 'cancelled', 'expired'))
    or (old.status = 'accepted' and new.status = 'cancelled')
    or (old.status::text in ('declined', 'cancelled', 'expired') and new.status = 'pending')
  ) then
    raise exception 'invalid status change from % to %', old.status, new.status;
  end if;
  return new;
end;
$$;
drop trigger if exists bookings_status_guard on public.bookings;
create trigger bookings_status_guard before update of status on public.bookings
  for each row execute function public.bookings_status_guard();

-- Expired and declined requests owe no fee either
create or replace function public.bookings_clear_fee()
returns trigger language plpgsql as $$
begin
  if new.status::text in ('cancelled', 'declined', 'expired') then new.fee_egp := 0; end if;
  return new;
end;
$$;

-- Accept or decline: only while the slot hasn't started
create or replace function public.respond_booking(p_booking uuid, p_accept boolean)
returns public.bookings
language plpgsql security definer set search_path = public as $$
declare
  b public.bookings;
  s public.slots;
  accepted int;
  fee numeric;
  v_slot uuid;
begin
  -- Lock the slot first, then the booking: the same order as booking, so the two never wait on each other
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
    select fee_percent into fee from public.app_settings;
    update public.bookings
       set status = 'accepted', updated_at = now(),
           fee_egp = case when s.kind = 'cover' then 0 else round(b.price_egp * coalesce(fee, 0) / 100) end
     where id = b.id returning * into b;
    perform public.notify(b.user_id, 'booking_accepted', s.id, b.id);
  else
    update public.bookings set status = 'declined', fee_egp = 0, updated_at = now() where id = b.id returning * into b;
    perform public.notify(b.user_id, 'booking_declined', s.id, b.id);
  end if;
  return b;
end;
$$;

-- Cancel: only before the slot starts (after that it happened, and its fee and reviews stand)
create or replace function public.cancel_booking(p_booking uuid)
returns public.bookings
language plpgsql security definer set search_path = public as $$
declare
  b public.bookings;
  s public.slots;
  v_slot uuid;
begin
  select x.slot_id into v_slot from public.bookings x where x.id = p_booking and x.user_id = auth.uid();
  if v_slot is null then raise exception 'booking not found'; end if;
  select * into s from public.slots where id = v_slot for update;
  select * into b from public.bookings where id = p_booking for update;
  if b.status not in ('pending', 'accepted') then raise exception 'cannot cancel'; end if;
  if s.starts_at <= now() then raise exception 'already started'; end if;
  update public.bookings set status = 'cancelled', updated_at = now() where id = b.id returning * into b;
  perform public.notify(s.host_id, 'booking_cancelled', s.id, b.id);
  return b;
end;
$$;

-- Asking again after a decline, cancel or expiry (before the slot starts)
create or replace function public.book_slot(p_slot uuid, p_message text default '', p_offer int default null)
returns public.bookings
language plpgsql security definer set search_path = public as $$
declare
  s public.slots;
  me public.profiles;
  fee numeric;
  price int;
  offer int;
  result public.bookings;
begin
  select * into me from public.profiles where id = auth.uid();
  if me.id is null or not public.is_member() then raise exception 'not approved'; end if;

  select * into s from public.slots where id = p_slot for update;
  if s.id is null then raise exception 'slot not found'; end if;
  if s.host_id = me.id then raise exception 'cannot book own slot'; end if;
  if not s.is_open or s.starts_at <= now() then raise exception 'slot closed'; end if;
  if s.kind = 'cover' and s.need_role <> me.role then raise exception 'role mismatch'; end if;
  if not (me.role = any (s.open_to)) then raise exception 'role mismatch'; end if;
  if exists (select 1 from public.bookings b where b.slot_id = s.id and b.user_id = me.id
             and b.status in ('pending', 'accepted')) then
    raise exception 'already booked';
  end if;
  if s.kind <> 'cover' and public.slot_taken(s.id) >= s.capacity then raise exception 'slot full'; end if;

  if p_offer is not null and p_offer >= 0 and s.negotiable then
    offer := least(p_offer, 1000000);
  end if;
  price := coalesce(offer, s.price_egp);

  select fee_percent into fee from public.app_settings;

  insert into public.bookings (slot_id, user_id, message, price_egp, fee_egp, offer_egp)
  values (s.id, me.id, left(coalesce(p_message, ''), 500), price,
          case when s.kind = 'cover' then 0 else round(price * fee / 100) end, offer)
  on conflict (slot_id, user_id) do update
    set status = 'pending', message = excluded.message, price_egp = excluded.price_egp,
        fee_egp = excluded.fee_egp, offer_egp = excluded.offer_egp, paid_at = null, updated_at = now()
    where public.bookings.status::text in ('cancelled', 'declined', 'expired')
  returning * into result;

  if result.id is null then raise exception 'already booked'; end if;

  perform public.notify(s.host_id, 'booking_requested', s.id, result.id);
  return result;
end;
$$;

-- ---------------------------------------------------------------------------
-- 2. Requests nobody answered expire when the slot starts (runs every 10 minutes)
-- ---------------------------------------------------------------------------
create or replace function public.expire_requests()
returns int language plpgsql security definer set search_path = public as $$
declare
  n int;
begin
  with gone as (
    update public.bookings b set status = 'expired', updated_at = now()
      from public.slots s
     where s.id = b.slot_id and b.status = 'pending' and s.starts_at <= now()
    returning b.id, b.user_id, b.slot_id
  ), told as (
    insert into public.notifications (user_id, type, slot_id, booking_id)
    select user_id, 'booking_expired', slot_id, id from gone
    returning 1
  )
  select count(*) into n from told;
  return n;
end;
$$;
revoke execute on function public.expire_requests from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 3. Slots: no rewriting history, no deleting what took place
-- ---------------------------------------------------------------------------
create or replace function public.slots_before_update()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  accepted int;
begin
  if new.kind <> old.kind then raise exception 'cannot change type'; end if;
  if new.host_id <> old.host_id then raise exception 'cannot change host'; end if;
  -- The system itself (scheduled jobs, admin tools with the service key) isn't bound by the host rules below
  if auth.uid() is null then
    new.updated_at := now();
    return new;
  end if;
  -- Once started, only the wording, photos and "taking requests" can change
  if old.starts_at <= now() and (
       new.starts_at is distinct from old.starts_at or new.ends_at is distinct from old.ends_at
       or new.price_egp is distinct from old.price_egp or new.capacity is distinct from old.capacity
       or new.area is distinct from old.area or new.address is distinct from old.address
       or new.open_to is distinct from old.open_to or new.need_role is distinct from old.need_role
       or new.negotiable is distinct from old.negotiable) then
    raise exception 'already started';
  end if;
  -- A new time must still be in the future
  if (new.starts_at is distinct from old.starts_at or new.ends_at is distinct from old.ends_at)
     and new.starts_at <= now() then
    raise exception 'time in the past';
  end if;
  if new.capacity < old.capacity then
    select count(*) into accepted from public.bookings where slot_id = new.id and status = 'accepted';
    if new.capacity < accepted then raise exception 'capacity below accepted'; end if;
  end if;
  new.updated_at := now();
  return new;
end;
$$;

create or replace function public.slots_before_delete()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  -- Deleting a whole account removes everything; otherwise a slot that happened stays
  if coalesce(current_setting('dentpass.deleting_account', true), '') <> 'on'
     and old.starts_at <= now()
     and exists (select 1 from public.bookings b where b.slot_id = old.id and b.status = 'accepted') then
    raise exception 'slot already happened';
  end if;
  insert into public.notifications (user_id, type, slot_id, slot_title)
  select b.user_id, 'slot_cancelled', null, old.title from public.bookings b
  where b.slot_id = old.id and b.status in ('pending', 'accepted') and old.starts_at > now();
  return old;
end;
$$;

-- ---------------------------------------------------------------------------
-- 4. Deleting an account tells the people it affects
-- ---------------------------------------------------------------------------
create or replace function public.delete_my_account()
returns void language plpgsql security definer set search_path = public, auth as $$
declare
  me uuid := auth.uid();
  b record;
begin
  if me is null then raise exception 'not signed in'; end if;
  -- Hosts of my upcoming bookings hear that I cancelled
  for b in
    select x.id, s.host_id, s.id as slot_id from public.bookings x join public.slots s on s.id = x.slot_id
    where x.user_id = me and x.status in ('pending', 'accepted') and s.starts_at > now()
  loop
    update public.bookings set status = 'cancelled', updated_at = now() where id = b.id;
    perform public.notify(b.host_id, 'booking_cancelled', b.slot_id, b.id);
  end loop;
  -- Guests of my upcoming slots are told by the slot delete rule; past slots go with the account
  perform set_config('dentpass.deleting_account', 'on', true);
  delete from auth.users where id = me;
end;
$$;

-- ---------------------------------------------------------------------------
-- 5. Fees: a month can be paid once it's over (its total is final then)
-- ---------------------------------------------------------------------------
create or replace function public.mark_fees_paid(p_month date)
returns void language plpgsql security definer set search_path = public as $$
declare
  owed int;
begin
  if p_month >= date_trunc('month', now() at time zone 'Africa/Cairo')::date then raise exception 'month not over'; end if;
  select coalesce(sum(b.fee_egp), 0) into owed
  from public.bookings b join public.slots s on s.id = b.slot_id
  where s.host_id = auth.uid() and b.status = 'accepted'
    and date_trunc('month', s.starts_at at time zone 'Africa/Cairo')::date = p_month;
  if owed <= 0 then raise exception 'nothing owed'; end if;
  insert into public.fee_settlements (host_id, month, amount_egp, host_paid_at)
  values (auth.uid(), p_month, owed, now())
  on conflict (host_id, month) do update set amount_egp = excluded.amount_egp, host_paid_at = now()
    where public.fee_settlements.confirmed_at is null;
end;
$$;

-- ---------------------------------------------------------------------------
-- 6. Phone notifications that didn't go out are tried again (every 2 minutes, up to 3 times)
-- ---------------------------------------------------------------------------
alter table public.notifications add column if not exists push_attempts int not null default 0;

create or replace function public.notifications_push_hook()
returns trigger language plpgsql security definer set search_path = public, private, extensions as $$
declare
  target text;
begin
  if not exists (select 1 from public.push_subscriptions where user_id = new.user_id) then
    return null;
  end if;
  select value into target from private.config where key = 'push_url';
  if target is null or target = '' then return null; end if;
  perform net.http_post(
    url := target,
    body := jsonb_build_object('notification_id', new.id),
    headers := jsonb_build_object('Content-Type', 'application/json')
  );
  update public.notifications set push_attempts = push_attempts + 1 where id = new.id;
  return null;
end;
$$;

create or replace function public.retry_pushes()
returns int language plpgsql security definer set search_path = public, private, extensions as $$
declare
  target text;
  n record;
  sent int := 0;
begin
  select value into target from private.config where key = 'push_url';
  if target is null or target = '' then return 0; end if;
  for n in
    select x.id from public.notifications x
    where x.pushed_at is null and x.push_attempts < 3
      and x.created_at < now() - interval '90 seconds' and x.created_at > now() - interval '9 minutes'
      and exists (select 1 from public.push_subscriptions p where p.user_id = x.user_id)
    limit 200
  loop
    perform net.http_post(url := target, body := jsonb_build_object('notification_id', n.id),
                          headers := jsonb_build_object('Content-Type', 'application/json'));
    update public.notifications set push_attempts = push_attempts + 1 where id = n.id;
    sent := sent + 1;
  end loop;
  return sent;
end;
$$;
revoke execute on function public.retry_pushes from public, anon, authenticated;

-- Scheduled jobs
do $$
begin
  if exists (select 1 from cron.job where jobname = 'dentpass-expire') then perform cron.unschedule('dentpass-expire'); end if;
  perform cron.schedule('dentpass-expire', '*/10 * * * *', 'select public.expire_requests()');
  if exists (select 1 from cron.job where jobname = 'dentpass-push-retry') then perform cron.unschedule('dentpass-push-retry'); end if;
  perform cron.schedule('dentpass-push-retry', '*/2 * * * *', 'select public.retry_pushes()');
end;
$$;

revoke execute on function public.bookings_status_guard, public.bookings_clear_fee from public, anon, authenticated;
grant execute on function public.respond_booking, public.cancel_booking, public.delete_my_account, public.mark_fees_paid, public.book_slot
  to authenticated;
