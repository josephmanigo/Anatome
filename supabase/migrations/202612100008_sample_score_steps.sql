-- The original score sheet predates assessment scoring. Model these sample results
-- with all objectives completed: each mistake costs five points, capped at fifty.
update public.thorax_log_accounts
set score_percent = greatest(50, 5 * round(score_percent::numeric / 5))
where score_percent < 50 or score_percent % 5 <> 0;
