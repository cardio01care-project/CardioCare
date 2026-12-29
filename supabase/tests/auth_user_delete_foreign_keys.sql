-- Run after 202612150010 in the authorized CardioCare-Test SQL Editor.
-- Use the SQL Editor's administrative role. All rows below are fictitious.
begin;

do $$
declare
  patient_id_to_delete uuid := gen_random_uuid();
  patient_id_to_keep uuid := gen_random_uuid();
  doctor_id_to_delete uuid := gen_random_uuid();
  secretary_id_to_delete uuid := gen_random_uuid();
  secretary_id_to_keep uuid := gen_random_uuid();
  request_to_delete uuid := gen_random_uuid();
  request_to_keep_until_doctor_delete uuid := gen_random_uuid();
  staging_id uuid := gen_random_uuid();
begin
  insert into auth.users(id, raw_user_meta_data)
  select id, jsonb_build_object('name', 'Synthetic deletion test')
  from unnest(array[patient_id_to_delete, patient_id_to_keep,
    doctor_id_to_delete, secretary_id_to_delete, secretary_id_to_keep]) id;

  insert into public.account_roles(user_id, role, is_active)
  values (patient_id_to_delete, 'patient', true),
    (patient_id_to_keep, 'patient', true), (doctor_id_to_delete, 'doctor', true),
    (secretary_id_to_delete, 'secretary', true), (secretary_id_to_keep, 'secretary', false);

  insert into private.doctor_applications(user_id, email, full_name, specialty, order_number)
  values (doctor_id_to_delete, doctor_id_to_delete::text || '@example.invalid',
    'Synthetic Doctor', 'Cardiologie', 'TEST-123');
  insert into private.pending_secretaries(user_id, requested_by)
  values (secretary_id_to_delete, doctor_id_to_delete),
    (secretary_id_to_keep, doctor_id_to_delete);

  insert into private.doctor_secretaries(secretary_id, doctor_id, is_active)
  values (secretary_id_to_delete, doctor_id_to_delete, true),
    (secretary_id_to_keep, doctor_id_to_delete, false);
  insert into private.doctor_patients(patient_id, doctor_id, approved_by, is_active)
  values (patient_id_to_delete, doctor_id_to_delete, secretary_id_to_delete, true),
    (patient_id_to_keep, doctor_id_to_delete, secretary_id_to_delete, true);
  insert into private.patient_onboarding(id, patient_id, doctor_id, created_by)
  values (request_to_delete, patient_id_to_delete, doctor_id_to_delete, secretary_id_to_delete),
    (request_to_keep_until_doctor_delete, patient_id_to_keep, doctor_id_to_delete, secretary_id_to_keep);
  insert into private.patient_onboarding_credentials(request_id, identity_digest)
  values (request_to_delete, decode(repeat('01', 32), 'hex')),
    (request_to_keep_until_doctor_delete, decode(repeat('02', 32), 'hex'));
  insert into private.patient_creation_staging(request_id, secretary_id, email, identity_digest)
  values (staging_id, secretary_id_to_delete, staging_id::text || '@example.invalid', repeat('a', 64));

  insert into public.measurements(id, patient_id, bpm, measured_at, simulated)
  values (gen_random_uuid(), patient_id_to_delete, 72, now(), true),
    (gen_random_uuid(), patient_id_to_keep, 72, now(), true);
  insert into public.alerts(id, patient_id, type, severity, occurred_at, simulated)
  values (gen_random_uuid(), patient_id_to_delete, 'sos', 'attention', now(), true);
  insert into public.symptoms(id, patient_id, symptoms, noted_at)
  values (gen_random_uuid(), patient_id_to_delete, '[]'::jsonb, now());

  delete from auth.users where id = patient_id_to_delete;
  if not found or exists (select 1 from public.account_roles where user_id = patient_id_to_delete)
    or exists (select 1 from private.doctor_patients where patient_id = patient_id_to_delete)
    or exists (select 1 from private.patient_onboarding where id = request_to_delete)
    or exists (select 1 from private.patient_onboarding_credentials where request_id = request_to_delete)
    or exists (select 1 from private.medical_sync_counters where patient_id = patient_id_to_delete)
    or exists (select 1 from public.measurements where patient_id = patient_id_to_delete)
    or exists (select 1 from public.alerts where patient_id = patient_id_to_delete)
    or exists (select 1 from public.symptoms where patient_id = patient_id_to_delete)
  then raise exception 'FAIL: patient deletion or dependent rows'; end if;

  delete from auth.users where id = secretary_id_to_delete;
  if not found or exists (select 1 from public.account_roles where user_id = secretary_id_to_delete)
    or exists (select 1 from private.pending_secretaries where user_id = secretary_id_to_delete)
    or exists (select 1 from private.doctor_secretaries where secretary_id = secretary_id_to_delete)
    or exists (select 1 from private.patient_creation_staging where request_id = staging_id)
    or not exists (select 1 from private.doctor_patients
      where patient_id = patient_id_to_keep and doctor_id = doctor_id_to_delete
        and approved_by is null and is_active)
    or not exists (select 1 from private.patient_onboarding where id = request_to_keep_until_doctor_delete)
  then raise exception 'FAIL: secretary deletion or loss of surviving association'; end if;

  delete from auth.users where id = doctor_id_to_delete;
  if not found or exists (select 1 from public.account_roles where user_id = doctor_id_to_delete)
    or exists (select 1 from private.doctor_applications where user_id = doctor_id_to_delete)
    or exists (select 1 from private.doctor_secretaries where doctor_id = doctor_id_to_delete)
    or exists (select 1 from private.doctor_patients where doctor_id = doctor_id_to_delete)
    or exists (select 1 from private.patient_onboarding where id = request_to_keep_until_doctor_delete)
    or exists (select 1 from private.patient_onboarding_credentials
      where request_id = request_to_keep_until_doctor_delete)
    or not exists (select 1 from private.pending_secretaries
      where user_id = secretary_id_to_keep and requested_by is null)
    or not exists (select 1 from auth.users where id = patient_id_to_keep)
    or not exists (select 1 from public.measurements where patient_id = patient_id_to_keep)
  then raise exception 'FAIL: doctor deletion or loss of surviving patient data'; end if;

  raise notice 'PASS: three direct Auth deletes and fixture checks';
end;
$$;

rollback;
