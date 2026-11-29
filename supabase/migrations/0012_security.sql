-- Security hardening after a review of every table, function and storage rule.

-- ---------------------------------------------------------------------------
-- 1. Functions: closed by default, opened one by one
-- ---------------------------------------------------------------------------
-- Postgres lets everyone (even people who aren't signed in) run any new function.
-- Internal helpers like notify() must only run inside other functions, never be called directly.
do $$
declare
  f record;
begin
  for f in
    select p.oid::regprocedure as sig
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.prokind = 'f'
      and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')  -- skip extension functions
  loop
    execute format('revoke execute on function %s from public, anon, authenticated', f.sig);
    execute format('grant execute on function %s to service_role', f.sig);
  end loop;
end;
$$;

-- New functions start closed too
alter default privileges in schema public revoke execute on functions from public;
alter default privileges in schema public revoke execute on functions from anon, authenticated;

-- What the app calls when signed in
grant execute on function
  public.get_feed, public.get_slot, public.get_slot_requests, public.book_slot, public.respond_booking,
  public.cancel_booking, public.submit_review, public.get_member, public.get_reviews, public.my_home,
  public.mark_paid, public.host_statement, public.mark_fees_paid, public.get_hosts, public.member_counts,
  public.save_push_subscription, public.remove_push_subscription, public.delete_my_account,
  public.set_verification, public.set_member_status, public.admin_overview, public.admin_reports,
  public.admin_fees, public.confirm_fees, public.admin_members
to authenticated;
-- Used by the access rules on tables and files
grant execute on function public.is_admin, public.is_approved, public.is_member, public.is_verified, public.my_role
to authenticated;
-- The only thing open without an account: a shared slot's basics
grant execute on function public.public_slot to anon, authenticated;

-- ---------------------------------------------------------------------------
-- 2. Columns people may change themselves
-- ---------------------------------------------------------------------------
-- Notifications: only "read"
revoke update on public.notifications from anon, authenticated;
grant update (read) on public.notifications to authenticated;

-- Slots: the details a host edits; never the host, type, or bookkeeping columns
revoke update on public.slots from anon, authenticated;
grant update (title, description, area, address, starts_at, ends_at, capacity, price_egp, need_role, is_open,
              photo_path, photo_paths, lat, lng, negotiable, open_to)
  on public.slots to authenticated;

-- Profiles: no bookkeeping columns (the status rules stay in the trigger below)
revoke update on public.profiles from anon, authenticated;
grant update (full_name, phone, role, syndicate_no, area, card_path, id_path, status, bio, avatar_path, lang,
              accepted_terms_at, instapay)
  on public.profiles to authenticated;

-- Nothing for people who aren't signed in, on any table
revoke all on all tables in schema public from anon;
alter default privileges in schema public revoke all on tables from anon;

-- ---------------------------------------------------------------------------
-- 3. Profile rules: also protect what was saved before a suspension
-- ---------------------------------------------------------------------------
create or replace function public.protect_profile_fields()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if public.is_admin() or auth.uid() is null then
    return new;
  end if;
  if new.is_admin is distinct from old.is_admin
     or new.status_before_suspension is distinct from old.status_before_suspension
     or new.rejection_reason is distinct from old.rejection_reason
     or new.created_at is distinct from old.created_at
     or new.id is distinct from old.id then
    raise exception 'not allowed';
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
    -- Papers can be sent a few times a day at most
    perform public.throttle('verify', 5, interval '1 day');
    new.submitted_at := now();
    new.rejection_reason := null;
  end if;
  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- 4. Limits per person, so one account can't flood the app
-- ---------------------------------------------------------------------------
create table if not exists public.rate_events (
  user_id uuid not null,
  kind text not null,
  at timestamptz not null default now()
);
create index if not exists rate_events_idx on public.rate_events (user_id, kind, at desc);
alter table public.rate_events enable row level security;  -- no policies: nobody reads or writes it directly
revoke all on public.rate_events from anon, authenticated;

create or replace function public.throttle(p_kind text, p_max int, p_window interval)
returns void language plpgsql security definer set search_path = public as $$
declare
  me uuid := auth.uid();
  used int;
begin
  if me is null or public.is_admin() then return; end if;
  select count(*) into used from public.rate_events
   where user_id = me and kind = p_kind and at > now() - p_window;
  if used >= p_max then raise exception 'too many requests'; end if;
  insert into public.rate_events (user_id, kind) values (me, p_kind);
  -- Keep the table small
  delete from public.rate_events where at < now() - interval '2 days' and random() < 0.01;
end;
$$;
revoke execute on function public.throttle from public, anon, authenticated;

create or replace function public.limit_activity()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_table_name = 'slots' then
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
      -- Keep the newest devices
      delete from public.push_subscriptions where id in (
        select id from public.push_subscriptions where user_id = new.user_id order by created_at limit 1);
    end if;
  end if;
  return new;
end;
$$;
revoke execute on function public.limit_activity from public, anon, authenticated;

drop trigger if exists limit_posts on public.slots;
create trigger limit_posts before insert on public.slots for each row execute function public.limit_activity();
drop trigger if exists limit_requests on public.bookings;
create trigger limit_requests before insert on public.bookings for each row execute function public.limit_activity();
drop trigger if exists limit_reports on public.reports;
create trigger limit_reports before insert on public.reports for each row execute function public.limit_activity();
drop trigger if exists limit_alerts on public.slot_alerts;
create trigger limit_alerts before insert on public.slot_alerts for each row execute function public.limit_activity();
drop trigger if exists limit_devices on public.push_subscriptions;
create trigger limit_devices before insert on public.push_subscriptions for each row execute function public.limit_activity();

-- ---------------------------------------------------------------------------
-- 5. Checks on what's saved
-- ---------------------------------------------------------------------------
-- Phone notifications may only go to the real push services (not to any address someone saves)
alter table public.push_subscriptions drop constraint if exists push_endpoint_known;
alter table public.push_subscriptions add constraint push_endpoint_known check (
  endpoint ~ '^https://(fcm\.googleapis\.com|updates\.push\.services\.mozilla\.com|web\.push\.apple\.com|[a-z0-9.-]+\.notify\.windows\.com|[a-z0-9.-]+\.push\.apple\.com)/'
) not valid;
delete from public.push_subscriptions where not (
  endpoint ~ '^https://(fcm\.googleapis\.com|updates\.push\.services\.mozilla\.com|web\.push\.apple\.com|[a-z0-9.-]+\.notify\.windows\.com|[a-z0-9.-]+\.push\.apple\.com)/');
alter table public.push_subscriptions validate constraint push_endpoint_known;

-- Mobile numbers: digits, spaces and a leading + only
alter table public.profiles drop constraint if exists profiles_phone_format;
alter table public.profiles add constraint profiles_phone_format
  check (phone is null or phone = '' or phone ~ '^\+?[0-9 ]{7,20}$') not valid;

-- InstaPay: no spaces or line breaks
alter table public.profiles drop constraint if exists profiles_instapay_format;
alter table public.profiles add constraint profiles_instapay_format
  check (instapay is null or instapay ~ '^[A-Za-z0-9@._+-]{3,60}$') not valid;

-- Files: each person's folder has a sensible maximum
create or replace function public.files_in_my_folder(p_bucket text)
returns int language sql stable security definer set search_path = public, storage as $$
  select count(*)::int from storage.objects o
  where o.bucket_id = p_bucket and (storage.foldername(o.name))[1] = auth.uid()::text;
$$;
revoke execute on function public.files_in_my_folder from public, anon;
grant execute on function public.files_in_my_folder to authenticated;

drop policy if exists "upload own verification files" on storage.objects;
create policy "upload own verification files" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'verification' and (storage.foldername(name))[1] = auth.uid()::text
              and public.files_in_my_folder('verification') < 10);

drop policy if exists "upload own slot photos" on storage.objects;
drop policy if exists "manage own slot photos" on storage.objects;
create policy "manage own slot photos" on storage.objects
  for all to authenticated
  using (bucket_id = 'slot-photos' and (storage.foldername(name))[1] = auth.uid()::text)
  with check (bucket_id = 'slot-photos' and (storage.foldername(name))[1] = auth.uid()::text
              and public.files_in_my_folder('slot-photos') < 300);

drop policy if exists "manage own avatar" on storage.objects;
create policy "manage own avatar" on storage.objects
  for all to authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text)
  with check (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text
              and public.files_in_my_folder('avatars') < 10);
