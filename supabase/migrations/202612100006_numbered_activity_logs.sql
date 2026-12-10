-- Fill the missing second mode for the original single-mode sample accounts.
insert into public.thorax_log_account_history
  (account_id, scenario_id, date_played, score_percent, assessment_retries)
select a.account_id, v.scenario_id, a.date_played - v.days_earlier, v.score, v.retries
from (values
  (2,  'airways-1-0',           8,  90, 2),
  (2,  'airways-1-1',           5,  75, 4),
  (5,  'mediastinum-3-0',       7,  80, 3),
  (7,  'airways-2-0',           6,  75, 2),
  (9,  'coronary-disease-0-0', 11,  90, 3),
  (9,  'coronary-disease-0-1',  8,  85, 4),
  (9,  'coronary-disease-0-2',  6,  70, 7),
  (12, 'pleura-lungs-3-0',      7,  85, 3),
  (13, 'mediastinum-1-0',       8,  85, 2),
  (13, 'mediastinum-1-1',       5,  70, 4),
  (15, 'aortic-stenosis-0-0',  10,  90, 2),
  (15, 'aortic-stenosis-0-1',   7,  75, 5),
  (18, 'asthma-0-0',            7,  80, 3),
  (20, 'mediastinum-2-0',      11,  95, 2),
  (20, 'mediastinum-2-1',       8,  85, 3),
  (20, 'mediastinum-2-2',       6,  75, 6),
  (21, 'pleura-lungs-1-0',      6,  75, 3),
  (23, 'heart-coronaries-3-0',  9,  85, 3),
  (23, 'heart-coronaries-3-1',  7,  70, 5),
  (27, 'pleura-lungs-2-0',      6,  80, 2),
  (29, 'pneumonia-0-0',         9,  85, 3)
) as v(position, scenario_id, days_earlier, score, retries)
join public.thorax_log_accounts a using (position);

-- Numbers 1–30 use the permanent sample positions. New player numbers start at 31.
create table public.thorax_log_player_numbers (
  user_id uuid primary key references auth.users(id) on delete cascade,
  account_number integer generated always as identity (start with 31) unique
);
alter table public.thorax_log_player_numbers enable row level security;
revoke all on public.thorax_log_player_numbers from public, anon, authenticated;
revoke all on sequence public.thorax_log_player_numbers_account_number_seq from public, anon, authenticated;

create function public.thorax_assign_log_player_number() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.thorax_log_player_numbers where user_id = new.user_id) then
    insert into public.thorax_log_player_numbers(user_id) values (new.user_id)
    on conflict (user_id) do nothing;
  end if;
  return new;
end;
$$;
revoke all on function public.thorax_assign_log_player_number() from public, anon, authenticated;
create trigger thorax_number_completed_assessment after insert or update of record on public.thorax_attempts
for each row when (new.record->>'phase' = '2' and new.record->>'status' = '1')
execute function public.thorax_assign_log_player_number();

insert into public.thorax_log_player_numbers(user_id)
select user_id from public.thorax_attempts
where record->>'phase' = '2' and record->>'status' = '1'
group by user_id order by min(created_at), user_id
on conflict (user_id) do nothing;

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
    select r.user_id as account_id, n.account_number, null::smallint as position,
      max(finished_at) over (partition by r.user_id) as latest_play,
      r.record->>'unitId' as unit_id, (r.record->>'mode')::int as mode, (r.record->>'difficulty')::int as difficulty,
      (r.finished_at at time zone 'UTC')::date as played, round((r.record->>'score')::numeric)::int as score,
      r.retries + (select count(*) from checkpoints c where c.user_id = r.user_id and c.generation = r.generation
        and c.record->'attempt'->>'scenarioId' = r.record->>'scenarioId'
        and c.record->'attempt'->>'contentVersion' = r.record->>'contentVersion'
        and c.began_at <= r.finished_at) as retries
    from ranked r join public.thorax_log_player_numbers n on n.user_id = r.user_id where latest = 1
    union all
    select s.account_id, a.position::integer, a.position, null, d.definition->>'unitId', (d.definition->>'mode')::int,
      (d.definition->>'difficulty')::int, s.date_played, s.score_percent, s.assessment_retries
    from samples s join public.thorax_log_accounts a using (account_id)
    join lateral (select definition from public.thorax_learning_definitions where id = s.scenario_id
      order by version desc limit 1) d on true
  )
  select coalesce(jsonb_agg(jsonb_build_object('accountId',account_id,'accountNumber',account_number,'unitId',unit_id,'mode',mode,
    'difficulty',difficulty,'datePlayed',played,'scorePercent',score,'assessmentRetries',retries)
    order by latest_play desc nulls last, position, account_id, mode, unit_id, difficulty), '[]'::jsonb)
    into results from activity_rows;
  return jsonb_build_object('accounts',results);
end;
$$;
