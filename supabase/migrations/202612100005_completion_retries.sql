-- Additional sample results belong only to the original 30 log accounts.
create table public.thorax_log_account_history (
  account_id uuid not null references public.thorax_log_accounts(account_id),
  scenario_id text not null,
  date_played date not null,
  score_percent smallint not null check (score_percent between 0 and 100),
  assessment_retries smallint not null check (assessment_retries >= 0),
  primary key (account_id, scenario_id)
);
alter table public.thorax_log_account_history enable row level security;
revoke all on public.thorax_log_account_history from public, anon, authenticated;

insert into public.thorax_log_account_history(account_id, scenario_id, date_played, score_percent, assessment_retries)
select a.account_id, v.scenario_id, a.date_played - v.days_earlier, v.score, v.retries
from (values
  (1, 'airways-3-0', 7, 85, 3),
  (2, 'airways-2-0', 2, 90, 2),
  (3, 'heart-coronaries-3-0', 5, 100, 3),
  (3, 'heart-coronaries-3-1', 3, 80, 3),
  (3, 'mediastinum-1-0', 8, 85, 3),
  (3, 'mediastinum-1-1', 6, 65, 4),
  (4, 'pleura-lungs-1-0', 7, 80, 2),
  (5, 'mediastinum-1-0', 3, 85, 3),
  (6, 'asthma-0-0', 8, 90, 2),
  (6, 'asthma-0-1', 6, 70, 4),
  (7, 'asthma-0-0', 3, 90, 3),
  (8, 'vessels-valves-1-0', 8, 85, 2),
  (9, 'heart-coronaries-2-0', 5, 80, 3),
  (9, 'heart-coronaries-2-1', 3, 85, 3),
  (10, 'airways-1-0', 2, 85, 2),
  (10, 'chest-wall-2-0', 7, 65, 2),
  (11, 'mediastinum-2-0', 10, 90, 3),
  (11, 'mediastinum-2-1', 8, 80, 3),
  (12, 'pneumothorax-0-0', 4, 90, 2),
  (12, 'pneumothorax-0-1', 2, 100, 3),
  (13, 'mediastinum-2-0', 3, 100, 3),
  (14, 'pneumonia-0-0', 8, 75, 2),
  (15, 'vessels-valves-2-0', 5, 85, 3),
  (15, 'vessels-valves-2-1', 3, 95, 3),
  (16, 'heart-coronaries-3-0', 9, 90, 2),
  (16, 'heart-coronaries-3-1', 7, 90, 5),
  (17, 'aortic-stenosis-0-0', 3, 90, 3),
  (17, 'vessels-valves-2-0', 8, 65, 3),
  (18, 'airways-3-0', 2, 100, 2),
  (19, 'chest-wall-1-0', 9, 100, 3),
  (19, 'chest-wall-1-1', 7, 95, 5),
  (20, 'mediastinum-3-0', 4, 85, 2),
  (20, 'mediastinum-3-1', 2, 95, 5),
  (21, 'pleura-lungs-3-0', 3, 95, 3),
  (22, 'heart-coronaries-1-0', 7, 85, 2),
  (23, 'heart-coronaries-1-0', 5, 100, 3),
  (23, 'heart-coronaries-1-1', 3, 80, 5),
  (24, 'vessels-valves-1-0', 2, 80, 2),
  (24, 'vessels-valves-3-0', 10, 100, 2),
  (24, 'vessels-valves-3-1', 8, 80, 4),
  (24, 'vessels-valves-3-2', 6, 65, 6),
  (25, 'airways-3-0', 7, 80, 3),
  (26, 'chest-wall-2-0', 8, 95, 2),
  (27, 'pleural-effusion-0-0', 3, 90, 3),
  (28, 'mediastinum-2-0', 9, 85, 2),
  (28, 'mediastinum-2-1', 7, 75, 5),
  (29, 'pleura-lungs-2-0', 5, 80, 3),
  (29, 'pleura-lungs-2-1', 3, 85, 5),
  (30, 'heart-coronaries-3-0', 2, 85, 2),
  (30, 'coronary-disease-0-0', 6, 90, 2)
) as v(position, scenario_id, days_earlier, score, retries)
join public.thorax_log_accounts a using (position);

create or replace function public.thorax_activity_logs()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare results jsonb;
begin
  -- Reuse the original RPC's confirmed-admin access check.
  perform public.thorax_demo_logs();
  with completions as (
    select a.*, case when a.record->>'completedUtc' ~ '^[0-9]{4}-.+Z$'
      and pg_input_is_valid(a.record->>'completedUtc', 'timestamptz')
      then (a.record->>'completedUtc')::timestamptz else a.created_at end as finished_at
    from public.thorax_attempts a join auth.users u on u.id = a.user_id
    where a.record->>'phase' = '2' and a.record->>'status' = '1'
      and u.deleted_at is null and not coalesce(u.is_anonymous, false)
  ), ranked as (
    select *, row_number() over (partition by user_id, record->>'unitId', record->>'mode', record->>'difficulty'
      order by finished_at desc, created_at desc, id desc) as latest,
      count(*) over (partition by user_id, generation, record->>'scenarioId', record->>'contentVersion') - 1 as retries
    from completions
  ), checkpoints as (
    select c.*, case
      when c.record->'attempt'->>'startedUtc' ~ '^[0-9]{4}-.+Z$'
        and pg_input_is_valid(c.record->'attempt'->>'startedUtc','timestamptz')
        then (c.record->'attempt'->>'startedUtc')::timestamptz
      when c.record->>'savedUtc' ~ '^[0-9]{4}-.+Z$' and pg_input_is_valid(c.record->>'savedUtc','timestamptz')
        then (c.record->>'savedUtc')::timestamptz end as began_at
    from public.thorax_checkpoints c
    where c.record->'attempt'->>'phase' = '2' and not exists
      (select 1 from public.thorax_attempts done where done.user_id = c.user_id and done.id = c.attempt_id)
  ), samples as (
    select account_id, scenario_id, date_played, score_percent, assessment_retries from public.thorax_log_accounts
    union all
    select account_id, scenario_id, date_played, score_percent, assessment_retries from public.thorax_log_account_history
  ), activity_rows as (
    select r.user_id as account_id, null::smallint as position,
      max(finished_at) over (partition by r.user_id) as latest_play,
      r.record->>'unitId' as unit_id, (r.record->>'mode')::int as mode, (r.record->>'difficulty')::int as difficulty,
      (r.finished_at at time zone 'UTC')::date as played, round((r.record->>'score')::numeric)::int as score,
      r.retries + (select count(*) from checkpoints c where c.user_id = r.user_id and c.generation = r.generation
        and c.record->'attempt'->>'scenarioId' = r.record->>'scenarioId'
        and c.record->'attempt'->>'contentVersion' = r.record->>'contentVersion'
        and c.began_at <= r.finished_at) as retries
    from ranked r where latest = 1
    union all
    select s.account_id, a.position, null, d.definition->>'unitId', (d.definition->>'mode')::int,
      (d.definition->>'difficulty')::int, s.date_played, s.score_percent, s.assessment_retries
    from samples s join public.thorax_log_accounts a using (account_id)
    join lateral (select definition from public.thorax_learning_definitions where id = s.scenario_id
      order by version desc limit 1) d on true
  )
  select coalesce(jsonb_agg(jsonb_build_object('accountId',account_id,'unitId',unit_id,'mode',mode,
    'difficulty',difficulty,'datePlayed',played,'scorePercent',score,'assessmentRetries',retries)
    order by latest_play desc nulls last, position, account_id, mode, unit_id, difficulty), '[]'::jsonb)
    into results from activity_rows;
  return jsonb_build_object('accounts',results);
end;
$$;
