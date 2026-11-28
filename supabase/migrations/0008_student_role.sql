-- Dental students (and interns) join as their own group. Kept alone: a new enum value
-- can't be used in the same transaction that adds it.
alter type public.member_role add value if not exists 'student';
