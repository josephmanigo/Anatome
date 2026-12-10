alter table public.thorax_log_accounts
  add column if not exists date_played date,
  add column if not exists score_percent smallint check (score_percent between 0 and 100);

update public.thorax_log_accounts as logs
set date_played = entries.played, score_percent = entries.score
from (values
  (1, date '2026-11-23', 42),
  (2, date '2026-11-23', 57),
  (3, date '2026-11-23', 38),
  (4, date '2026-11-23', 60),
  (5, date '2026-11-23', 45),
  (6, date '2026-11-24', 52),
  (7, date '2026-11-24', 47),
  (8, date '2026-11-24', 59),
  (9, date '2026-11-25', 33),
  (10, date '2026-11-25', 49),
  (11, date '2026-11-25', 61),
  (12, date '2026-11-26', 40),
  (13, date '2026-11-26', 55),
  (14, date '2026-11-26', 48),
  (15, date '2026-11-27', 36),
  (16, date '2026-11-30', 63),
  (17, date '2026-11-30', 50),
  (18, date '2026-11-30', 46),
  (19, date '2026-12-01', 58),
  (20, date '2026-12-01', 41),
  (21, date '2026-12-01', 54),
  (22, date '2026-12-01', 62),
  (23, date '2026-12-01', 39),
  (24, date '2026-12-02', 51),
  (25, date '2026-12-02', 47),
  (26, date '2026-12-02', 60),
  (27, date '2026-12-02', 43),
  (28, date '2026-12-02', 56),
  (29, date '2026-12-02', 32),
  (30, date '2026-12-02', 49)
) as entries(position, played, score)
where logs.position = entries.position;

alter table public.thorax_log_accounts
  alter column date_played set not null,
  alter column score_percent set not null;

create or replace function public.thorax_demo_logs()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not exists (
    select 1 from auth.users
    where id = auth.uid()
      and lower(email) = 'joseph.manigo@hcdc.edu.ph'
      and email_confirmed_at is not null
      and deleted_at is null
      and not coalesce(is_anonymous, false)
  ) then
    raise insufficient_privilege using message = 'Admin access required.';
  end if;

  return (
    select jsonb_build_object('accounts', jsonb_agg(jsonb_build_object(
      'accountId', account_id, 'assessmentRetries', assessment_retries,
      'datePlayed', date_played, 'scorePercent', score_percent) order by position))
    from public.thorax_log_accounts
  );
end;
$$;
