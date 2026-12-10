-- Three sample accounts share each study day. Nov 27 has a synced player result.
with study_days as (
  select row_number() over (order by day_offset) as day_number, date '2026-11-21' + day_offset as played
  from generate_series(0, 10) as d(day_offset)
  where date '2026-11-21' + day_offset <> date '2026-11-27'
)
update public.thorax_log_accounts a set date_played = d.played
from study_days d
where d.day_number = 1 + (a.position - 1) / 3 and a.date_played <> d.played;

update public.thorax_log_account_history h set date_played = a.date_played
from public.thorax_log_accounts a
where h.account_id = a.account_id and h.date_played <> a.date_played;
