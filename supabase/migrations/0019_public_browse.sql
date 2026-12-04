-- Browsing before signing up: visitors see open, upcoming slots of approved hosts with the
-- same public details a shared slot link shows (no address, no phone, no host id).
-- Test accounts' slots never show here.

create or replace function public.public_slots(p_kind public.slot_kind default null, p_area text default null, p_limit int default 30)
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
  where s.is_open and s.starts_at > now() and p.status = 'approved' and not coalesce(p.is_tester, false)
    and (p_kind is null or s.kind = p_kind)
    and (p_area is null or s.area = p_area)
  order by s.starts_at
  limit least(greatest(coalesce(p_limit, 30), 1), 60);
$$;

revoke execute on function public.public_slots from public;
grant execute on function public.public_slots to anon, authenticated;
