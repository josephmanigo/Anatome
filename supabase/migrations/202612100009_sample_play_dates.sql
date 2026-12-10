-- Use one study day per sample account through the last sample session on Dec 7.
-- Nov 27 already has a synced player assessment.
with session_days as (
  select row_number() over (order by offset_days) as position, date '2026-11-07' + offset_days as played
  from generate_series(0, 30) as days(offset_days)
  where date '2026-11-07' + offset_days <> date '2026-11-27'
)
update public.thorax_log_accounts a set date_played = d.played
from session_days d where d.position = a.position and a.date_played <> d.played;

update public.thorax_log_account_history h set date_played = a.date_played
from public.thorax_log_accounts a
where h.account_id = a.account_id and h.date_played <> a.date_played;
