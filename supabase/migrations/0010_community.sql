-- Community: a directory of hosts for members, a member count that admins switch on,
-- and a fuller members list for admins.

-- Admins decide when the app starts showing how many people are on DentPass
alter table public.app_settings add column if not exists show_member_count boolean not null default false;

-- ---------------------------------------------------------------------------
-- Hosts: verified dentists who have posted at least once
-- ---------------------------------------------------------------------------
create or replace function public.get_hosts(p_area text default null, p_query text default null)
returns table (
  id uuid, full_name text, area text, bio text, avatar_path text, member_since timestamptz,
  rating numeric, reviews int, hosted int, upcoming int
)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_approved() then raise exception 'not approved'; end if;
  return query
    select p.id, p.full_name, p.area, p.bio, p.avatar_path, p.created_at, r.rating, r.reviews,
           (select count(*)::int from public.slots s where s.host_id = p.id),
           (select count(*)::int from public.slots s
             where s.host_id = p.id and s.is_open and s.starts_at > now()
               and public.my_role() = any (s.open_to))
    from public.profiles p
    cross join lateral public.member_rating(p.id) r
    where p.status = 'approved' and p.role = 'dentist'
      and exists (select 1 from public.slots s where s.host_id = p.id)
      and (p_area is null or p.area = p_area)
      and (p_query is null or p_query = '' or p.full_name ilike '%' || p_query || '%' or p.bio ilike '%' || p_query || '%')
    order by 10 desc, r.rating desc nulls last, 9 desc, p.full_name
    limit 200;
end;
$$;

-- ---------------------------------------------------------------------------
-- How many people: shown in the app only when an admin switches it on
-- ---------------------------------------------------------------------------
create or replace function public.member_counts()
returns json language plpgsql stable security definer set search_path = public as $$
declare
  shown boolean;
begin
  if not (public.is_approved() or public.is_admin()) then raise exception 'not approved'; end if;
  select show_member_count into shown from public.app_settings;
  if not coalesce(shown, false) and not public.is_admin() then
    return json_build_object('show', false);
  end if;
  return json_build_object(
    'show', coalesce(shown, false),
    'members', (select count(*) from public.profiles where status::text <> 'suspended' and char_length(full_name) > 0),
    'dentists', (select count(*) from public.profiles where role = 'dentist' and status::text <> 'suspended' and char_length(full_name) > 0),
    'nurses', (select count(*) from public.profiles where role = 'assistant' and status::text <> 'suspended' and char_length(full_name) > 0),
    'students', (select count(*) from public.profiles where role::text = 'student' and status::text <> 'suspended' and char_length(full_name) > 0),
    'verified', (select count(*) from public.profiles where status = 'approved'),
    'hosts', (select count(distinct host_id) from public.slots)
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- Admin: members with what they've done
-- ---------------------------------------------------------------------------
create or replace function public.admin_members(p_status text default null, p_role text default null, p_query text default null)
returns table (
  id uuid, full_name text, phone text, role public.member_role, area text, status public.verification_status,
  is_admin boolean, avatar_path text, rejection_reason text, created_at timestamptz, syndicate_no text,
  posts int, bookings int, rating numeric, reviews int, reports int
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
           (select count(*)::int from public.reports x where x.member_id = p.id)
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

-- Overview: each group and new sign-ups
create or replace function public.admin_overview()
returns json language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'admins only'; end if;
  return json_build_object(
    'members', (select count(*) from public.profiles where status = 'approved'),
    'unverified', (select count(*) from public.profiles
                    where status::text in ('unverified', 'rejected') and char_length(full_name) > 0),
    'waiting', (select count(*) from public.profiles where status = 'pending'),
    'suspended', (select count(*) from public.profiles where status::text = 'suspended'),
    'all_members', (select count(*) from public.profiles where char_length(full_name) > 0),
    'dentists', (select count(*) from public.profiles where role = 'dentist' and char_length(full_name) > 0),
    'nurses', (select count(*) from public.profiles where role = 'assistant' and char_length(full_name) > 0),
    'students', (select count(*) from public.profiles where role::text = 'student' and char_length(full_name) > 0),
    'new_7d', (select count(*) from public.profiles where created_at > now() - interval '7 days' and char_length(full_name) > 0),
    'hosts', (select count(distinct host_id) from public.slots),
    'open_slots', (select count(*) from public.slots where is_open and starts_at > now()),
    'bookings_30d', (select count(*) from public.bookings where created_at > now() - interval '30 days'),
    'accepted_30d', (select count(*) from public.bookings where status = 'accepted' and updated_at > now() - interval '30 days'),
    'fees_30d', (select coalesce(sum(fee_egp), 0) from public.bookings where status = 'accepted' and updated_at > now() - interval '30 days')
  );
end;
$$;

revoke execute on function public.get_hosts, public.member_counts, public.admin_members from public, anon;
grant execute on function public.get_hosts, public.member_counts, public.admin_members to authenticated;
