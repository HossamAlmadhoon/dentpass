-- Waitlist for full slots. When a place opens (a request is cancelled, declined or expires),
-- everyone waiting is told at once; the first to request gets it, and the host still accepts.
-- Cover offers have no waitlist (they are not limited while pending).

create table public.waitlist (
  slot_id uuid not null references public.slots (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (slot_id, user_id)
);

alter table public.waitlist enable row level security;
create policy "read own waitlist" on public.waitlist for select using (user_id = auth.uid());

create or replace function public.join_waitlist(p_slot uuid)
returns void language plpgsql security definer set search_path = public as $$
declare
  s public.slots;
  me public.profiles;
begin
  select * into me from public.profiles where id = auth.uid();
  if me.id is null or me.status <> 'approved' then raise exception 'not approved'; end if;
  select * into s from public.slots where id = p_slot;
  if s.id is null or not s.is_open or s.starts_at <= now() then raise exception 'slot not open'; end if;
  if s.kind = 'cover' then raise exception 'no waitlist for cover'; end if;
  if s.host_id = me.id then raise exception 'cannot book own slot'; end if;
  if public.slot_taken(s.id) < s.capacity then raise exception 'places left'; end if;
  if exists (select 1 from public.bookings where slot_id = s.id and user_id = me.id and status in ('pending', 'accepted')) then
    raise exception 'already booked';
  end if;
  insert into public.waitlist (slot_id, user_id) values (s.id, me.id) on conflict do nothing;
end $$;

create or replace function public.leave_waitlist(p_slot uuid)
returns void language sql security definer set search_path = public as $$
  delete from public.waitlist where slot_id = p_slot and user_id = auth.uid();
$$;

create or replace function public.waitlist_on_booking()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  s public.slots;
  w record;
begin
  if tg_op = 'INSERT' then
    -- Requesting the slot takes you off its waitlist
    delete from public.waitlist where slot_id = new.slot_id and user_id = new.user_id;
    return new;
  end if;
  if old.status in ('pending', 'accepted') and new.status not in ('pending', 'accepted') then
    select * into s from public.slots where id = new.slot_id;
    if s.kind <> 'cover' and s.is_open and s.starts_at > now() and public.slot_taken(s.id) < s.capacity then
      for w in delete from public.waitlist where slot_id = s.id returning user_id loop
        perform public.notify(w.user_id, 'waitlist_spot', s.id, null);
      end loop;
    end if;
  end if;
  return new;
end $$;

create trigger bookings_waitlist
after insert or update of status on public.bookings
for each row execute function public.waitlist_on_booking();

revoke execute on function public.join_waitlist, public.leave_waitlist, public.waitlist_on_booking from public, anon;
grant execute on function public.join_waitlist, public.leave_waitlist to authenticated;
