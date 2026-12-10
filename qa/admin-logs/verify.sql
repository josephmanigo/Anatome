-- Run on a disposable local Supabase database after applying the Logs migrations.
-- All fixture accounts and role changes are rolled back at the end.
begin;

insert into auth.users (id, email, email_confirmed_at, is_anonymous) values
  ('00000000-0000-4000-8000-000000000001', 'joseph.manigo@hcdc.edu.ph', now(), false),
  ('00000000-0000-4000-8000-000000000002', 'learner@example.test', now(), false);

set local role anon;
do $$
begin
  if has_function_privilege(current_user, 'public.thorax_demo_logs()', 'execute')
     or has_table_privilege(current_user, 'public.thorax_log_accounts', 'select') then
    raise exception 'Guest has access to demo logs';
  end if;
end $$;

set local role authenticated;
do $$
begin
  perform set_config('request.jwt.claim.sub', '00000000-0000-4000-8000-000000000002', true);
  if has_table_privilege(current_user, 'public.thorax_log_accounts', 'select') then
    raise exception 'Learner can read the roster table';
  end if;
  begin
    perform public.thorax_demo_logs();
    raise exception 'Learner received demo logs';
  exception when insufficient_privilege then null;
  end;
end $$;

select set_config('request.jwt.claim.sub', '00000000-0000-4000-8000-000000000001', true);
do $$
declare accounts jsonb := public.thorax_demo_logs()->'accounts';
begin
  if jsonb_array_length(accounts) is distinct from 30
     or (select count(distinct value->>'accountId') from jsonb_array_elements(accounts)) <> 30 or exists (
    select 1 from jsonb_array_elements(accounts)
    where value->>'accountId' !~ '^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
       or jsonb_typeof(value->'assessmentRetries') is distinct from 'number'
       or (value->>'assessmentRetries')::int < 0
  ) then
    raise exception 'Unexpected demo roster';
  end if;
  if (select array_agg((item->>'scorePercent')::int order by n)
      from jsonb_array_elements(accounts) with ordinality as r(item, n))
      is distinct from array[
        42, 57, 38, 60, 45, 52, 47, 59, 33, 49,
        61, 40, 55, 48, 36, 63, 50, 46, 58, 41,
        54, 62, 39, 51, 47, 60, 43, 56, 32, 49] then
    raise exception 'Scores differ from the reference rows';
  end if;
  if (select array_agg((item->>'datePlayed')::date order by n)
      from jsonb_array_elements(accounts) with ordinality as r(item, n))
      is distinct from array[
        '2026-11-23', '2026-11-23', '2026-11-23', '2026-11-23', '2026-11-23',
        '2026-11-24', '2026-11-24', '2026-11-24', '2026-11-25', '2026-11-25',
        '2026-11-25', '2026-11-26', '2026-11-26', '2026-11-26', '2026-11-27',
        '2026-11-30', '2026-11-30', '2026-11-30', '2026-12-01', '2026-12-01',
        '2026-12-01', '2026-12-01', '2026-12-01', '2026-12-02', '2026-12-02',
        '2026-12-02', '2026-12-02', '2026-12-02', '2026-12-02', '2026-12-02']::date[] then
    raise exception 'Dates differ from the reference rows';
  end if;
end $$;

reset role;
update auth.users set email_confirmed_at = null where id = '00000000-0000-4000-8000-000000000001';
set local role authenticated;
do $$
begin
  begin
    perform public.thorax_demo_logs();
    raise exception 'Unverified email received demo logs';
  exception when insufficient_privilege then null;
  end;
end $$;

rollback;
