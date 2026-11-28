-- Who each slot is for. Hosts pick: dentists, dental nurses / assistants, students.
-- Cover slots keep need_role (one group). Only verified dentists post.

alter table public.slots add column if not exists open_to public.member_role[];
update public.slots set open_to = case
    when kind = 'cover' then array[coalesce(need_role, 'dentist'::public.member_role)]
    when kind = 'rent' then array['dentist'::public.member_role]
    else array['dentist', 'assistant', 'student']::public.member_role[]
  end
where open_to is null;
alter table public.slots alter column open_to set default array['dentist', 'assistant', 'student']::public.member_role[];
alter table public.slots alter column open_to set not null;
alter table public.slots drop constraint if exists slots_open_to_not_empty;
alter table public.slots add constraint slots_open_to_not_empty check (cardinality(open_to) > 0);

-- Cover slots: open_to always follows need_role
create or replace function public.slots_sync_open_to()
returns trigger language plpgsql as $$
begin
  if new.kind = 'cover' then new.open_to := array[coalesce(new.need_role, 'dentist'::public.member_role)]; end if;
  return new;
end;
$$;
drop trigger if exists slots_sync_open_to on public.slots;
create trigger slots_sync_open_to before insert or update on public.slots
  for each row execute function public.slots_sync_open_to();

-- The viewer's group
create or replace function public.my_role()
returns public.member_role language sql stable security definer set search_path = public as $$
  select role from public.profiles where id = auth.uid();
$$;

-- Posting: verified dentists only
drop policy if exists "verified members post slots" on public.slots;
create policy "verified members post slots" on public.slots
  for insert to authenticated
  with check (host_id = auth.uid() and public.is_verified() and public.my_role() = 'dentist' and starts_at > now());

-- Papers: dentists send the syndicate card and number, students their student card; everyone their ID
create or replace function public.protect_profile_fields()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if public.is_admin() or auth.uid() is null then
    return new;
  end if;
  if new.is_admin is distinct from old.is_admin then
    raise exception 'not allowed to change admin flag';
  end if;
  if old.status in ('pending', 'approved') and (
       new.role is distinct from old.role
       or new.syndicate_no is distinct from old.syndicate_no
       or new.card_path is distinct from old.card_path
       or new.id_path is distinct from old.id_path
       or new.full_name is distinct from old.full_name) then
    raise exception 'checked details are locked';
  end if;
  if new.status is distinct from old.status then
    if not (old.status in ('unverified', 'rejected') and new.status = 'pending') then
      raise exception 'not allowed to change verification status';
    end if;
    if new.id_path is null
       or (new.role::text = 'dentist' and (new.card_path is null or new.syndicate_no is null))
       or (new.role::text = 'student' and new.card_path is null) then
      raise exception 'documents missing';
    end if;
    new.submitted_at := now();
    new.rejection_reason := null;
  end if;
  return new;
end;
$$;

-- Booking: the slot must be open to your group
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
    where public.bookings.status in ('cancelled', 'declined')
  returning * into result;

  if result.id is null then raise exception 'already booked'; end if;

  perform public.notify(s.host_id, 'booking_requested', s.id, result.id);
  return result;
end;
$$;

-- Feed: only slots open to the viewer's group (a host's own page lists everything)
drop function if exists public.get_feed(public.slot_kind[], text, text, timestamptz, timestamptz, uuid);
create function public.get_feed(
  p_kind public.slot_kind[] default null,
  p_area text default null,
  p_query text default null,
  p_from timestamptz default null,
  p_to timestamptz default null,
  p_host uuid default null
)
returns table (
  id uuid, host_id uuid, host_name text, kind public.slot_kind, title text, description text,
  area text, address text, starts_at timestamptz, ends_at timestamptz, capacity int, taken int,
  price_egp int, need_role public.member_role, photo_path text, is_open boolean,
  photo_paths text[], lat double precision, lng double precision, host_rating numeric, host_reviews int,
  negotiable boolean, open_to public.member_role[]
)
language plpgsql stable security definer set search_path = public as $$
declare
  mine public.member_role := public.my_role();
begin
  if not public.is_approved() then raise exception 'not approved'; end if;
  return query
    select s.id, s.host_id, p.full_name, s.kind, s.title, s.description, s.area, ''::text,
           s.starts_at, s.ends_at, s.capacity, public.slot_taken(s.id), s.price_egp, s.need_role,
           s.photo_path, s.is_open, s.photo_paths,
           round(s.lat::numeric, 2)::double precision, round(s.lng::numeric, 2)::double precision,
           r.rating, r.reviews, s.negotiable, s.open_to
    from public.slots s
    join public.profiles p on p.id = s.host_id
    cross join lateral public.member_rating(s.host_id) r
    where s.is_open
      and s.starts_at > now()
      and p.status = 'approved'
      and (mine = any (s.open_to) or s.host_id = auth.uid() or (p_host is not null and p_host = auth.uid()))
      and (p_kind is null or s.kind = any (p_kind))
      and (p_area is null or s.area = p_area)
      and (p_host is null or s.host_id = p_host)
      and (p_from is null or s.starts_at >= p_from)
      and (p_to is null or s.starts_at < p_to)
      and (p_query is null or p_query = ''
           or s.title ilike '%' || p_query || '%'
           or s.description ilike '%' || p_query || '%'
           or p.full_name ilike '%' || p_query || '%')
    order by s.starts_at
    limit 200;
end;
$$;

-- Slot page and shared preview: say who it's for
drop function if exists public.get_slot(uuid);
create function public.get_slot(p_slot uuid)
returns table (
  id uuid, host_id uuid, host_name text, kind public.slot_kind, title text, description text,
  area text, address text, starts_at timestamptz, ends_at timestamptz, capacity int, taken int,
  price_egp int, need_role public.member_role, photo_path text, is_open boolean, host_phone text,
  photo_paths text[], lat double precision, lng double precision, host_rating numeric, host_reviews int,
  exact_location boolean, negotiable boolean, host_instapay text, host_avatar text, open_to public.member_role[]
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
           p.avatar_path, s.open_to
    from public.slots s
    join public.profiles p on p.id = s.host_id
    cross join lateral public.member_rating(s.host_id) r
    where s.id = p_slot;
end;
$$;

drop function if exists public.public_slot(uuid);
create function public.public_slot(p_slot uuid)
returns table (
  id uuid, host_name text, kind public.slot_kind, title text, description text, area text,
  starts_at timestamptz, ends_at timestamptz, capacity int, taken int, price_egp int,
  need_role public.member_role, negotiable boolean, photo_paths text[], host_rating numeric, host_reviews int,
  open_to public.member_role[]
)
language sql stable security definer set search_path = public as $$
  select s.id, p.full_name, s.kind, s.title, s.description, s.area, s.starts_at, s.ends_at, s.capacity,
         public.slot_taken(s.id), s.price_egp, s.need_role, s.negotiable, s.photo_paths, r.rating, r.reviews, s.open_to
  from public.slots s
  join public.profiles p on p.id = s.host_id
  cross join lateral public.member_rating(s.host_id) r
  where s.id = p_slot and s.is_open and s.starts_at > now() and p.status = 'approved';
$$;

-- Alerts only for slots the person could book
create or replace function public.slots_alert_matches()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into public.notifications (user_id, type, slot_id)
  select distinct a.user_id, 'new_slot', new.id
  from public.slot_alerts a
  join public.profiles p on p.id = a.user_id and p.status::text <> 'suspended'
  where a.user_id <> new.host_id
    and p.role = any (new.open_to)
    and (a.kinds is null or new.kind = any (a.kinds))
    and (a.area is null or a.area = new.area);
  return null;
end;
$$;

revoke execute on function public.get_feed, public.get_slot, public.book_slot, public.my_role from public, anon;
grant execute on function public.get_feed, public.get_slot, public.book_slot, public.my_role to authenticated;
revoke execute on function public.public_slot from public;
grant execute on function public.public_slot to anon, authenticated;
