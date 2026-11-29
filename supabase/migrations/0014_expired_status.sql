-- Requests nobody answered before the slot began. Kept alone: a new enum value can't be used
-- in the same transaction that adds it.
alter type public.booking_status add value if not exists 'expired';
