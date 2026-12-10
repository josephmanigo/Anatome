-- Complete one topic per mode for each sample account. An earlier score below
-- the unlock threshold stays in history when the account moves to another topic.
with catalog as (
  select id, definition->>'unitId' as unit_id, (definition->>'mode')::int as mode,
         (definition->>'difficulty')::int as difficulty
  from (select distinct on (id) id, definition from public.thorax_learning_definitions
        order by id, version desc) latest
), topics as (
  select mode, unit_id from catalog
  where mode between 0 and 3 and difficulty between 0 and 2
  group by mode, unit_id having count(distinct difficulty) = 3
), played as (
  select account_id, scenario_id, date_played, score_percent from public.thorax_log_accounts
  union all
  select account_id, scenario_id, date_played, score_percent from public.thorax_log_account_history
), progress as (
  select p.account_id, c.mode, c.unit_id, max(c.difficulty) as last_level,
         max(p.date_played) as last_date, bool_and(c.difficulty = 2 or p.score_percent >= 80) as can_advance
  from played p join catalog c on c.id = p.scenario_id
  group by p.account_id, c.mode, c.unit_id
), selected as (
  select distinct on (a.position,t.mode) a.account_id, a.date_played, t.mode, t.unit_id,
         p.last_level, p.last_date, decode(md5(a.account_id::text || '/' || t.unit_id || '/' || t.mode), 'hex') as seed
  from public.thorax_log_accounts a cross join topics t
  left join progress p on p.account_id = a.account_id and p.mode = t.mode and p.unit_id = t.unit_id
  where p.can_advance is not false
  order by a.position, t.mode, p.last_level desc nulls last, md5(a.account_id::text || '/' || t.mode || '/' || t.unit_id), t.unit_id
), schedule as (
  select s.*, coalesce(s.last_date,
         (select max(other.last_date) from progress other where other.account_id = s.account_id and other.mode = s.mode),
         s.date_played - (2 + get_byte(s.seed, 0) % 8)) as start_date
  from selected s
)
insert into public.thorax_log_account_history(account_id, scenario_id, date_played, score_percent, assessment_retries)
select s.account_id, c.id,
       s.start_date + (select sum(1 + get_byte(s.seed, step) % 2)::int
                       from generate_series(coalesce(s.last_level,-1) + 1, c.difficulty) step),
       case c.difficulty when 0 then 85 + 5 * (get_byte(s.seed, 3) % 4)
                         when 1 then 80 + 5 * (get_byte(s.seed, 4) % 5)
                         else 65 + 5 * (get_byte(s.seed, 5) % 8) end,
       case c.difficulty when 0 then 2 + get_byte(s.seed, 6) % 2
                         when 1 then 3 + get_byte(s.seed, 7) % 3
                         else 6 + get_byte(s.seed, 8) % 4 end
from schedule s join catalog c on c.mode = s.mode and c.unit_id = s.unit_id
where c.difficulty between coalesce(s.last_level,-1) + 1 and 2
on conflict (account_id, scenario_id) do nothing;
