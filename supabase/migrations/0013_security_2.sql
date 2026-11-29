-- Security, second pass.

-- 1. Clinic addresses and exact locations stay private until a booking is accepted.
--    Members could read every slot row directly (including the address); now only the host and admins can.
--    Everyone else gets slots through the app's functions, which hide the address until acceptance.
drop policy if exists "approved members read slots" on public.slots;
drop policy if exists "hosts and admins read slots" on public.slots;
create policy "hosts and admins read slots" on public.slots
  for select to authenticated using (host_id = auth.uid() or public.is_admin());

-- My bookings, with each slot: address and exact location only once accepted
create or replace function public.my_bookings()
returns json language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  return coalesce((
    select json_agg(row_to_json(x) order by x.created_at desc)
    from (
      select b.id, b.slot_id, b.user_id, b.status, b.message, b.price_egp, b.fee_egp, b.offer_egp, b.paid_at,
             b.created_at, b.updated_at,
             json_build_object(
               'id', s.id, 'host_id', s.host_id, 'host_name', p.full_name, 'kind', s.kind, 'title', s.title,
               'description', s.description, 'area', s.area,
               'address', case when b.status = 'accepted' then s.address else '' end,
               'starts_at', s.starts_at, 'ends_at', s.ends_at, 'capacity', s.capacity, 'taken', public.slot_taken(s.id),
               'price_egp', s.price_egp, 'need_role', s.need_role, 'photo_path', s.photo_path, 'is_open', s.is_open,
               'photo_paths', s.photo_paths, 'negotiable', s.negotiable, 'open_to', s.open_to,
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
revoke execute on function public.my_bookings from public, anon;
grant execute on function public.my_bookings to authenticated;

-- 2. An unused view that listed every verified member's name, role and area to all members
drop view if exists public.public_profiles;

-- 3. Papers and photos must be your own files: nobody can point their profile at someone else's ID
alter table public.profiles drop constraint if exists profiles_own_files;
alter table public.profiles add constraint profiles_own_files check (
  (card_path is null or card_path like id::text || '/%')
  and (id_path is null or id_path like id::text || '/%')
  and (avatar_path is null or avatar_path like id::text || '/%')
) not valid;

create or replace function public.paths_in_folder(p_paths text[], p_owner uuid)
returns boolean language sql immutable set search_path = public as $$
  select coalesce(bool_and(p like p_owner::text || '/%'), true) from unnest(p_paths) p;
$$;
revoke execute on function public.paths_in_folder from public, anon;
grant execute on function public.paths_in_folder to authenticated;

alter table public.slots drop constraint if exists slots_own_photos;
alter table public.slots add constraint slots_own_photos check (
  (photo_path is null or photo_path like host_id::text || '/%')
  and public.paths_in_folder(photo_paths, host_id)
) not valid;
