-- DentPass holds the payment ("held" mode), switched on by an admin once a licensed gateway is set up.
--
-- Money for one booking (bookings.money):
--
--   none ──host accepts──▶ awaiting ──gateway says paid──▶ held ──24h after the end, no problem──▶ released ──▶ payout to host
--                             │                              │  └──guest: "all good" (after the start)──▶ released
--                             │                              │  └──guest reports a problem──▶ disputed ──admin──▶ released | refund_due
--                             │                              └──host cancels / guest cancels in time / not confirmed──▶ refund_due ──▶ refunded
--                             └──not paid in time / cancelled──▶ none (the seat goes back)
--
--   * The host enters the guest's 4-digit check-in code when they meet: proof the guest came.
--   * Late guest cancellations (accepted, under 24 hours, host changed nothing) go to the host.
--   * Payouts go to the host's InstaPay; changing it holds payouts for 48 hours.
--   * Every payment attempt is its own row (payments). A payment that lands on a booking that
--     no longer needs it (cancelled meanwhile, paid twice) is owed back.
--   * Money records stay even if a booking, slot or account goes. Accounts with money in flight can't be deleted.
--   * Cover shifts (the host pays the person covering) always stay direct.

-- ---------------------------------------------------------------------------
-- 1. Settings and columns
-- ---------------------------------------------------------------------------
alter table public.app_settings add column if not exists payments_mode text not null default 'direct'
  check (payments_mode in ('direct', 'held'));
alter table public.app_settings add column if not exists release_hours int not null default 24
  check (release_hours between 1 and 168);

alter table public.bookings add column if not exists pay_mode text not null default 'direct' check (pay_mode in ('direct', 'held'));
alter table public.bookings add column if not exists money text not null default 'none'
  check (money in ('none', 'awaiting', 'held', 'disputed', 'released', 'refund_due', 'refunded'));
alter table public.bookings add column if not exists pay_due_at timestamptz;
alter table public.bookings add column if not exists released_at timestamptz;

alter table public.profiles add column if not exists instapay_changed_at timestamptz;

-- Every attempt to pay
create table if not exists public.payments (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid references public.bookings (id) on delete set null,
  slot_id uuid references public.slots (id) on delete set null,
  guest_id uuid references public.profiles (id) on delete set null,
  host_id uuid references public.profiles (id) on delete set null,
  amount_egp int not null check (amount_egp > 0),
  provider text not null,
  provider_ref text,
  status text not null default 'created'
    check (status in ('created', 'abandoned', 'failed', 'paid', 'released', 'refund_due', 'refunded')),
  created_at timestamptz not null default now(),
  paid_at timestamptz,
  refund_ref text,
  refunded_at timestamptz,
  note text not null default ''
);
create unique index if not exists payments_provider_ref on public.payments (provider, provider_ref) where provider_ref is not null;
create index if not exists payments_booking_idx on public.payments (booking_id);
create index if not exists payments_status_idx on public.payments (status) where status in ('refund_due', 'paid');

-- Money owed to hosts
create table if not exists public.payouts (
  id uuid primary key default gen_random_uuid(),
  payment_id uuid not null unique references public.payments (id),
  booking_id uuid references public.bookings (id) on delete set null,
  slot_id uuid references public.slots (id) on delete set null,
  host_id uuid references public.profiles (id) on delete set null,
  gross_egp int not null,
  fee_egp int not null,
  net_egp int not null,
  status text not null default 'due' check (status in ('due', 'sent')),
  created_at timestamptz not null default now(),
  sent_at timestamptz,
  sent_ref text,
  sent_to text,
  sent_by uuid
);
create index if not exists payouts_host_idx on public.payouts (host_id, created_at desc);

-- Check-in codes: never readable directly (hosts can read their slots' bookings, so the code lives apart)
create table if not exists public.checkins (
  booking_id uuid primary key references public.bookings (id) on delete cascade,
  code text not null,
  attempts int not null default 0,
  checked_in_at timestamptz
);

-- Problems reported by guests
create table if not exists public.disputes (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid references public.bookings (id) on delete set null,
  payment_id uuid references public.payments (id),
  guest_id uuid references public.profiles (id) on delete set null,
  host_id uuid references public.profiles (id) on delete set null,
  reason text not null check (reason in ('host_no_show', 'not_as_described', 'other')),
  note text not null default '' check (char_length(note) <= 500),
  host_note text check (char_length(host_note) <= 500),
  created_at timestamptz not null default now(),
  resolved_at timestamptz,
  outcome text check (outcome in ('host', 'guest')),
  admin_note text check (char_length(admin_note) <= 500)
);
create index if not exists disputes_booking_idx on public.disputes (booking_id);

alter table public.payments enable row level security;
alter table public.payouts enable row level security;
alter table public.checkins enable row level security;
alter table public.disputes enable row level security;
drop policy if exists "own payments" on public.payments;
create policy "own payments" on public.payments for select to authenticated
  using (guest_id = auth.uid() or host_id = auth.uid() or public.is_admin());
drop policy if exists "own payouts" on public.payouts;
create policy "own payouts" on public.payouts for select to authenticated using (host_id = auth.uid() or public.is_admin());
-- checkins and disputes: no policies, read through the functions below
revoke all on public.payments, public.payouts, public.checkins, public.disputes from anon;
revoke insert, update, delete on public.payments, public.payouts, public.checkins, public.disputes from authenticated;
revoke select on public.checkins, public.disputes from authenticated;

-- ---------------------------------------------------------------------------
-- 2. Allowed money steps
-- ---------------------------------------------------------------------------
create or replace function public.bookings_money_guard()
returns trigger language plpgsql as $$
begin
  if new.money = old.money then return new; end if;
  -- Asking again starts from nothing (the old payment, if any, is tracked in payments)
  if new.money = 'none' and new.status = 'pending' and old.status <> 'pending' then return new; end if;
  if not (
       (old.money = 'none' and new.money = 'awaiting')
    or (old.money = 'awaiting' and new.money in ('none', 'held'))
    or (old.money = 'held' and new.money in ('released', 'disputed', 'refund_due'))
    or (old.money = 'disputed' and new.money in ('released', 'refund_due'))
    or (old.money = 'refund_due' and new.money = 'refunded')
  ) then
    raise exception 'invalid money change from % to %', old.money, new.money;
  end if;
  return new;
end;
$$;
drop trigger if exists bookings_money_guard on public.bookings;
create trigger bookings_money_guard before update of money on public.bookings
  for each row execute function public.bookings_money_guard();

create or replace function public.payments_status_guard()
returns trigger language plpgsql as $$
begin
  if new.status = old.status then return new; end if;
  if not (
       (old.status in ('created', 'abandoned') and new.status in ('abandoned', 'failed', 'paid'))
    or (old.status = 'failed' and new.status = 'paid')          -- a late "success" after a "failed"
    or (old.status = 'paid' and new.status in ('released', 'refund_due'))
    or (old.status = 'refund_due' and new.status = 'refunded')
  ) then
    raise exception 'invalid payment change from % to %', old.status, new.status;
  end if;
  return new;
end;
$$;
drop trigger if exists payments_status_guard on public.payments;
create trigger payments_status_guard before update of status on public.payments
  for each row execute function public.payments_status_guard();

-- A held booking keeps its fee (it's taken from the payout even if a late cancel ends it)
create or replace function public.bookings_clear_fee()
returns trigger language plpgsql as $$
begin
  if new.status::text in ('cancelled', 'declined', 'expired') and new.pay_mode = 'direct' then new.fee_egp := 0; end if;
  if new.status::text in ('declined', 'expired') then new.fee_egp := 0; end if;
  return new;
end;
$$;

-- Changing where payouts go: recorded, and the host is told
create or replace function public.profiles_instapay_changed()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.instapay is distinct from old.instapay then
    new.instapay_changed_at := now();
  end if;
  if new.instapay is distinct from old.instapay and old.instapay is not null then
    insert into public.notifications (user_id, type) values (new.id, 'payout_details_changed');
  end if;
  return new;
end;
$$;
drop trigger if exists profiles_instapay_changed on public.profiles;
create trigger profiles_instapay_changed before update of instapay on public.profiles
  for each row execute function public.profiles_instapay_changed();

-- ---------------------------------------------------------------------------
-- 3. Internal steps (not callable by members)
-- ---------------------------------------------------------------------------
create or replace function public.notify_admins(p_type text, p_slot uuid, p_booking uuid)
returns void language sql security definer set search_path = public as $$
  insert into public.notifications (user_id, type, slot_id, booking_id)
  select p.id, p_type, p_slot, p_booking from public.profiles p where p.is_admin;
$$;

-- Owed back to the guest
create or replace function public.money_refund(p_booking uuid)
returns void language plpgsql security definer set search_path = public as $$
declare
  b public.bookings;
begin
  select * into b from public.bookings where id = p_booking;
  if b.money = 'awaiting' then
    update public.bookings set money = 'none', pay_due_at = null where id = b.id;
    return;
  end if;
  if b.money not in ('held', 'disputed') then return; end if;
  update public.bookings set money = 'refund_due', updated_at = now() where id = b.id;
  update public.payments set status = 'refund_due' where booking_id = b.id and status = 'paid';
  perform public.notify(b.user_id, 'refund_coming', b.slot_id, b.id);
  perform public.notify_admins('refund_to_send', b.slot_id, b.id);
end;
$$;

-- Goes to the host (less the DentPass fee agreed when they accepted)
create or replace function public.money_release(p_booking uuid)
returns void language plpgsql security definer set search_path = public as $$
declare
  b public.bookings;
  pay public.payments;
  fee int;
begin
  select * into b from public.bookings where id = p_booking;
  if b.money not in ('held', 'disputed') then return; end if;
  select * into pay from public.payments where booking_id = b.id and status = 'paid' order by paid_at limit 1;
  update public.bookings set money = 'released', released_at = now(), updated_at = now() where id = b.id;
  if pay.id is null then return; end if;
  update public.payments set status = 'released' where id = pay.id;
  fee := least(greatest(coalesce(b.fee_egp, 0), 0), pay.amount_egp);
  insert into public.payouts (payment_id, booking_id, slot_id, host_id, gross_egp, fee_egp, net_egp)
  values (pay.id, b.id, b.slot_id, pay.host_id, pay.amount_egp, fee, pay.amount_egp - fee)
  on conflict (payment_id) do nothing;
  perform public.notify(pay.host_id, 'payment_released', b.slot_id, b.id);
  perform public.notify_admins('payout_to_send', b.slot_id, b.id);
end;
$$;

-- A random 4-digit code (gen_random_uuid is cryptographically random)
create or replace function public.new_code()
returns text language sql volatile as $$
  select lpad(((('x' || substr(replace(gen_random_uuid()::text, '-', ''), 1, 8))::bit(32)::bigint) % 10000)::text, 4, '0');
$$;

-- ---------------------------------------------------------------------------
-- 4. Accepting: in held mode the guest now has a window to pay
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
    held := st.payments_mode = 'held' and s.kind <> 'cover' and b.price_egp > 0;
    update public.bookings
       set status = 'accepted', updated_at = now(),
           fee_egp = case when s.kind = 'cover' then 0 else round(b.price_egp * coalesce(st.fee_percent, 0) / 100) end,
           pay_mode = case when held then 'held' else 'direct' end,
           money = case when held then 'awaiting' else 'none' end,
           -- 24 hours to pay, but done an hour before the start (at least 15 minutes, never after the start)
           pay_due_at = case when held then
             greatest(least(now() + interval '24 hours', s.starts_at - interval '1 hour'),
                      least(now() + interval '15 minutes', s.starts_at)) end
     where id = b.id returning * into b;
    perform public.notify(b.user_id, case when held then 'booking_accepted_pay' else 'booking_accepted' end, s.id, b.id);
  else
    update public.bookings set status = 'declined', fee_egp = 0, updated_at = now() where id = b.id returning * into b;
    perform public.notify(b.user_id, 'booking_declined', s.id, b.id);
  end if;
  return b;
end;
$$;

-- ---------------------------------------------------------------------------
-- 5. Paying (the gateway step runs in the "payments" edge function)
-- ---------------------------------------------------------------------------
-- The guest starts a payment; the edge function then opens the gateway's checkout for it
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
  select value into v_provider from private.config where key = 'payments_provider';
  if v_provider is null or v_provider = '' then raise exception 'payments not set up'; end if;
  perform public.throttle('pay', 20, interval '1 hour');
  -- Earlier unfinished attempts are left as abandoned (if one still goes through, it's refunded)
  update public.payments set status = 'abandoned' where booking_id = b.id and status = 'created';
  insert into public.payments (booking_id, slot_id, guest_id, host_id, amount_egp, provider)
  values (b.id, s.id, b.user_id, s.host_id, b.price_egp, v_provider)
  returning * into pay;
  return query select pay.id, pay.amount_egp, pay.provider;
end;
$$;

create or replace function public.payment_attach_ref(p_payment uuid, p_ref text)
returns void language sql security definer set search_path = public as $$
  update public.payments set provider_ref = left(p_ref, 200) where id = p_payment and provider_ref is null;
$$;

-- The gateway confirmed money arrived (called only by the edge function after checking the gateway's signature)
create or replace function public.payment_succeeded(p_payment uuid, p_ref text, p_amount_egp int)
returns text language plpgsql security definer set search_path = public as $$
declare
  pay public.payments;
  b public.bookings;
  s public.slots;
begin
  select * into pay from public.payments where id = p_payment;
  if pay.id is null then raise exception 'payment not found'; end if;
  -- Same lock order as everything else: slot, booking, payment
  if pay.slot_id is not null then select * into s from public.slots where id = pay.slot_id for update; end if;
  if pay.booking_id is not null then select * into b from public.bookings where id = pay.booking_id for update; end if;
  select * into pay from public.payments where id = p_payment for update;

  if pay.status in ('paid', 'released', 'refund_due', 'refunded') then return 'already'; end if;
  if p_amount_egp is distinct from pay.amount_egp then
    update public.payments set status = 'failed', note = 'amount mismatch: ' || coalesce(p_amount_egp::text, 'null') where id = pay.id;
    perform public.notify_admins('payment_problem', pay.slot_id, pay.booking_id);
    return 'amount mismatch';
  end if;

  update public.payments set status = 'paid', paid_at = now(), provider_ref = coalesce(provider_ref, left(p_ref, 200))
   where id = pay.id;

  if b.id is not null and b.status = 'accepted' and b.money = 'awaiting' then
    update public.bookings set money = 'held', pay_due_at = null, updated_at = now() where id = b.id;
    insert into public.checkins (booking_id, code) values (b.id, public.new_code())
    on conflict (booking_id) do update set code = excluded.code, attempts = 0, checked_in_at = null;
    perform public.notify(b.user_id, 'payment_received', b.slot_id, b.id);
    perform public.notify(s.host_id, 'booking_paid', b.slot_id, b.id);
    return 'held';
  end if;

  -- Paid too late (cancelled or expired meanwhile) or twice: it goes back
  update public.payments set status = 'refund_due', note = 'not needed when it arrived' where id = pay.id;
  if pay.guest_id is not null then perform public.notify(pay.guest_id, 'refund_coming', pay.slot_id, pay.booking_id); end if;
  perform public.notify_admins('refund_to_send', pay.slot_id, pay.booking_id);
  return 'refund';
end;
$$;

create or replace function public.payment_failed(p_payment uuid)
returns void language sql security definer set search_path = public as $$
  update public.payments set status = 'failed' where id = p_payment and status in ('created', 'abandoned');
$$;

-- ---------------------------------------------------------------------------
-- 6. On the day: check-in code, "all good", or a problem
-- ---------------------------------------------------------------------------
create or replace function public.my_checkin_code(p_booking uuid)
returns text language plpgsql stable security definer set search_path = public as $$
declare
  c text;
begin
  select k.code into c from public.checkins k join public.bookings b on b.id = k.booking_id
   where k.booking_id = p_booking and b.user_id = auth.uid() and b.money = 'held' and k.checked_in_at is null;
  return c;
end;
$$;

-- The host types the guest's code. Returns 'ok', 'wrong' or 'locked' (a raise would undo the counted try)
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
  if b.status <> 'accepted' or b.money not in ('held', 'disputed', 'released') then raise exception 'nothing to check in'; end if;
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

-- The guest is happy: the money can go to the host now (only once it has started)
create or replace function public.release_payment(p_booking uuid)
returns public.bookings
language plpgsql security definer set search_path = public as $$
declare
  b public.bookings;
  s public.slots;
begin
  select x.slot_id into s.id from public.bookings x where x.id = p_booking and x.user_id = auth.uid();
  if s.id is null then raise exception 'booking not found'; end if;
  select * into s from public.slots where id = s.id for update;
  select * into b from public.bookings where id = p_booking for update;
  if b.money <> 'held' then raise exception 'nothing to release'; end if;
  if now() < s.starts_at then raise exception 'not started'; end if;
  perform public.money_release(b.id);
  select * into b from public.bookings where id = p_booking;
  return b;
end;
$$;

-- The guest reports a problem: the money stays with DentPass until an admin decides
create or replace function public.report_problem(p_booking uuid, p_reason text, p_note text default '')
returns public.bookings
language plpgsql security definer set search_path = public as $$
declare
  b public.bookings;
  s public.slots;
  hrs int;
begin
  select x.slot_id into s.id from public.bookings x where x.id = p_booking and x.user_id = auth.uid();
  if s.id is null then raise exception 'booking not found'; end if;
  select * into s from public.slots where id = s.id for update;
  select * into b from public.bookings where id = p_booking for update;
  if b.money <> 'held' then raise exception 'nothing to report'; end if;
  select release_hours into hrs from public.app_settings;
  if now() < s.starts_at then raise exception 'not started'; end if;
  if now() > s.ends_at + make_interval(hours => hrs) then raise exception 'too late to report'; end if;
  if p_reason is null or p_reason not in ('host_no_show', 'not_as_described', 'other') then raise exception 'reason needed'; end if;
  if p_reason <> 'host_no_show' and char_length(trim(coalesce(p_note, ''))) < 3 then raise exception 'reason needed'; end if;
  insert into public.disputes (booking_id, payment_id, guest_id, host_id, reason, note)
  values (b.id, (select id from public.payments where booking_id = b.id and status = 'paid' order by paid_at limit 1),
          b.user_id, s.host_id, p_reason, left(trim(coalesce(p_note, '')), 500));
  update public.bookings set money = 'disputed', updated_at = now() where id = b.id returning * into b;
  perform public.notify(s.host_id, 'payment_disputed', s.id, b.id);
  perform public.notify_admins('dispute_opened', s.id, b.id);
  return b;
end;
$$;

-- The host gives their side (once)
create or replace function public.dispute_reply(p_booking uuid, p_note text)
returns void language plpgsql security definer set search_path = public as $$
declare
  d public.disputes;
begin
  select * into d from public.disputes where booking_id = p_booking and resolved_at is null and host_id = auth.uid()
   order by created_at desc limit 1 for update;
  if d.id is null then raise exception 'nothing to reply to'; end if;
  if d.host_note is not null then raise exception 'already replied'; end if;
  if char_length(trim(coalesce(p_note, ''))) < 3 then raise exception 'reason needed'; end if;
  update public.disputes set host_note = left(trim(p_note), 500) where id = d.id;
  perform public.notify_admins('dispute_reply', (select slot_id from public.bookings where id = p_booking), p_booking);
end;
$$;

-- ---------------------------------------------------------------------------
-- 7. Cancelling and changing, with money held
-- ---------------------------------------------------------------------------
create or replace function public.cancel_slot(p_slot uuid, p_reason text, p_note text default '')
returns void language plpgsql security definer set search_path = public as $$
declare
  s public.slots;
  had_accepted boolean;
  r record;
begin
  select * into s from public.slots where id = p_slot for update;
  if s.id is null or s.host_id <> auth.uid() then raise exception 'not your slot'; end if;
  if s.cancelled_at is not null then raise exception 'slot cancelled'; end if;
  if s.starts_at <= now() then raise exception 'already started'; end if;
  if p_reason is null or p_reason not in ('patient', 'emergency', 'other') then raise exception 'reason needed'; end if;
  if p_reason = 'other' and char_length(trim(coalesce(p_note, ''))) < 3 then raise exception 'reason needed'; end if;

  select exists (select 1 from public.bookings where slot_id = s.id and status = 'accepted') into had_accepted;

  perform set_config('dentpass.cancelling', 'on', true);
  update public.slots
     set cancelled_at = now(), cancel_reason = p_reason, cancel_note = left(trim(coalesce(p_note, '')), 300), is_open = false
   where id = s.id;

  for r in select id, user_id, status, pay_mode, paid_at from public.bookings
            where slot_id = s.id and status in ('pending', 'accepted') for update
  loop
    update public.bookings
       set status = 'cancelled', cancelled_by = 'host', confirm_needed = false,
           refund_due = (r.pay_mode = 'direct' and r.status = 'accepted' and r.paid_at is not null), updated_at = now()
     where id = r.id;
    perform public.money_refund(r.id);
    perform public.notify(r.user_id, 'slot_cancelled_by_host', s.id, r.id);
  end loop;

  if had_accepted and s.starts_at - now() < interval '24 hours' then
    perform public.add_strike(s.host_id, 'host_late_cancel', s.id);
  end if;
end;
$$;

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
  late := b.status = 'accepted' and not b.confirm_needed and s.starts_at - now() < interval '24 hours';
  update public.bookings set status = 'cancelled', cancelled_by = 'guest', confirm_needed = false, updated_at = now()
   where id = b.id returning * into b;
  -- Money held: a late cancel goes to the host, otherwise it comes back
  if b.money = 'held' and late then
    perform public.money_release(b.id);
  else
    perform public.money_refund(b.id);
  end if;
  perform public.notify(s.host_id, 'booking_cancelled', s.id, b.id);
  if late then perform public.add_strike(b.user_id, 'guest_late_cancel', s.id); end if;
  select * into b from public.bookings where id = p_booking;
  return b;
end;
$$;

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
        confirm_needed = false, refund_due = false, refunded_at = null,
        pay_mode = 'direct', money = 'none', pay_due_at = null, released_at = null, updated_at = now()
    where public.bookings.status::text in ('cancelled', 'declined', 'expired')
  returning * into result;

  if result.id is null then raise exception 'already booked'; end if;
  delete from public.checkins where booking_id = result.id;

  perform public.notify(s.host_id, 'booking_requested', s.id, result.id);
  return result;
end;
$$;

-- Direct mode only: "I paid the host"
create or replace function public.mark_paid(p_booking uuid)
returns public.bookings
language plpgsql security definer set search_path = public as $$
declare
  b public.bookings;
  s public.slots;
begin
  select * into b from public.bookings where id = p_booking for update;
  if b.id is null or b.user_id <> auth.uid() then raise exception 'booking not found'; end if;
  if b.status <> 'accepted' then raise exception 'not accepted'; end if;
  if b.pay_mode = 'held' then raise exception 'pay in the app'; end if;
  if b.paid_at is not null then return b; end if;
  update public.bookings set paid_at = now(), updated_at = now() where id = b.id returning * into b;
  select * into s from public.slots where id = b.slot_id;
  perform public.notify(s.host_id, 'booking_paid', s.id, b.id);
  return b;
end;
$$;

-- Nothing with money in flight disappears
create or replace function public.slots_before_delete()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  deleting_account boolean := coalesce(current_setting('dentpass.deleting_account', true), '') = 'on';
begin
  if exists (select 1 from public.bookings b where b.slot_id = old.id and b.money in ('held', 'disputed', 'refund_due')) then
    raise exception 'money pending';
  end if;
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

create or replace function public.money_in_flight(p_user uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.bookings b where b.user_id = p_user and b.money in ('held', 'disputed', 'refund_due'))
      or exists (select 1 from public.bookings b join public.slots s on s.id = b.slot_id
                  where s.host_id = p_user and b.money in ('held', 'disputed', 'refund_due'))
      or exists (select 1 from public.payments p where p.guest_id = p_user and p.status = 'refund_due')
      or exists (select 1 from public.payouts o where o.host_id = p_user and o.status = 'due');
$$;

create or replace function public.delete_my_account()
returns void language plpgsql security definer set search_path = public, auth as $$
declare
  me uuid := auth.uid();
  b record;
begin
  if me is null then raise exception 'not signed in'; end if;
  if public.money_in_flight(me) then raise exception 'money pending'; end if;
  for b in
    select x.id, s.host_id, s.id as slot_id from public.bookings x join public.slots s on s.id = x.slot_id
    where x.user_id = me and x.status in ('pending', 'accepted') and s.starts_at > now()
  loop
    update public.bookings set status = 'cancelled', cancelled_by = 'guest', updated_at = now() where id = b.id;
    perform public.notify(b.host_id, 'booking_cancelled', b.slot_id, b.id);
  end loop;
  perform set_config('dentpass.deleting_account', 'on', true);
  delete from auth.users where id = me;
end;
$$;

-- ---------------------------------------------------------------------------
-- 8. Scheduled (every 10 minutes): unpaid seats go back, held money is released
-- ---------------------------------------------------------------------------
create or replace function public.expire_requests()
returns int language plpgsql security definer set search_path = public as $$
declare
  n int;
  m int := 0;
  r record;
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

  -- Not confirmed after a change of time or place: released, money back
  for r in
    select b.id, b.user_id, b.slot_id, s.host_id, b.pay_mode, b.paid_at
      from public.bookings b join public.slots s on s.id = b.slot_id
     where b.status = 'accepted' and b.confirm_needed and s.starts_at - now() < interval '12 hours'
     for update of b
  loop
    update public.bookings
       set status = 'cancelled', cancelled_by = 'system', confirm_needed = false,
           refund_due = (r.pay_mode = 'direct' and r.paid_at is not null), updated_at = now()
     where id = r.id;
    perform public.money_refund(r.id);
    perform public.notify(r.user_id, 'booking_released', r.slot_id, r.id);
    perform public.notify(r.host_id, 'booking_cancelled', r.slot_id, r.id);
    m := m + 1;
  end loop;
  return n + m;
end;
$$;

create or replace function public.money_jobs()
returns int language plpgsql security definer set search_path = public as $$
declare
  n int := 0;
  r record;
  hrs int;
begin
  select release_hours into hrs from public.app_settings;
  -- Not paid in time: the seat goes back
  for r in
    select b.id, b.user_id, b.slot_id, s.host_id
      from public.bookings b join public.slots s on s.id = b.slot_id
     where b.status = 'accepted' and b.money = 'awaiting' and b.pay_due_at <= now()
     for update of b
  loop
    update public.bookings set status = 'cancelled', cancelled_by = 'system', money = 'none', pay_due_at = null, updated_at = now()
     where id = r.id;
    perform public.notify(r.user_id, 'payment_missed', r.slot_id, r.id);
    perform public.notify(r.host_id, 'booking_cancelled', r.slot_id, r.id);
    n := n + 1;
  end loop;

  -- Held and nobody reported a problem: released to the host
  for r in
    select b.id from public.bookings b join public.slots s on s.id = b.slot_id
     where b.money = 'held' and s.ends_at + make_interval(hours => hrs) <= now()
     for update of b
  loop
    perform public.money_release(r.id);
    n := n + 1;
  end loop;

  -- Checkouts left open for two days
  update public.payments set status = 'abandoned' where status = 'created' and created_at < now() - interval '2 days';
  return n;
end;
$$;

do $$
begin
  if exists (select 1 from cron.job where jobname = 'dentpass-money') then perform cron.unschedule('dentpass-money'); end if;
  perform cron.schedule('dentpass-money', '*/10 * * * *', 'select public.money_jobs()');
end;
$$;

-- ---------------------------------------------------------------------------
-- 9. Admin: disputes, payouts, refunds, and switching the mode on
-- ---------------------------------------------------------------------------
create or replace function public.admin_resolve_dispute(p_booking uuid, p_outcome text, p_note text default '')
returns void language plpgsql security definer set search_path = public as $$
declare
  d public.disputes;
  b public.bookings;
begin
  if not public.is_admin() then raise exception 'admins only'; end if;
  if p_outcome not in ('host', 'guest') then raise exception 'pick an outcome'; end if;
  select * into b from public.bookings where id = p_booking for update;
  if b.money <> 'disputed' then raise exception 'nothing to resolve'; end if;
  select * into d from public.disputes where booking_id = p_booking and resolved_at is null
   order by created_at desc limit 1 for update;
  update public.disputes set resolved_at = now(), outcome = p_outcome, admin_note = left(trim(coalesce(p_note, '')), 500)
   where id = d.id;
  if p_outcome = 'host' then
    perform public.money_release(b.id);
  else
    perform public.money_refund(b.id);
    if d.reason = 'host_no_show' then perform public.add_strike(d.host_id, 'host_late_cancel', b.slot_id); end if;
  end if;
  perform public.notify(b.user_id, 'dispute_closed', b.slot_id, b.id);
  if d.host_id is not null then perform public.notify(d.host_id, 'dispute_closed', b.slot_id, b.id); end if;
end;
$$;

create or replace function public.admin_money()
returns json language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'admins only'; end if;
  return json_build_object(
    'mode', (select payments_mode from public.app_settings),
    'held_egp', (select coalesce(sum(p.amount_egp), 0) from public.payments p where p.status = 'paid'),
    'disputes', coalesce((
      select json_agg(row_to_json(x) order by x.created_at) from (
        select d.booking_id, d.reason, d.note, d.host_note, d.created_at, s.title, s.starts_at,
               g.full_name as guest_name, h.full_name as host_name, p.amount_egp,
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
               h.instapay, h.status = 'approved' as verified,
               greatest(o.created_at, coalesce(h.instapay_changed_at + interval '48 hours', o.created_at)) as send_after
          from public.payouts o
          left join public.slots s on s.id = o.slot_id
          left join public.profiles h on h.id = o.host_id
         where o.status = 'due'
         limit 300) x), '[]'::json),
    'refunds', coalesce((
      select json_agg(row_to_json(x) order by x.created_at) from (
        select p.id, p.amount_egp, p.created_at, p.paid_at, p.provider, p.provider_ref, p.note, s.title,
               g.full_name as guest_name, g.phone as guest_phone, g.instapay as guest_instapay
          from public.payments p
          left join public.slots s on s.id = p.slot_id
          left join public.profiles g on g.id = p.guest_id
         where p.status = 'refund_due'
         limit 300) x), '[]'::json)
  );
end;
$$;

create or replace function public.admin_mark_payout_sent(p_payout uuid, p_ref text)
returns void language plpgsql security definer set search_path = public as $$
declare
  o public.payouts;
  h public.profiles;
begin
  if not public.is_admin() then raise exception 'admins only'; end if;
  if char_length(trim(coalesce(p_ref, ''))) < 4 then raise exception 'reference needed'; end if;
  select * into o from public.payouts where id = p_payout for update;
  if o.id is null or o.status <> 'due' then raise exception 'not due'; end if;
  select * into h from public.profiles where id = o.host_id;
  if h.id is null or h.instapay is null then raise exception 'no payout details'; end if;
  if h.instapay_changed_at is not null and h.instapay_changed_at > now() - interval '48 hours' then
    raise exception 'payout details just changed';
  end if;
  update public.payouts set status = 'sent', sent_at = now(), sent_ref = left(trim(p_ref), 100), sent_to = h.instapay,
         sent_by = auth.uid()
   where id = o.id;
  perform public.notify(o.host_id, 'payout_sent', o.slot_id, o.booking_id);
end;
$$;

create or replace function public.admin_mark_refund_sent(p_payment uuid, p_ref text)
returns void language plpgsql security definer set search_path = public as $$
declare
  p public.payments;
begin
  if not public.is_admin() then raise exception 'admins only'; end if;
  if char_length(trim(coalesce(p_ref, ''))) < 4 then raise exception 'reference needed'; end if;
  select * into p from public.payments where id = p_payment for update;
  if p.id is null or p.status <> 'refund_due' then raise exception 'not due'; end if;
  update public.payments set status = 'refunded', refund_ref = left(trim(p_ref), 100), refunded_at = now() where id = p.id;
  -- The booking shows "refunded" once nothing more is owed on it
  if p.booking_id is not null and not exists (
       select 1 from public.payments x where x.booking_id = p.booking_id and x.status = 'refund_due') then
    update public.bookings set money = 'refunded', updated_at = now() where id = p.booking_id and money = 'refund_due';
  end if;
  if p.guest_id is not null then perform public.notify(p.guest_id, 'refund_sent', p.slot_id, p.booking_id); end if;
end;
$$;

-- Held mode can only be switched on once the gateway is set up (private.config payments_ready = 'yes')
create or replace function public.admin_set_payments_mode(p_mode text)
returns void language plpgsql security definer set search_path = public, private as $$
begin
  if not public.is_admin() then raise exception 'admins only'; end if;
  if p_mode not in ('direct', 'held') then raise exception 'pick a mode'; end if;
  if p_mode = 'held' and coalesce((select value from private.config where key = 'payments_ready'), '') <> 'yes' then
    raise exception 'payments not set up';
  end if;
  update public.app_settings set payments_mode = p_mode where id;
end;
$$;

-- Settings: the mode is changed only through the function above
create or replace function public.app_settings_guard()
returns trigger language plpgsql as $$
begin
  -- Members' own requests run as "authenticated"; the switch function runs as its owner
  if new.payments_mode is distinct from old.payments_mode and current_user = 'authenticated' then
    raise exception 'use the payments switch';
  end if;
  return new;
end;
$$;
drop trigger if exists app_settings_guard on public.app_settings;
create trigger app_settings_guard before update on public.app_settings
  for each row execute function public.app_settings_guard();

-- Host: payouts
create or replace function public.host_payouts()
returns table (id uuid, title text, starts_at timestamptz, gross_egp int, fee_egp int, net_egp int, status text,
               created_at timestamptz, sent_at timestamptz, sent_ref text)
language sql stable security definer set search_path = public as $$
  select o.id, s.title, s.starts_at, o.gross_egp, o.fee_egp, o.net_egp, o.status, o.created_at, o.sent_at, o.sent_ref
  from public.payouts o left join public.slots s on s.id = o.slot_id
  where o.host_id = auth.uid()
  order by o.created_at desc
  limit 100;
$$;

-- ---------------------------------------------------------------------------
-- 10. Monthly fees are for direct bookings only (held ones are taken from the payout)
-- ---------------------------------------------------------------------------
create or replace function public.host_statement()
returns table (month date, bookings int, earned_egp int, fee_egp int, host_paid_at timestamptz, confirmed_at timestamptz)
language sql stable security definer set search_path = public as $$
  with m as (
    select date_trunc('month', s.starts_at at time zone 'Africa/Cairo')::date as month,
           count(*)::int as bookings, sum(b.price_egp)::int as earned, sum(b.fee_egp)::int as fee
    from public.bookings b
    join public.slots s on s.id = b.slot_id
    where s.host_id = auth.uid() and b.status = 'accepted' and b.pay_mode = 'direct'
    group by 1
  )
  select m.month, m.bookings, m.earned, m.fee, f.host_paid_at, f.confirmed_at
  from m left join public.fee_settlements f on f.host_id = auth.uid() and f.month = m.month
  order by m.month desc
  limit 24;
$$;

create or replace function public.mark_fees_paid(p_month date)
returns void language plpgsql security definer set search_path = public as $$
declare
  owed int;
begin
  if p_month >= date_trunc('month', now() at time zone 'Africa/Cairo')::date then raise exception 'month not over'; end if;
  select coalesce(sum(b.fee_egp), 0) into owed
  from public.bookings b join public.slots s on s.id = b.slot_id
  where s.host_id = auth.uid() and b.status = 'accepted' and b.pay_mode = 'direct'
    and date_trunc('month', s.starts_at at time zone 'Africa/Cairo')::date = p_month;
  if owed <= 0 then raise exception 'nothing owed'; end if;
  insert into public.fee_settlements (host_id, month, amount_egp, host_paid_at)
  values (auth.uid(), p_month, owed, now())
  on conflict (host_id, month) do update set amount_egp = excluded.amount_egp, host_paid_at = now()
    where public.fee_settlements.confirmed_at is null;
end;
$$;

create or replace function public.admin_fees()
returns table (host_id uuid, full_name text, phone text, month date, bookings int, fee_egp int,
               host_paid_at timestamptz, confirmed_at timestamptz)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'admins only'; end if;
  return query
    with m as (
      select s.host_id, date_trunc('month', s.starts_at at time zone 'Africa/Cairo')::date as month,
             count(*)::int as bookings, sum(b.fee_egp)::int as fee
      from public.bookings b join public.slots s on s.id = b.slot_id
      where b.status = 'accepted' and b.pay_mode = 'direct'
      group by 1, 2
    )
    select m.host_id, p.full_name, p.phone, m.month, m.bookings, m.fee, f.host_paid_at, f.confirmed_at
    from m
    join public.profiles p on p.id = m.host_id
    left join public.fee_settlements f on f.host_id = m.host_id and f.month = m.month
    where m.fee > 0
    order by (f.confirmed_at is not null), m.month desc, p.full_name
    limit 300;
end;
$$;

create or replace function public.confirm_fees(p_host uuid, p_month date)
returns void language plpgsql security definer set search_path = public as $$
declare
  owed int;
begin
  if not public.is_admin() then raise exception 'admins only'; end if;
  select coalesce(sum(b.fee_egp), 0) into owed
  from public.bookings b join public.slots s on s.id = b.slot_id
  where s.host_id = p_host and b.status = 'accepted' and b.pay_mode = 'direct'
    and date_trunc('month', s.starts_at at time zone 'Africa/Cairo')::date = p_month;
  insert into public.fee_settlements (host_id, month, amount_egp, confirmed_at)
  values (p_host, p_month, owed, now())
  on conflict (host_id, month) do update set amount_egp = excluded.amount_egp, confirmed_at = now();
end;
$$;

-- ---------------------------------------------------------------------------
-- 11. What the app reads. A held booking counts as "in" (address, phone) once it is paid.
-- ---------------------------------------------------------------------------
create or replace function public.booking_in(p_status public.booking_status, p_mode text, p_money text)
returns boolean language sql immutable as $$
  select p_status = 'accepted' and (p_mode = 'direct' or p_money <> 'awaiting');
$$;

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
  is_host boolean;
  mine public.bookings;
  insider boolean;
begin
  if not (public.is_approved() or public.is_admin()
          or exists (select 1 from public.slots where slots.id = p_slot and slots.host_id = auth.uid())) then
    raise exception 'not approved';
  end if;
  select exists (select 1 from public.slots x where x.id = p_slot and x.host_id = auth.uid()) into is_host;
  select * into mine from public.bookings b where b.slot_id = p_slot and b.user_id = auth.uid();
  insider := is_host or (mine.id is not null and public.booking_in(mine.status, mine.pay_mode, mine.money));
  return query
    select s.id, s.host_id, p.full_name, s.kind, s.title, s.description, s.area,
           case when insider then s.address else '' end,
           s.starts_at, s.ends_at, s.capacity, public.slot_taken(s.id), s.price_egp, s.need_role,
           s.photo_path, s.is_open,
           case when insider and not is_host then p.phone else null end,
           s.photo_paths,
           case when insider then s.lat else round(s.lat::numeric, 2)::double precision end,
           case when insider then s.lng else round(s.lng::numeric, 2)::double precision end,
           r.rating, r.reviews, insider, s.negotiable,
           -- The host's InstaPay is only for paying them directly
           case when insider and not is_host and mine.pay_mode = 'direct' then p.instapay else null end,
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
             b.pay_mode, b.money, b.pay_due_at, b.released_at,
             (select k.checked_in_at from public.checkins k where k.booking_id = b.id) as checked_in_at,
             (select d.reason from public.disputes d where d.booking_id = b.id order by d.created_at desc limit 1) as dispute_reason,
             json_build_object(
               'id', s.id, 'host_id', s.host_id, 'host_name', p.full_name, 'kind', s.kind, 'title', s.title,
               'description', s.description, 'area', s.area,
               'address', case when public.booking_in(b.status, b.pay_mode, b.money) then s.address else '' end,
               'starts_at', s.starts_at, 'ends_at', s.ends_at, 'capacity', s.capacity, 'taken', public.slot_taken(s.id),
               'price_egp', s.price_egp, 'need_role', s.need_role, 'photo_path', s.photo_path, 'is_open', s.is_open,
               'photo_paths', s.photo_paths, 'negotiable', s.negotiable, 'open_to', s.open_to,
               'cancelled_at', s.cancelled_at, 'cancel_reason', s.cancel_reason, 'cancel_note', s.cancel_note,
               'lat', case when public.booking_in(b.status, b.pay_mode, b.money) then s.lat else round(s.lat::numeric, 2)::double precision end,
               'lng', case when public.booking_in(b.status, b.pay_mode, b.money) then s.lng else round(s.lng::numeric, 2)::double precision end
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
  cancelled_by text, confirm_needed boolean, refund_due boolean, refunded_at timestamptz, late_cancels int,
  pay_mode text, money text, pay_due_at timestamptz, checked_in_at timestamptz,
  dispute_reason text, dispute_note text, dispute_host_note text
)
language plpgsql stable security definer set search_path = public as $$
begin
  if not exists (select 1 from public.slots s where s.id = p_slot and s.host_id = auth.uid()) then
    raise exception 'not your slot';
  end if;
  return query
    select b.id, b.user_id, b.status, b.message, b.created_at, p.full_name, p.role,
           case when public.booking_in(b.status, b.pay_mode, b.money) then p.phone else null end, b.price_egp, b.fee_egp,
           r.rating, r.reviews,
           exists (select 1 from public.reviews v where v.booking_id = b.id and v.reviewer_id = auth.uid()),
           p.status = 'approved', b.offer_egp, b.paid_at, b.cancelled_by, b.confirm_needed, b.refund_due, b.refunded_at,
           (select count(*)::int from public.strikes k where k.user_id = b.user_id and k.kind = 'guest_late_cancel'
             and k.created_at > now() - interval '365 days'),
           b.pay_mode, b.money, b.pay_due_at,
           (select k.checked_in_at from public.checkins k where k.booking_id = b.id),
           d.reason, d.note, d.host_note
    from public.bookings b
    join public.profiles p on p.id = b.user_id
    cross join lateral public.member_rating(b.user_id) r
    left join lateral (select x.reason, x.note, x.host_note from public.disputes x where x.booking_id = b.id
                        order by x.created_at desc limit 1) d on true
    where b.slot_id = p_slot
    order by b.created_at;
end;
$$;

-- ---------------------------------------------------------------------------
-- 12. Who may run what
-- ---------------------------------------------------------------------------
revoke execute on function public.bookings_money_guard, public.payments_status_guard, public.profiles_instapay_changed,
  public.notify_admins, public.money_refund, public.money_release, public.new_code, public.payment_attach_ref,
  public.payment_succeeded, public.payment_failed, public.money_jobs, public.money_in_flight, public.app_settings_guard,
  public.expire_requests, public.slots_before_delete, public.bookings_clear_fee
  from public, anon, authenticated;
grant execute on function public.payment_attach_ref, public.payment_succeeded, public.payment_failed, public.money_jobs
  to service_role;
grant execute on function public.booking_in to authenticated, service_role;
grant execute on function public.respond_booking, public.start_payment, public.my_checkin_code, public.check_in,
  public.release_payment, public.report_problem, public.dispute_reply, public.cancel_slot, public.cancel_booking,
  public.book_slot, public.mark_paid, public.delete_my_account, public.admin_resolve_dispute, public.admin_money,
  public.admin_mark_payout_sent, public.admin_mark_refund_sent, public.admin_set_payments_mode, public.host_payouts,
  public.host_statement, public.mark_fees_paid, public.admin_fees, public.confirm_fees,
  public.get_slot, public.my_bookings, public.get_slot_requests
  to authenticated;
revoke execute on function public.start_payment, public.my_checkin_code, public.check_in, public.release_payment,
  public.report_problem, public.dispute_reply, public.admin_resolve_dispute, public.admin_money,
  public.admin_mark_payout_sent, public.admin_mark_refund_sent, public.admin_set_payments_mode, public.host_payouts,
  public.get_slot, public.my_bookings, public.get_slot_requests
  from anon;
