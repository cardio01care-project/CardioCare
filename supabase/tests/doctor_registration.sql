-- Disposable local database with the migrations applied. Uses fictitious identities.
begin;

do $$
declare
  i integer;
  email_bucket constant text := repeat('a', 64);
begin
  for i in 1..5 loop
    if not public.cardio_consume_doctor_registration_attempt(
        encode(sha256(convert_to(i::text, 'UTF8')), 'hex'), email_bucket) then
      raise exception 'Registration restricted prematurely';
    end if;
  end loop;
  if public.cardio_consume_doctor_registration_attempt(repeat('b', 64), email_bucket) then
    raise exception 'Changing IP bypassed the email limit';
  end if;
  for i in 1..30 loop
    if not public.cardio_consume_doctor_registration_attempt(repeat('c', 64),
        encode(sha256(convert_to(i::text, 'UTF8')), 'hex')) then
      raise exception 'IP quota restricted prematurely';
    end if;
  end loop;
  if public.cardio_consume_doctor_registration_attempt(repeat('c', 64), repeat('d', 64)) then
    raise exception 'Changing email bypassed the IP limit';
  end if;
end $$;

do $$
declare
  doctor_id constant uuid := 'bd230001-0000-4000-8000-000000000001';
  patient_id constant uuid := 'bd230001-0000-4000-8000-000000000002';
  forged_id constant uuid := 'bd230001-0000-4000-8000-000000000003';
  fixture_email constant text := 'doctor-registration-fixture@example.invalid';
  stage_id uuid;
begin
  stage_id := public.cardio_stage_doctor_application(
    fixture_email, 'Médecin Test', 'Cardiologie', 'ORD-FIXTURE'
  );
  insert into auth.users(id, email, raw_app_meta_data, raw_user_meta_data)
  values (doctor_id, fixture_email, jsonb_build_object(
    'cardio_request', 'pending_doctor', 'cardio_doctor_application', stage_id
  ), '{}'::jsonb),
  (patient_id, 'doctor-patient-fixture@example.invalid', '{}'::jsonb, '{}'::jsonb),
  (forged_id, 'doctor-forged-fixture@example.invalid', '{}'::jsonb,
    jsonb_build_object('role','doctor','is_active',true,'cardio_request','pending_doctor'));

  if exists (select from public.account_roles where user_id = forged_id)
     or not exists (select from public.account_roles
       where user_id = doctor_id and role = 'doctor' and not is_active)
     or not exists (select from private.doctor_applications
       where user_id = doctor_id and order_number = 'ORD-FIXTURE' and email_verified_at is null)
     or exists (select from private.doctor_application_staging where id = stage_id)
     or public.cardio_approve_doctor_application(doctor_id)
     or public.cardio_verify_doctor_application_email(doctor_id, fixture_email) then
    raise exception 'Incorrect staging, role forgery or preliminary approval';
  end if;

  insert into public.account_roles(user_id, role, is_active)
  values (patient_id, 'patient', true);
  -- Even a pre-existing active link must not authorize an inactive doctor.
  insert into private.doctor_patients(patient_id, doctor_id, approved_by, is_active)
  values (patient_id, doctor_id, doctor_id, true);
  insert into public.measurements(id, patient_id, bpm, measured_at, simulated)
  values (gen_random_uuid(), patient_id, 72, now(), true);
  insert into public.alerts(id, patient_id, type, severity, occurred_at, simulated)
  values (gen_random_uuid(), patient_id, 'sos', 'attention', now(), true);
  insert into public.symptoms(id, patient_id, symptoms, noted_at)
  values (gen_random_uuid(), patient_id, '[]'::jsonb, now());

  if has_function_privilege('anon','public.cardio_approve_doctor_application(uuid)','execute')
    or has_function_privilege('authenticated','public.cardio_approve_doctor_application(uuid)','execute')
    or has_function_privilege('service_role','public.cardio_approve_doctor_application(uuid)','execute')
    or has_function_privilege('authenticated','public.cardio_pending_doctor_application(text)','execute')
    or has_function_privilege('authenticated','public.cardio_verify_doctor_application_email(uuid,text)','execute')
    or has_function_privilege('authenticated','public.cardio_stage_doctor_application(text,text,text,text)','execute')
    or has_function_privilege('anon','public.cardio_consume_doctor_registration_attempt(text,text)','execute')
  then raise exception 'Excessive registration privileges'; end if;
end $$;

set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub":"bd230001-0000-4000-8000-000000000001"}', true);
do $$
begin
  if auth.uid() is distinct from 'bd230001-0000-4000-8000-000000000001'::uuid
    or exists (select from public.measurements)
    or exists (select from public.alerts)
    or exists (select from public.symptoms)
    or public.cardio_doctor_patients() <> '[]'::jsonb
  then raise exception 'Inactive doctor has access'; end if;
  begin
    perform public.cardio_approve_doctor_application(auth.uid());
    raise exception 'Self-approval accepted';
  exception when insufficient_privilege then
    null;
  end;
end $$;
reset role;

do $$
declare
  doctor_id constant uuid := 'bd230001-0000-4000-8000-000000000001';
  old_version bigint;
begin
  update auth.users set email_confirmed_at = now() where id = doctor_id;
  if public.cardio_approve_doctor_application(doctor_id) then
    raise exception 'Approval bypassed application email proof';
  end if;
  if not public.cardio_verify_doctor_application_email(doctor_id,
      'doctor-registration-fixture@example.invalid') then
    raise exception 'Email proof not recorded';
  end if;
  select permissions_version into old_version from public.account_roles where user_id = doctor_id;
  if not public.cardio_approve_doctor_application(doctor_id) then
    raise exception 'Administrative approval refused';
  end if;
  if not exists (select from public.account_roles where user_id = doctor_id
       and role = 'doctor' and is_active and permissions_version = old_version + 1) then
    raise exception 'Invalid administrative approval';
  end if;
  if public.cardio_approve_doctor_application(doctor_id) then
    raise exception 'Administrative approval accepted twice';
  end if;
end $$;

set local role authenticated;
do $$
begin
  if jsonb_array_length(public.cardio_doctor_patients()) <> 1 then
    raise exception 'Approved doctor cannot read the linked fixture';
  end if;
end $$;
rollback;
