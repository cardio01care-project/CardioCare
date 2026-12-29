-- Run after 202612150017 on a disposable database. All fixtures roll back.
begin;

insert into auth.users(id, email, email_confirmed_at)
values
  ('ee150011-0000-4000-8000-000000000001', 'doctor-11@example.invalid', now()),
  ('ee150011-0000-4000-8000-000000000002', 'assistant-11@example.invalid', now()),
  ('ee150011-0000-4000-8000-000000000004', 'legacy-11@example.invalid', now()),
  ('ee150011-0000-4000-8000-000000000005', 'pending-11@example.invalid', null);

insert into public.account_roles(user_id, role, is_active)
values
  ('ee150011-0000-4000-8000-000000000001', 'doctor', true),
  ('ee150011-0000-4000-8000-000000000002', 'secretary', true),
  ('ee150011-0000-4000-8000-000000000004', 'patient', true),
  ('ee150011-0000-4000-8000-000000000005', 'patient', false);

insert into private.doctor_secretaries(secretary_id, doctor_id, is_active)
values ('ee150011-0000-4000-8000-000000000002', 'ee150011-0000-4000-8000-000000000001', true);

-- Exercise the actual creation trigger, OTP account activation, and link RPCs.
select public.cardio_stage_patient_otp_creation(
  'ee150011-0001-4000-8000-000000000003', 'ee150011-0000-4000-8000-000000000002',
  'otp-11@example.invalid', repeat('a', 64), repeat('b', 64),
  'v1:' || repeat('1', 24) || ':' || repeat('0', 44), repeat('c', 64)
);
insert into auth.users(id, email, raw_app_meta_data, encrypted_password)
values ('ee150011-0000-4000-8000-000000000003', 'otp-11@example.invalid',
  '{"cardiocare_patient_request":"ee150011-0001-4000-8000-000000000003","cardio_patient_activation_flow":"email-otp-v1"}',
  'fixture-initial');
update auth.users set email_confirmed_at = clock_timestamp()
where id = 'ee150011-0000-4000-8000-000000000003';
update auth.users set encrypted_password = 'fixture-updated'
where id = 'ee150011-0000-4000-8000-000000000003';

set local role authenticated;
select set_config('request.jwt.claim.sub', 'ee150011-0000-4000-8000-000000000003', true);
do $$
begin
  if public.cardio_activate_patient() is distinct from true then
    raise exception 'OTP account activation failed';
  end if;
end $$;

select set_config('request.jwt.claim.sub', 'ee150011-0000-4000-8000-000000000002', true);
select public.cardio_secretary_request_patient_association('ee150011-0000-4000-8000-000000000003', true);
reset role;
-- The identity-view RPC normally runs on the server before verification.
select count(*) from public.cardio_view_patient_cin(
  'ee150011-0000-4000-8000-000000000003', 'ee150011-0000-4000-8000-000000000002'
);
set local role authenticated;
select public.cardio_verify_patient_identity('ee150011-0000-4000-8000-000000000003');
select public.cardio_approve_patient_association('ee150011-0000-4000-8000-000000000003');
reset role;

insert into private.patient_onboarding(
  patient_id, doctor_id, created_by, identity_verified_at, approved_at, approved_by, activated_at
) values
  ('ee150011-0000-4000-8000-000000000004', 'ee150011-0000-4000-8000-000000000001',
   'ee150011-0000-4000-8000-000000000002', now(), now(), 'ee150011-0000-4000-8000-000000000002', now()),
  ('ee150011-0000-4000-8000-000000000005', 'ee150011-0000-4000-8000-000000000001',
   'ee150011-0000-4000-8000-000000000002', null, null, null, null);

set local role authenticated;
do $$
declare
  actual jsonb;
begin
  -- Only "active" maps to Associé in the assistant's list, filters and badges.
  select jsonb_object_agg(patient_id, onboarding_status) into actual
  from public.cardio_secretary_patients();
  if actual ->> 'ee150011-0000-4000-8000-000000000003' is distinct from 'active' then
    raise exception 'Approved OTP patient still pending: %', actual;
  end if;
  if actual ->> 'ee150011-0000-4000-8000-000000000004' is distinct from 'activated' then
    raise exception 'Activated but unlinked patient shown as associated: %', actual;
  end if;
  if actual ->> 'ee150011-0000-4000-8000-000000000005' is distinct from 'pending_identity' then
    raise exception 'Unactivated patient no longer pending: %', actual;
  end if;
end $$;
reset role;
insert into private.doctor_patients(patient_id, doctor_id, approved_by, is_active)
values ('ee150011-0000-4000-8000-000000000004', 'ee150011-0000-4000-8000-000000000001',
  'ee150011-0000-4000-8000-000000000002', true);
set local role authenticated;
do $$
begin
  if not exists (select 1 from public.cardio_secretary_patients()
      where patient_id = 'ee150011-0000-4000-8000-000000000004'
        and onboarding_status = 'active') then
    raise exception 'Linked patient not shown as associated';
  end if;
end $$;
rollback;
