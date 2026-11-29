-- Speed: Home gets everything in one request, and the lookups the feed repeats are indexed.

-- Counting taken places and accepted bookings per slot
create index if not exists bookings_slot_status_idx on public.bookings (slot_id, status);

-- Home in one request: next booking, requests waiting, next hosted slot, and a finished booking to rate
create or replace function public.my_home()
returns json language plpgsql stable security definer set search_path = public as $$
declare
  next_slot json;
  to_rate json;
begin
  if not public.is_approved() then raise exception 'not approved'; end if;
  select json_build_object('booking_id', b.id, 'slot_id', s.id, 'title', s.title, 'kind', s.kind,
                           'starts_at', s.starts_at, 'ends_at', s.ends_at, 'area', s.area, 'address', s.address,
                           'lat', s.lat, 'lng', s.lng, 'host_name', p.full_name, 'host_phone', p.phone)
    into next_slot
  from public.bookings b
  join public.slots s on s.id = b.slot_id
  join public.profiles p on p.id = s.host_id
  where b.user_id = auth.uid() and b.status = 'accepted' and s.ends_at > now()
  order by s.starts_at
  limit 1;

  -- Finished in the last two weeks and not rated yet
  select json_build_object('booking_id', b.id, 'slot_id', s.id, 'title', s.title)
    into to_rate
  from public.bookings b
  join public.slots s on s.id = b.slot_id
  where b.user_id = auth.uid() and b.status = 'accepted'
    and s.ends_at < now() and s.ends_at > now() - interval '14 days'
    and not exists (select 1 from public.reviews v where v.booking_id = b.id and v.reviewer_id = auth.uid())
  order by s.ends_at desc
  limit 1;

  return json_build_object(
    'next', next_slot,
    'to_rate', to_rate,
    'waiting', (select count(*) from public.bookings b join public.slots s on s.id = b.slot_id
                 where s.host_id = auth.uid() and b.status = 'pending' and s.ends_at > now()),
    'hosting_next', (select json_build_object('slot_id', s.id, 'title', s.title, 'starts_at', s.starts_at,
                                              'accepted', (select count(*) from public.bookings b
                                                           where b.slot_id = s.id and b.status = 'accepted'))
                     from public.slots s where s.host_id = auth.uid() and s.ends_at > now()
                     order by s.starts_at limit 1)
  );
end;
$$;
