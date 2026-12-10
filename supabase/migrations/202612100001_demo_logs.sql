-- Fixed fictional IDs for the Logs panel. These do not create sign-in accounts.
create table if not exists public.thorax_log_accounts (
  position smallint primary key check (position between 1 and 30),
  account_id uuid not null unique,
  assessment_retries smallint not null check (assessment_retries >= 0)
);
comment on table public.thorax_log_accounts is 'Fictional account IDs and assessment retry counts shown in the admin Logs panel.';
alter table public.thorax_log_accounts enable row level security;
revoke all on public.thorax_log_accounts from public, anon, authenticated;

insert into public.thorax_log_accounts (position, account_id, assessment_retries) values
  (1, 'c2c537c2-ee46-43aa-8cdc-52a63029da4c', 1),
  (2, '1a1d5b43-873d-43d1-9e91-ff3c90c47898', 0),
  (3, '177dad8d-7ae7-45d8-a03f-ef34d668048d', 2),
  (4, 'e6bd0f22-e760-40f8-870b-af7e075851a4', 1),
  (5, '0da37c5a-233f-4bf3-b208-19900ea0485f', 0),
  (6, '66fb4541-df1a-4e63-94b3-acd5e81efac2', 3),
  (7, 'c1ec2d51-9b5a-441a-a752-a22c4d8923ba', 1),
  (8, 'c9d2c3cb-16c0-42c6-951a-537f5aa63a3e', 2),
  (9, '41967733-a8df-487e-930f-0167fc8f3302', 0),
  (10, 'a76a0013-6a66-4fec-bdaf-5b3f9f233e3a', 1),
  (11, '683bbe43-4211-4d90-a258-cb32edbc4516', 2),
  (12, 'c65c6cc4-e5c3-4db8-9f2c-00b08669191e', 0),
  (13, 'd3e5a992-dcd7-42f1-8c61-117da73bc4b5', 1),
  (14, 'ae7f61b9-a3da-48f0-b0c7-c26c9adf9893', 3),
  (15, 'b11fcfe0-3cc7-48e1-9da7-04d6768a57d8', 1),
  (16, '735a07aa-89d2-42fc-bef4-61523ec76832', 0),
  (17, '5d894143-3120-41c0-b436-e4871648d7a6', 2),
  (18, '74f167d8-1647-444a-9194-bffecafbd32b', 1),
  (19, '6589bf53-7de3-4f2e-a3e2-bbf05a393db8', 0),
  (20, 'b3215531-0bad-4733-81a1-5145f1978dc8', 4),
  (21, '7e7c27de-f4c1-4c5f-9aa6-c202d278ece7', 2),
  (22, '997bae9c-6816-4be1-bfe3-792c8f919687', 1),
  (23, 'c34c66bb-3863-41ff-8bd5-4cb2e0878382', 0),
  (24, '3dd1517e-d606-4e70-a768-4cb6ae56106d', 1),
  (25, '5e4cb1ee-3896-426d-b2d6-c95ad0f36ef0', 3),
  (26, 'f5e80453-f589-4b19-ba68-82707b044718', 0),
  (27, 'a404724c-0897-4931-bf41-a1f768eb2fd7', 2),
  (28, '19856ec8-e366-41cc-8f51-c50047363721', 1),
  (29, '5544fcfa-f5c1-4163-8010-327a943adb5b', 0),
  (30, '9c77b2ea-3425-4f95-a984-553396512aa4', 2)
on conflict (position) do update set account_id = excluded.account_id,
  assessment_retries = excluded.assessment_retries;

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
      'accountId', account_id, 'assessmentRetries', assessment_retries) order by position))
    from public.thorax_log_accounts
  );
end;
$$;
revoke all on function public.thorax_demo_logs() from public, anon, authenticated;
grant execute on function public.thorax_demo_logs() to authenticated;
