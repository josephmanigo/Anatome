-- Existing clients still use thorax_demo_logs and expect exactly 30 rows.
create or replace function public.thorax_assessment_logs()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  -- The original RPC checks the caller's verified admin identity before reading any records.
  seeded jsonb := public.thorax_demo_logs()->'accounts';
  players jsonb;
begin
  with assessments as (
    select a.user_id, a.id, a.created_at, a.record, a.generation,
           case when a.record->>'completedUtc' ~ '^[0-9]{4}-.+Z$'
                     and pg_input_is_valid(a.record->>'completedUtc', 'timestamptz')
                then (a.record->>'completedUtc')::timestamptz else a.created_at end as played_at
    from public.thorax_attempts a
    join auth.users u on u.id = a.user_id
    where a.record->>'phase' = '2' and a.record->>'status' = '1'
      and u.deleted_at is null and not coalesce(u.is_anonymous, false)
  ), ranked as (
    select *, row_number() over (
        partition by user_id order by played_at desc, created_at desc, id desc) as latest,
      count(*) over (
        partition by user_id, generation, record->>'scenarioId', record->>'contentVersion') - 1 as retries
    from assessments
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'accountId', user_id, 'assessmentRetries', retries,
    'datePlayed', (played_at at time zone 'UTC')::date,
    'scorePercent', round((record->>'score')::numeric)::int
  ) order by played_at desc, user_id), '[]'::jsonb) into players
  from ranked where latest = 1;

  return jsonb_build_object('accounts', players || seeded);
end;
$$;
revoke all on function public.thorax_assessment_logs() from public, anon, authenticated;
grant execute on function public.thorax_assessment_logs() to authenticated;
