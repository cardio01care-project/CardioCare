-- Run against a disposable local database after 202612150007. No fixtures persist.
begin;

insert into auth.users(id, raw_user_meta_data, email_confirmed_at)
select ('ee150007-0000-4000-8000-' || lpad(i::text, 12, '0'))::uuid,
       jsonb_build_object('name', 'Fixture ' || i), now()
from generate_series(1, 8) i;

insert into public.account_roles(user_id, role, is_active)
select ('ee150007-0000-4000-8000-' || lpad(i::text, 12, '0'))::uuid,
       case when i = 1 then 'doctor' when i in (2, 3) then 'secretary' else 'patient' end,
       i <> 5
from generate_series(1, 8) i;

insert into private.doctor_secretaries(secretary_id, doctor_id, is_active)
values ('ee150007-0000-4000-8000-000000000002', 'ee150007-0000-4000-8000-000000000001', true),
       ('ee150007-0000-4000-8000-000000000003', 'ee150007-0000-4000-8000-000000000001', true);

-- 4: activated without request; 5: not activated; 6: approved;
-- 7: already linked (even an inactive link excludes it); 8: request submitted.
insert into private.patient_onboarding(
  id, patient_id, doctor_id, created_by, account_activated_at,
  identity_verified_at, approved_at, approved_by, association_requested_at
)
select ('ee150007-0001-4000-8000-' || lpad(i::text, 12, '0'))::uuid,
       ('ee150007-0000-4000-8000-' || lpad(i::text, 12, '0'))::uuid,
       'ee150007-0000-4000-8000-000000000001',
       'ee150007-0000-4000-8000-000000000002',
       case when i <> 5 then now() end,
       case when i = 6 then now() end,
       case when i = 6 then now() end,
       case when i = 6 then 'ee150007-0000-4000-8000-000000000002'::uuid end,
       case when i = 8 then now() end
from generate_series(4, 8) i;

insert into private.doctor_patients(patient_id, doctor_id, approved_by, is_active)
values ('ee150007-0000-4000-8000-000000000007',
        'ee150007-0000-4000-8000-000000000001',
        'ee150007-0000-4000-8000-000000000002', false);

set local role authenticated;
do $$
declare
  owner constant uuid := 'ee150007-0000-4000-8000-000000000002';
  other constant uuid := 'ee150007-0000-4000-8000-000000000003';
  entries jsonb;
begin
  perform set_config('request.jwt.claims', jsonb_build_object('sub', owner)::text, true);
  if auth.uid() is distinct from owner then raise exception 'FAIL: owner identity'; end if;
  entries := public.cardio_secretary_association_requests();
  if not exists (
    select 1 from jsonb_array_elements(entries) as entry(item)
    where item ->> 'request_id' = 'ee150007-0001-4000-8000-000000000004'
      and item ->> 'status' = 'pending' and item ->> 'verified_at' is not null
      and item -> 'identity_verified' = 'null'::jsonb
  ) then raise exception 'FAIL: activated patient absent or incompatible'; end if;
  if not exists (
    select 1 from jsonb_array_elements(entries) as entry(item)
    where item ->> 'request_id' = 'ee150007-0001-4000-8000-000000000008'
      and item -> 'identity_verified' = 'false'::jsonb
  ) then raise exception 'FAIL: submitted request absent or incompatible'; end if;
  if exists (
    select 1 from jsonb_array_elements(entries) as entry(item)
    where item ->> 'request_id' in (
      'ee150007-0001-4000-8000-000000000005',
      'ee150007-0001-4000-8000-000000000006',
      'ee150007-0001-4000-8000-000000000007'
    )
  ) then raise exception 'FAIL: non-activated, approved or linked patient visible'; end if;

  perform set_config('request.jwt.claims', jsonb_build_object('sub', other)::text, true);
  if auth.uid() is distinct from other then raise exception 'FAIL: other identity'; end if;
  if exists (
    select 1 from jsonb_array_elements(public.cardio_secretary_association_requests()) as entry(item)
    where item ->> 'request_id' like 'ee150007-0001-4000-8000-%'
  ) then raise exception 'FAIL: another assistant sees the dossier'; end if;
  raise notice 'PASS: owner visibility, assistant isolation and exclusions';
end;
$$;
rollback;
