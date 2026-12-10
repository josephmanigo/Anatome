-- The numbered groups reproduce the Date Played column in the supplied score sheet.
update public.thorax_log_accounts a set date_played = ref.played
from (values
  ( 1,  5, date '2026-11-23'),
  ( 6,  8, date '2026-11-24'),
  ( 9, 11, date '2026-11-25'),
  (12, 14, date '2026-11-26'),
  (15, 15, date '2026-11-27'),
  (16, 18, date '2026-11-30'),
  (19, 23, date '2026-12-01'),
  (24, 30, date '2026-12-02')
) as ref(first_account, last_account, played)
where a.position between ref.first_account and ref.last_account
  and a.date_played is distinct from ref.played;

update public.thorax_log_account_history h set date_played = a.date_played
from public.thorax_log_accounts a
where h.account_id = a.account_id and a.position between 1 and 30
  and h.date_played is distinct from a.date_played;
