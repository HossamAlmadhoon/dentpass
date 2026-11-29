-- DentPass rules for cancelling and changing, enforced by the database.
--
-- Hosts
--   * Cancel, don't delete, once anyone has asked: a reason is required and every guest is told.
--   * Cancelling with people accepted less than 24 hours before the start is "late".
--     2 late cancellations in 90 days pause posting until an admin reviews.
--   * Guests who already paid are owed a refund; they confirm when it arrives.
--   * After someone is accepted: the price, who it's for, and "negotiable" are locked;
--     date, time or place can change once, more than 24 hours ahead, and accepted guests must confirm.
--     Guests who don't confirm by 12 hours before the start are released, free.
--   * In the last 24 hours nothing important changes. Once started, only wording and photos.
-- Guests
--   * Cancelling an accepted booking less than 24 hours before the start is "late" (unless the host changed it).
--     3 late cancellations in 90 days pause new requests until an admin reviews.

-- ---------------------------------------------------------------------------
-- Columns and the record of late cancellations
-- ---------------------------------------------------------------------------
alter table public.slots add column if not exists cancelled_at timestamptz;
alter table public.slots add column if not exists cancel_reason text check (cancel_reason in ('patient', 'emergency', 'other'));
alter table public.slots add column if not exists cancel_note text check (char_length(cancel_note) <= 300);
alter table public.slots add column if not exists time_changes int not null default 0;

alter table public.bookings add column if not exists cancelled_by text check (cancelled_by in ('guest', 'host', 'system'));
alter table public.bookings add column if not exists confirm_needed boolean not null default false;
alter table public.bookings add column if not exists refund_due boolean not null default false;
alter table public.bookings add column if not exists refunded_at timestamptz;

create table if not exists public.strikes (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  kind text not null check (kind in ('host_late_cancel', 'guest_late_cancel')),
  slot_id uuid references public.slots (id) on delete set null,
  created_at timestamptz not null default now(),
  cleared_at timestamptz
);
create index if not exists strikes_user_idx on public.strikes (user_id, kind, created_at desc);
alter table public.strikes enable row level security;
drop policy if exists "own strikes" on public.strikes;
create policy "own strikes" on public.strikes for select to authenticated using (user_id = auth.uid() or public.is_admin());
revoke all on public.strikes from anon;
revoke insert, update, delete on public.strikes from authenticated;

-- Thresholds
create or replace function public.strikes_count(p_user uuid, p_kind text)
returns int language sql stable security definer set search_path = public as $$
  select count(*)::int from public.strikes
  where user_id = p_user and kind = p_kind and cleared_at is null and created_at > now() - interval '90 days';
$$;

create or replace function public.add_strike(p_user uuid, p_kind text, p_slot uuid)
returns void language plpgsql security definer set search_path = public as $$
declare
  limit_n int := case when p_kind = 'host_late_cancel' then 2 else 3 end;
begin
  insert into public.strikes (user_id, kind, slot_id) values (p_user, p_kind, p_slot);
  insert into public.notifications (user_id, type, slot_id)
  values (p_user,
          case when public.strikes_count(p_user, p_kind) >= limit_n then 'paused_' else 'strike_' end
            || case when p_kind = 'host_late_cancel' then 'host' else 'guest' end,
          p_slot);
  insert into public.notifications (user_id, type, slot_id)
  select p.id, 'member_strike', p_slot from public.profiles p where p.is_admin;
end;
$$;

-- ---------------------------------------------------------------------------
-- Hosts cancel a slot (instead of deleting it once people have asked)
-- ---------------------------------------------------------------------------
create or replace function public.cancel_slot(p_slot uuid, p_reason text, p_note text default '')
returns void language plpgsql security definer set search_path = public as $$
declare
  s public.slots;
  had_accepted boolean;
begin
  select * into s from public.slots where id = p_slot for update;
  if s.id is null or s.host_id <> auth.uid() then raise exception 'not your slot'; end if;
  if s.cancelled_at is not null then raise exception 'slot cancelled'; end if;
  if s.starts_at <= now() then raise exception 'already started'; end if;
  if p_reason is null or p_reason not in ('patient', 'emergency', 'other') then raise exception 'reason needed'; end if;
  if p_reason = 'other' and char_length(trim(coalesce(p_note, ''))) < 3 then raise exception 'reason needed'; end if;

  select exists (select 1 from public.bookings where slot_id = s.id and status = 'accepted') into had_accepted;

  -- The change rules are for hosts' own edits; this is the cancelling itself
  perform set_config('dentpass.cancelling', 'on', true);
  update public.slots
     set cancelled_at = now(), cancel_reason = p_reason, cancel_note = left(trim(coalesce(p_note, '')), 300), is_open = false
   where id = s.id;

  -- Everyone who asked or was accepted is told; anyone who paid is owed a refund
  with gone as (
    update public.bookings
       set status = 'cancelled', cancelled_by = 'host', confirm_needed = false,
           refund_due = (status = 'accepted' and paid_at is not null), updated_at = now()
     where slot_id = s.id and status in ('pending', 'accepted')
    returning id, user_id
  )
  insert into public.notifications (user_id, type, slot_id, booking_id)
  select user_id, 'slot_cancelled_by_host', s.id, id from gone;

  if had_accepted and s.starts_at - now() < interval '24 hours' then
    perform public.add_strike(s.host_id, 'host_late_cancel', s.id);
  end if;
end;
$$;

-- Deleting: only slots nobody has asked for (or by admins, or with the whole account)
create or replace function public.slots_before_delete()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  deleting_account boolean := coalesce(current_setting('dentpass.deleting_account', true), '') = 'on';
begin
  if not deleting_account and not public.is_admin() then
    if old.starts_at <= now()
       and exists (select 1 from public.bookings b where b.slot_id = old.id and b.status = 'accepted') then
      raise exception 'slot already happened';
    end if;
    if exists (select 1 from public.bookings b where b.slot_id = old.id and b.status in ('pending', 'accepted')) then
      raise exception 'use cancel';
    end if;
  end if;
  insert into public.notifications (user_id, type, slot_id, slot_title)
  select b.user_id, 'slot_cancelled', null, old.title from public.bookings b
  where b.slot_id = old.id and b.status in ('pending', 'accepted') and old.starts_at > now();
  return old;
end;
$$;

-- ---------------------------------------------------------------------------
-- Changing a slot
-- ---------------------------------------------------------------------------
create or replace function public.slots_before_update()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  accepted int;
  big boolean;
begin
  if new.kind <> old.kind then raise exception 'cannot change type'; end if;
  if new.host_id <> old.host_id then raise exception 'cannot change host'; end if;
  -- Scheduled jobs, admin tools with the service key, and cancel_slot aren't bound by the host rules
  if auth.uid() is null or coalesce(current_setting('dentpass.cancelling', true), '') = 'on' then
    new.updated_at := now();
    return new;
  end if;
  -- Cancelling goes through cancel_slot; a cancelled slot stays as it is
  if new.cancelled_at is distinct from old.cancelled_at or new.cancel_reason is distinct from old.cancel_reason
     or new.time_changes is distinct from old.time_changes then
    raise exception 'not allowed';
  end if;
  if old.cancelled_at is not null and (new.is_open or new.starts_at is distinct from old.starts_at) then
    raise exception 'slot cancelled';
  end if;

  big := new.starts_at is distinct from old.starts_at or new.ends_at is distinct from old.ends_at
      or new.address is distinct from old.address or new.area is distinct from old.area
      or new.lat is distinct from old.lat or new.lng is distinct from old.lng;

  -- Once started, only the wording, photos and "taking requests"
  if old.starts_at <= now() and (big or new.price_egp is distinct from old.price_egp
       or new.capacity is distinct from old.capacity or new.open_to is distinct from old.open_to
       or new.need_role is distinct from old.need_role or new.negotiable is distinct from old.negotiable) then
    raise exception 'already started';
  end if;
  if (new.starts_at is distinct from old.starts_at or new.ends_at is distinct from old.ends_at)
     and new.starts_at <= now() then
    raise exception 'time in the past';
  end if;
  select count(*) into accepted from public.bookings where slot_id = new.id and status = 'accepted';
  if new.capacity < accepted then raise exception 'capacity below accepted'; end if;

  -- The last 24 hours: nothing important changes (cancelling is still possible)
  if old.starts_at - now() < interval '24 hours' and (big or new.price_egp is distinct from old.price_egp
       or new.capacity is distinct from old.capacity or new.open_to is distinct from old.open_to
       or new.need_role is distinct from old.need_role or new.negotiable is distinct from old.negotiable) then
    raise exception 'too close to start';
  end if;

  if accepted > 0 then
    -- What accepted people agreed to stays the same
    if new.price_egp is distinct from old.price_egp or new.negotiable is distinct from old.negotiable
       or new.open_to is distinct from old.open_to or new.need_role is distinct from old.need_role then
      raise exception 'locked after acceptance';
    end if;
    -- Date, time or place: once, and the accepted people must confirm
    if big then
      if old.time_changes >= 1 then raise exception 'only one change'; end if;
      new.time_changes := old.time_changes + 1;
      update public.bookings set confirm_needed = true, updated_at = now()
       where slot_id = new.id and status = 'accepted';
      insert into public.notifications (user_id, type, slot_id)
      select b.user_id, 'slot_changed_confirm', new.id from public.bookings b
       where b.slot_id = new.id and b.status = 'accepted';
    end if;
  end if;
  new.updated_at := now();
  return new;
end;
$$;

-- People who only asked (not accepted yet) hear about date, time or place changes
create or replace function public.slots_after_update()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if old.cancelled_at is null and new.cancelled_at is null
     and (new.starts_at, new.ends_at, new.address, new.area)
         is distinct from (old.starts_at, old.ends_at, old.address, old.area) then
    insert into public.notifications (user_id, type, slot_id)
    select b.user_id, 'slot_updated', new.id from public.bookings b
    where b.slot_id = new.id and b.status = 'pending';
  end if;
  return null;
end;
$$;

-- Accepted guests confirm a changed date, time or place
create or replace function public.confirm_booking(p_booking uuid)
returns public.bookings
language plpgsql security definer set search_path = public as $$
declare
  b public.bookings;
begin
  select * into b from public.bookings where id = p_booking and user_id = auth.uid() for update;
  if b.id is null then raise exception 'booking not found'; end if;
  if b.status <> 'accepted' then raise exception 'cannot confirm'; end if;
  update public.bookings set confirm_needed = false, updated_at = now() where id = b.id returning * into b;
  return b;
end;
$$;

-- The guest says the refund arrived
create or replace function public.confirm_refund(p_booking uuid)
returns public.bookings
language plpgsql security definer set search_path = public as $$
declare
  b public.bookings;
  host uuid;
begin
  select * into b from public.bookings where id = p_booking and user_id = auth.uid() for update;
  if b.id is null then raise exception 'booking not found'; end if;
  if not b.refund_due then return b; end if;
  update public.bookings set refund_due = false, refunded_at = now(), updated_at = now() where id = b.id returning * into b;
  select host_id into host from public.slots where id = b.slot_id;
  perform public.notify(host, 'refund_confirmed', b.slot_id, b.id);
  return b;
end;
$$;

-- ---------------------------------------------------------------------------
-- Guests cancel (late ones are recorded)
-- ---------------------------------------------------------------------------
create or replace function public.cancel_booking(p_booking uuid)
returns public.bookings
language plpgsql security definer set search_path = public as $$
declare
  b public.bookings;
  s public.slots;
  v_slot uuid;
  late boolean;
begin
  select x.slot_id into v_slot from public.bookings x where x.id = p_booking and x.user_id = auth.uid();
  if v_slot is null then raise exception 'booking not found'; end if;
  select * into s from public.slots where id = v_slot for update;
  select * into b from public.bookings where id = p_booking for update;
  if b.status not in ('pending', 'accepted') then raise exception 'cannot cancel'; end if;
  if s.starts_at <= now() then raise exception 'already started'; end if;
  -- Late: accepted, under 24 hours to go, and the host didn't change anything
  late := b.status = 'accepted' and not b.confirm_needed and s.starts_at - now() < interval '24 hours';
  update public.bookings set status = 'cancelled', cancelled_by = 'guest', confirm_needed = false, updated_at = now()
   where id = b.id returning * into b;
  perform public.notify(s.host_id, 'booking_cancelled', s.id, b.id);
  if late then perform public.add_strike(b.user_id, 'guest_late_cancel', s.id); end if;
  return b;
end;
$$;

-- Requests: not while paused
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
  if public.strikes_count(me.id, 'guest_late_cancel') >= 3 then raise exception 'booking paused'; end if;

  select * into s from public.slots where id = p_slot for update;
  if s.id is null then raise exception 'slot not found'; end if;
  if s.host_id = me.id then raise exception 'cannot book own slot'; end if;
  if not s.is_open or s.cancelled_at is not null or s.starts_at <= now() then raise exception 'slot closed'; end if;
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
        fee_egp = excluded.fee_egp, offer_egp = excluded.offer_egp, paid_at = null, cancelled_by = null,
        confirm_needed = false, refund_due = false, refunded_at = null, updated_at = now()
    where public.bookings.status::text in ('cancelled', 'declined', 'expired')
  returning * into result;

  if result.id is null then raise exception 'already booked'; end if;

  perform public.notify(s.host_id, 'booking_requested', s.id, result.id);
  return result;
end;
$$;

-- Posting: not while paused
create or replace function public.limit_activity()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_table_name = 'slots' then
    if auth.uid() is not null and public.strikes_count(auth.uid(), 'host_late_cancel') >= 2 then
      raise exception 'posting paused';
    end if;
    perform public.throttle('post', 20, interval '1 day');
  elsif tg_table_name = 'bookings' then
    perform public.throttle('book', 40, interval '1 day');
  elsif tg_table_name = 'reports' then
    perform public.throttle('report', 10, interval '1 day');
  elsif tg_table_name = 'slot_alerts' then
    if (select count(*) from public.slot_alerts where user_id = new.user_id) >= 20 then
      raise exception 'too many alerts';
    end if;
  elsif tg_table_name = 'push_subscriptions' then
    if (select count(*) from public.push_subscriptions where user_id = new.user_id) >= 10 then
      delete from public.push_subscriptions where id in (
        select id from public.push_subscriptions where user_id = new.user_id order by created_at limit 1);
    end if;
  end if;
  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- Scheduled: unanswered requests expire; unconfirmed changes release the guest (12 hours before)
-- ---------------------------------------------------------------------------
create or replace function public.expire_requests()
returns int language plpgsql security definer set search_path = public as $$
declare
  n int;
  m int;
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

  with released as (
    update public.bookings b
       set status = 'cancelled', cancelled_by = 'system', confirm_needed = false,
           refund_due = (b.paid_at is not null), updated_at = now()
      from public.slots s
     where s.id = b.slot_id and b.status = 'accepted' and b.confirm_needed
       and s.starts_at - now() < interval '12 hours'
    returning b.id, b.user_id, b.slot_id, s.host_id
  ), told as (
    insert into public.notifications (user_id, type, slot_id, booking_id)
    select user_id, 'booking_released', slot_id, id from released
    union all
    select host_id, 'booking_cancelled', slot_id, id from released
    returning 1
  )
  select count(*) into m from told;
  return n + m;
end;
$$;

-- ---------------------------------------------------------------------------
-- What the app reads
-- ---------------------------------------------------------------------------
drop function if exists public.get_slot(uuid);
create function public.get_slot(p_slot uuid)
returns table (
  id uuid, host_id uuid, host_name text, kind public.slot_kind, title text, description text,
  area text, address text, starts_at timestamptz, ends_at timestamptz, capacity int, taken int,
  price_egp int, need_role public.member_role, photo_path text, is_open boolean, host_phone text,
  photo_paths text[], lat double precision, lng double precision, host_rating numeric, host_reviews int,
  exact_location boolean, negotiable boolean, host_instapay text, host_avatar text, open_to public.member_role[],
  cancelled_at timestamptz, cancel_reason text, cancel_note text, time_changes int, host_late_cancels int
)
language plpgsql stable security definer set search_path = public as $$
declare
  insider boolean;
begin
  if not (public.is_approved() or public.is_admin()
          or exists (select 1 from public.slots where slots.id = p_slot and slots.host_id = auth.uid())) then
    raise exception 'not approved';
  end if;
  select exists (select 1 from public.slots x where x.id = p_slot and x.host_id = auth.uid())
      or exists (select 1 from public.bookings b where b.slot_id = p_slot and b.user_id = auth.uid() and b.status = 'accepted')
    into insider;
  return query
    select s.id, s.host_id, p.full_name, s.kind, s.title, s.description, s.area,
           case when insider then s.address else '' end,
           s.starts_at, s.ends_at, s.capacity, public.slot_taken(s.id), s.price_egp, s.need_role,
           s.photo_path, s.is_open,
           case when insider and s.host_id <> auth.uid() then p.phone else null end,
           s.photo_paths,
           case when insider then s.lat else round(s.lat::numeric, 2)::double precision end,
           case when insider then s.lng else round(s.lng::numeric, 2)::double precision end,
           r.rating, r.reviews, insider, s.negotiable,
           case when insider and s.host_id <> auth.uid() then p.instapay else null end,
           p.avatar_path, s.open_to, s.cancelled_at, s.cancel_reason, s.cancel_note, s.time_changes,
           (select count(*)::int from public.strikes k where k.user_id = s.host_id and k.kind = 'host_late_cancel'
             and k.created_at > now() - interval '365 days')
    from public.slots s
    join public.profiles p on p.id = s.host_id
    cross join lateral public.member_rating(s.host_id) r
    where s.id = p_slot;
end;
$$;

create or replace function public.my_bookings()
returns json language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  return coalesce((
    select json_agg(row_to_json(x) order by x.created_at desc)
    from (
      select b.id, b.slot_id, b.user_id, b.status, b.message, b.price_egp, b.fee_egp, b.offer_egp, b.paid_at,
             b.created_at, b.updated_at, b.cancelled_by, b.confirm_needed, b.refund_due, b.refunded_at,
             json_build_object(
               'id', s.id, 'host_id', s.host_id, 'host_name', p.full_name, 'kind', s.kind, 'title', s.title,
               'description', s.description, 'area', s.area,
               'address', case when b.status = 'accepted' then s.address else '' end,
               'starts_at', s.starts_at, 'ends_at', s.ends_at, 'capacity', s.capacity, 'taken', public.slot_taken(s.id),
               'price_egp', s.price_egp, 'need_role', s.need_role, 'photo_path', s.photo_path, 'is_open', s.is_open,
               'photo_paths', s.photo_paths, 'negotiable', s.negotiable, 'open_to', s.open_to,
               'cancelled_at', s.cancelled_at, 'cancel_reason', s.cancel_reason, 'cancel_note', s.cancel_note,
               'lat', case when b.status = 'accepted' then s.lat else round(s.lat::numeric, 2)::double precision end,
               'lng', case when b.status = 'accepted' then s.lng else round(s.lng::numeric, 2)::double precision end
             ) as slots
      from public.bookings b
      join public.slots s on s.id = b.slot_id
      join public.profiles p on p.id = s.host_id
      where b.user_id = auth.uid()
      order by b.created_at desc
      limit 200
    ) x
  ), '[]'::json);
end;
$$;

drop function if exists public.get_slot_requests(uuid);
create function public.get_slot_requests(p_slot uuid)
returns table (
  id uuid, user_id uuid, status public.booking_status, message text, created_at timestamptz,
  full_name text, role public.member_role, phone text, price_egp int, fee_egp int,
  rating numeric, reviews int, reviewed boolean, verified boolean, offer_egp int, paid_at timestamptz,
  cancelled_by text, confirm_needed boolean, refund_due boolean, refunded_at timestamptz, late_cancels int
)
language plpgsql stable security definer set search_path = public as $$
begin
  if not exists (select 1 from public.slots s where s.id = p_slot and s.host_id = auth.uid()) then
    raise exception 'not your slot';
  end if;
  return query
    select b.id, b.user_id, b.status, b.message, b.created_at, p.full_name, p.role,
           case when b.status = 'accepted' then p.phone else null end, b.price_egp, b.fee_egp,
           r.rating, r.reviews,
           exists (select 1 from public.reviews v where v.booking_id = b.id and v.reviewer_id = auth.uid()),
           p.status = 'approved', b.offer_egp, b.paid_at, b.cancelled_by, b.confirm_needed, b.refund_due, b.refunded_at,
           (select count(*)::int from public.strikes k where k.user_id = b.user_id and k.kind = 'guest_late_cancel'
             and k.created_at > now() - interval '365 days')
    from public.bookings b
    join public.profiles p on p.id = b.user_id
    cross join lateral public.member_rating(b.user_id) r
    where b.slot_id = p_slot
    order by b.created_at;
end;
$$;

drop function if exists public.get_member(uuid);
create function public.get_member(p_user uuid)
returns table (
  id uuid, full_name text, role public.member_role, area text, bio text, avatar_path text,
  member_since timestamptz, rating numeric, reviews int, hosted int, attended int, verified boolean,
  host_cancelled int, late_cancels int
)
language plpgsql stable security definer set search_path = public as $$
begin
  if not (public.is_member() or p_user = auth.uid() or public.is_admin()) then raise exception 'not approved'; end if;
  return query
    select p.id, p.full_name, p.role, p.area, p.bio, p.avatar_path, p.created_at,
           r.rating, r.reviews,
           (select count(*)::int from public.slots s where s.host_id = p.id),
           (select count(*)::int from public.bookings b join public.slots s on s.id = b.slot_id
             where b.user_id = p.id and b.status = 'accepted' and s.ends_at < now()),
           p.status = 'approved',
           -- Slots this host cancelled after accepting someone, in the last year
           (select count(*)::int from public.slots s where s.host_id = p.id and s.cancelled_at > now() - interval '365 days'
             and exists (select 1 from public.bookings b where b.slot_id = s.id and b.cancelled_by = 'host')),
           (select count(*)::int from public.strikes k where k.user_id = p.id and k.created_at > now() - interval '365 days')
    from public.profiles p, public.member_rating(p.id) r
    where p.id = p_user
      and (p.id = auth.uid() or public.is_admin()
           or (p.status::text <> 'suspended' and char_length(p.full_name) > 0));
end;
$$;

-- Admin: members with active strikes, and lifting a pause
drop function if exists public.admin_members(text, text, text);
create function public.admin_members(p_status text default null, p_role text default null, p_query text default null)
returns table (
  id uuid, full_name text, phone text, role public.member_role, area text, status public.verification_status,
  is_admin boolean, avatar_path text, rejection_reason text, created_at timestamptz, syndicate_no text,
  posts int, bookings int, rating numeric, reviews int, reports int, strikes int, paused boolean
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
           public.strikes_count(p.id, 'host_late_cancel') >= 2 or public.strikes_count(p.id, 'guest_late_cancel') >= 3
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

create or replace function public.admin_clear_strikes(p_user uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'admins only'; end if;
  update public.strikes set cleared_at = now() where user_id = p_user and cleared_at is null;
  perform public.notify(p_user, 'pause_lifted', null, null);
end;
$$;

-- ---------------------------------------------------------------------------
-- Who may run what
-- ---------------------------------------------------------------------------
revoke execute on function public.strikes_count, public.add_strike, public.expire_requests, public.slots_before_update,
  public.slots_after_update, public.slots_before_delete, public.limit_activity from public, anon, authenticated;
grant execute on function public.cancel_slot, public.confirm_booking, public.confirm_refund, public.cancel_booking,
  public.book_slot, public.get_slot, public.my_bookings, public.get_slot_requests, public.get_member,
  public.admin_members, public.admin_clear_strikes to authenticated;
revoke execute on function public.get_slot, public.get_slot_requests, public.get_member, public.admin_members,
  public.admin_clear_strikes, public.cancel_slot, public.confirm_booking, public.confirm_refund from anon;
