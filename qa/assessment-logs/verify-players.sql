-- Run in a disposable database with the learning and Logs migrations applied.
begin;
insert into auth.users (id,email,email_confirmed_at,is_anonymous) values
  ('00000000-0000-4000-8000-000000000001','joseph.manigo@hcdc.edu.ph',now(),false),
  ('00000000-0000-4000-8000-000000000002','learner@example.test',now(),false);

create function pg_temp.submit_attempt(attempt_id text, phase int, day text) returns void
language plpgsql as $$
declare rubric jsonb;
begin
  select definition into strict rubric from public.thorax_learning_definitions
  where definition->>'difficulty' = '0' order by id, version desc limit 1;
  perform public.thorax_sync_progress(0, true, jsonb_build_array(jsonb_build_object(
    'userId',auth.uid(), 'id',attempt_id, 'resetGeneration',0, 'status',1, 'phase',phase,
    'scenarioId',rubric->>'id', 'unitId',rubric->>'unitId', 'contentVersion',rubric->>'version',
    'mode',rubric->'mode', 'difficulty',rubric->'difficulty', 'completedUtc',day,
    'score',100, 'actions','[]'::jsonb)), '[]');
end;
$$;

set local role authenticated;
do $$
declare
  learner text := '00000000-0000-4000-8000-000000000002';
  admin text := '00000000-0000-4000-8000-000000000001';
  roster jsonb;
begin
  perform set_config('request.jwt.claim.sub',learner,true);
  perform pg_temp.submit_attempt('practice',1,'2026-12-05T12:00:00Z');
  begin
    perform public.thorax_assessment_logs();
    raise exception 'Learner could open Logs';
  exception when insufficient_privilege then null;
  end;
  perform set_config('request.jwt.claim.sub',admin,true);
  if jsonb_array_length(public.thorax_assessment_logs()->'accounts') <> 30 then
    raise exception 'Practice added an assessment row';
  end if;
  perform set_config('request.jwt.claim.sub',learner,true);
  perform pg_temp.submit_attempt('first',2,'2026-12-06T12:00:00Z');
  perform pg_temp.submit_attempt('first',2,'2026-12-06T12:00:00Z');
  perform set_config('request.jwt.claim.sub',admin,true);
  roster := public.thorax_assessment_logs()->'accounts';
  if jsonb_array_length(roster) <> 31 or roster->0 is distinct from jsonb_build_object(
    'accountId',learner, 'datePlayed','2026-12-06', 'scorePercent',0, 'assessmentRetries',0) then
    raise exception 'First assessment or repeated sync produced the wrong log';
  end if;
  perform set_config('request.jwt.claim.sub',learner,true);
  perform pg_temp.submit_attempt('retry',2,'2026-12-07T12:00:00Z');
  perform set_config('request.jwt.claim.sub',admin,true);
  roster := public.thorax_assessment_logs()->'accounts';
  if jsonb_array_length(roster) <> 31 or roster->0 is distinct from jsonb_build_object(
    'accountId',learner, 'datePlayed','2026-12-07', 'scorePercent',0, 'assessmentRetries',1)
    or jsonb_array_length(public.thorax_demo_logs()->'accounts') <> 30 then
    raise exception 'Retry or legacy roster mismatch';
  end if;
end;
$$;
reset role;
do $$ begin
  if has_function_privilege('anon','public.thorax_assessment_logs()','execute') then
    raise exception 'Guest can read assessment logs';
  end if;
end; $$;
rollback;
