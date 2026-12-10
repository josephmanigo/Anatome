alter table public.thorax_log_accounts add column if not exists scenario_id text;

-- Assign real catalog activities to the original 30 sample results.
update public.thorax_log_accounts l set scenario_id = s.id, assessment_retries = s.retries
from unnest(array[
  'chest-wall-1-0','airways-2-1','heart-coronaries-3-2','pneumonia-0-0','mediastinum-1-1',
  'pleura-lungs-2-0','asthma-0-1','vessels-valves-3-0','heart-coronaries-2-2','airways-1-1',
  'chest-wall-3-0','pneumothorax-0-2','mediastinum-2-1','pleura-lungs-1-0','vessels-valves-2-2',
  'heart-coronaries-1-0','aortic-stenosis-0-1','airways-3-1','chest-wall-2-0','mediastinum-3-2',
  'pleura-lungs-3-1','coronary-disease-0-0','heart-coronaries-1-2','vessels-valves-1-1','airways-2-0',
  'chest-wall-1-0','pleural-effusion-0-1','mediastinum-1-0','pleura-lungs-2-2','heart-coronaries-3-1'
], array[
  2,4,7,3,5, 2,4,3,8,3, 2,6,5,3,9,
  2,4,3,2,7, 5,3,8,4,2, 3,5,2,6,4
]) with ordinality as s(id, retries, position)
where l.position = s.position and (l.scenario_id, l.assessment_retries) is distinct from (s.id, s.retries);

alter table public.thorax_log_accounts alter column scenario_id set not null;

create or replace function public.thorax_activity_logs()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  -- This RPC checks the signed-in, confirmed admin before returning seed data.
  seeded jsonb := public.thorax_demo_logs()->'accounts';
  results jsonb;
begin
  with assessments as (
    select a.user_id, a.id, a.created_at, a.record, a.generation,
      case when a.record->>'completedUtc' ~ '^[0-9]{4}-.+Z$'
             and pg_input_is_valid(a.record->>'completedUtc', 'timestamptz')
           then (a.record->>'completedUtc')::timestamptz else a.created_at end as played_at
    from public.thorax_attempts a join auth.users u on u.id = a.user_id
    where a.record->>'phase' = '2' and a.record->>'status' = '1'
      and u.deleted_at is null and not coalesce(u.is_anonymous, false)
  ), ranked as (
    select *, row_number() over (
      partition by user_id, record->>'scenarioId' order by played_at desc, created_at desc, id desc) as latest,
      count(*) over (
        partition by user_id, generation, record->>'scenarioId', record->>'contentVersion') - 1 as retries
    from assessments
  ), rows as (
    select 0 as section, played_at, user_id, record->>'scenarioId' as scenario, 0::bigint as position,
      jsonb_build_object('accountId', user_id, 'unitId', record->>'unitId', 'mode', record->'mode',
        'difficulty', record->'difficulty', 'assessmentRetries', retries + (
          select count(*) from public.thorax_checkpoints c
          where c.user_id = ranked.user_id and c.generation = ranked.generation
            and c.record->'attempt'->>'phase' = '2'
            and c.record->'attempt'->>'scenarioId' = ranked.record->>'scenarioId'
            and c.record->'attempt'->>'contentVersion' = ranked.record->>'contentVersion'
            and not exists (select 1 from public.thorax_attempts done
                            where done.user_id = c.user_id and done.id = c.attempt_id)
        ), 'datePlayed', (played_at at time zone 'UTC')::date,
        'scorePercent', round((record->>'score')::numeric)::int) as item
    from ranked where latest = 1
    union all
    select 1, null, null, null, seeds.position,
      seeds.item || jsonb_build_object('unitId', d.definition->>'unitId', 'mode', d.definition->'mode',
        'difficulty', d.definition->'difficulty')
    from jsonb_array_elements(seeded) with ordinality seeds(item, position)
    join public.thorax_log_accounts l on l.account_id = (seeds.item->>'accountId')::uuid
    join lateral (select definition from public.thorax_learning_definitions where id = l.scenario_id
                  order by version desc limit 1) d on true
  )
  select coalesce(jsonb_agg(item order by section, played_at desc, user_id, scenario, position), '[]'::jsonb)
    into results from rows;
  return jsonb_build_object('accounts', results);
end;
$$;
revoke all on function public.thorax_activity_logs() from public, anon, authenticated;
grant execute on function public.thorax_activity_logs() to authenticated;
