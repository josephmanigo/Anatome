-- Disposable database only. Scores represent already evaluated assessment records.
begin;
insert into auth.users (id,email,email_confirmed_at,is_anonymous) values
  ('00000000-0000-4000-8000-000000000001','joseph.manigo@hcdc.edu.ph',now(),false),
  ('00000000-0000-4000-8000-000000000002','learner@example.test',now(),false);

insert into public.thorax_attempts (user_id,id,generation,record)
select '00000000-0000-4000-8000-000000000002', a.id, 0,
  jsonb_build_object('phase',a.phase,'status',1,'scenarioId',a.scenario,'unitId',d.definition->>'unitId',
    'mode',d.definition->'mode','difficulty',d.definition->'difficulty','contentVersion',d.version,
    'score',a.score,'completedUtc',a.played)
from (values
  ('first','chest-wall-1-0',2,71,'2026-12-03T12:00:00Z'),
  ('retry','chest-wall-1-0',2,88,'2026-12-05T12:00:00Z'),
  ('medium','chest-wall-1-1',2,76,'2026-12-06T12:00:00Z'),
  ('dissect','airways-3-2',2,62,'2026-12-07T12:00:00Z'),
  ('practice','airways-3-2',1,99,'2026-12-08T12:00:00Z')
) a(id,scenario,phase,score,played)
join lateral (select definition,version from public.thorax_learning_definitions
  where id=a.scenario order by version desc limit 1) d on true;

-- A retry started before the finish counts even if saved later. Newer retries cannot change that finish.
insert into public.thorax_checkpoints (user_id,attempt_id,generation,record)
select a.user_id, c.id, a.generation, jsonb_build_object('savedUtc',c.saved,'attempt',
  a.record || jsonb_build_object('id',c.id,'phase',c.phase,'status',0,'startedUtc',c.started))
from public.thorax_attempts a cross join (values
  ('unfinished',2,'2026-12-04T12:00:00Z','2026-12-08T12:00:00Z'),
  ('retry',2,'2026-12-04T12:00:00Z','2026-12-04T12:00:00Z'),
  ('practice-save',1,'2026-12-04T12:00:00Z','2026-12-04T12:00:00Z'),
  ('after-finish',2,'2026-12-05T12:00:01Z','2026-12-05T12:00:01Z'),
  ('old-save',2,null,'2026-12-04T12:00:00Z'),
  ('unknown-time',2,'invalid','invalid')) c(id,phase,started,saved)
where a.id='retry';

set local role authenticated;
do $$ declare rows jsonb; begin
  perform set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000002',true);
  begin
    perform public.thorax_activity_logs();
    raise exception 'Learner could read activity logs';
  exception when insufficient_privilege then null;
  end;
  perform set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000001',true);
  rows := public.thorax_activity_logs()->'accounts';
  if jsonb_array_length(rows) <> 416
    or (select count(distinct r->>'accountNumber') from jsonb_array_elements(rows) r) <> 31
    or exists (select 1 from jsonb_array_elements(rows) r group by r->>'accountId'
               having count(distinct r->>'accountNumber') <> 1)
    or exists (select 1 from generate_series(1,30) a(n) cross join generate_series(0,3) m(id)
               where not exists (select 1 from jsonb_array_elements(rows) r
                 where (r->>'accountNumber')::int = a.n and (r->>'mode')::int = m.id
                 group by r->>'unitId' having count(distinct (r->>'difficulty')::int) = 3))
    or (rows->0->>'accountNumber')::int < 31
    or exists (select 1 from jsonb_array_elements(rows) r where (r->>'accountNumber')::int between 1 and 30
               group by r->>'accountNumber' having count(distinct r->>'datePlayed') <> 1)
    or exists (select 1 from jsonb_array_elements(rows) r where (r->>'accountNumber')::int between 1 and 30
               and not exists (select 1 from jsonb_array_elements(public.thorax_demo_logs()->'accounts') a
                               where a->>'accountId' = r->>'accountId' and a->>'datePlayed' = r->>'datePlayed'))
    or exists (select 1 from jsonb_array_elements(rows) r where (r->>'accountNumber')::int between 1 and 30
               and ((r->>'scorePercent')::int not between 50 and 100 or (r->>'scorePercent')::int % 5 <> 0))
    or not exists (select 1 from jsonb_array_elements(rows) r
                   where r @> '{"accountNumber":2,"unitId":"airways","mode":1,"difficulty":1,"scorePercent":75,"assessmentRetries":4}')
    or not (rows->0 @> '{"unitId":"chest-wall","mode":1,"difficulty":0,"scorePercent":88,"assessmentRetries":3}')
    or not (rows->1 @> '{"unitId":"chest-wall","mode":1,"difficulty":1,"scorePercent":76,"assessmentRetries":0}')
    or not (rows->2 @> '{"unitId":"airways","mode":3,"difficulty":2,"scorePercent":62,"assessmentRetries":0,"datePlayed":"2026-12-07"}')
    or exists (select 1 from jsonb_array_elements(rows) r
               where r->>'accountId' <> '00000000-0000-4000-8000-000000000002'
                 and case when r->>'difficulty' = '2' then (r->>'assessmentRetries')::int <= 5
                          else (r->>'assessmentRetries')::int not between 2 and 5 end)
    or exists (select 1 from jsonb_array_elements(rows) r where not (r ?& array['unitId','mode','difficulty','accountId','accountNumber','datePlayed','scorePercent','assessmentRetries']))
    or exists (select 1 from jsonb_array_elements(rows) r where r->>'accountId' <> '00000000-0000-4000-8000-000000000002'
      and exists (select 1 from generate_series(0,(r->>'difficulty')::int-1) level where not exists (
        select 1 from jsonb_array_elements(rows) prior where prior->>'accountId'=r->>'accountId'
          and prior->>'unitId'=r->>'unitId' and prior->>'mode'=r->>'mode'
          and (prior->>'difficulty')::int=level and (prior->>'scorePercent')::int>=80
          and prior->>'datePlayed'<=r->>'datePlayed')))
    or has_table_privilege('authenticated','public.thorax_log_account_history','select')
    or has_table_privilege('authenticated','public.thorax_log_player_numbers','select')
    or has_function_privilege('anon','public.thorax_activity_logs()','execute') then
    raise exception 'Wrong activity, difficulty, score, retries, or access';
  end if;
end $$;
rollback;
