-- Run only in a disposable database after applying migration 202612150003.
begin;
do $$
declare
  doctor uuid := gen_random_uuid();
  assistant uuid := gen_random_uuid();
  outsider uuid := gen_random_uuid();
  patient uuid := gen_random_uuid();
  dossier uuid := gen_random_uuid();
  recipient text := 'patient-mail-fixture@example.invalid';
  original text := repeat('a', 64);
  reference text := repeat('b', 64);
  first_code text := repeat('c', 64);
  second_code text := repeat('d', 64);
  third_code text := repeat('e', 64);
  activation text := repeat('f', 64);
begin
  insert into auth.users(id, email) values
    (doctor, 'doctor-mail-fixture@example.invalid'),
    (assistant, 'assistant-mail-fixture@example.invalid'),
    (outsider, 'outsider-mail-fixture@example.invalid'), (patient, recipient);
  insert into public.account_roles(user_id, role, is_active)
    values (doctor, 'doctor', true), (assistant, 'secretary', true),
      (outsider, 'secretary', true);
  insert into private.doctor_secretaries(secretary_id, doctor_id, is_active)
    values (assistant, doctor, true), (outsider, doctor, true);
  perform public.cardio_prepare_patient_onboarding(dossier, patient, assistant, original, reference);
  update private.patient_onboarding_credentials set mail_code_digest = decode(first_code, 'hex')
    where request_id = dossier;
  if public.cardio_rotate_patient_mail_code(assistant, dossier, second_code, recipient) then
    raise exception 'Cooldown bypassed';
  end if;
  update private.patient_onboarding set created_at = now() - interval '2 minutes' where id = dossier;
  if public.cardio_rotate_patient_mail_code(outsider, dossier, second_code, recipient)
     or public.cardio_rotate_patient_mail_code(assistant, dossier, second_code, 'wrong@example.invalid') then
    raise exception 'Unauthorized rotation';
  end if;
  update private.patient_onboarding_credentials set identity_reference_digest = null
    where request_id = dossier;
  if public.cardio_rotate_patient_mail_code(outsider, dossier, second_code, recipient) then
    raise exception 'Unauthorized legacy dossier access';
  end if;
  begin
    perform public.cardio_rotate_patient_mail_code(assistant, dossier, second_code, recipient);
    raise exception 'Expected legacy recovery guidance';
  exception when sqlstate 'P4101' then
    null;
  end;
  update private.patient_onboarding_credentials
  set identity_reference_digest = decode(reference, 'hex')
  where request_id = dossier;
  if not public.cardio_rotate_patient_mail_code(assistant, dossier, second_code, recipient) then
    raise exception 'Authorized rotation refused';
  end if;
  if public.cardio_verify_patient_identity_for_email(
      recipient, dossier, reference, original, activation, first_code) then
    raise exception 'Old code still valid';
  end if;
  update private.patient_onboarding set expires_at = now() - interval '1 second' where id = dossier;
  if public.cardio_verify_patient_identity_for_email(
      recipient, dossier, reference, original, activation, second_code) then
    raise exception 'Expired code still valid';
  end if;
  update private.patient_onboarding set expires_at = now() + interval '1 hour' where id = dossier;
  update private.patient_onboarding_credentials set last_reissued_at = now() - interval '2 minutes',
    reissue_count = 3 where request_id = dossier;
  if public.cardio_rotate_patient_mail_code(assistant, dossier, third_code, recipient) then
    raise exception 'Reissue cap bypassed';
  end if;
  if not public.cardio_verify_patient_identity_for_email(
      recipient, dossier, reference, original, activation, second_code) then
    raise exception 'Valid code refused';
  end if;
  if public.cardio_verify_patient_identity_for_email(
      recipient, dossier, reference, original, activation, second_code) then
    raise exception 'Used code accepted';
  end if;
end;
$$;
rollback;
