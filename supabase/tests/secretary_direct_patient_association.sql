-- Disposable test schema with migration 202612150008 applied.
begin;

insert into auth.users(id, email_confirmed_at)
select ('ee150008-0000-4000-8000-' || lpad(i::text, 12, '0'))::uuid, now()
from generate_series(1, 5) i;

insert into public.account_roles(user_id, role, is_active)
select ('ee150008-0000-4000-8000-' || lpad(i::text, 12, '0'))::uuid,
       case when i = 1 then 'doctor' when i in (2, 3) then 'secretary' else 'patient' end,
       true
from generate_series(1, 5) i;

insert into private.doctor_secretaries(secretary_id, doctor_id, is_active)
values ('ee150008-0000-4000-8000-000000000002', 'ee150008-0000-4000-8000-000000000001', true),
       ('ee150008-0000-4000-8000-000000000003', 'ee150008-0000-4000-8000-000000000001', true);

insert into private.patient_onboarding(id, patient_id, doctor_id, created_by, account_activated_at)
values ('ee150008-0001-4000-8000-000000000004', 'ee150008-0000-4000-8000-000000000004',
        'ee150008-0000-4000-8000-000000000001', 'ee150008-0000-4000-8000-000000000002', now()),
       ('ee150008-0001-4000-8000-000000000005', 'ee150008-0000-4000-8000-000000000005',
        'ee150008-0000-4000-8000-000000000001', 'ee150008-0000-4000-8000-000000000002', null);

set local role authenticated;
do $$
declare
  creator constant uuid := 'ee150008-0000-4000-8000-000000000002';
  other_assistant constant uuid := 'ee150008-0000-4000-8000-000000000003';
  patient constant uuid := 'ee150008-0000-4000-8000-000000000004';
  inactive_dossier constant uuid := 'ee150008-0000-4000-8000-000000000005';
  captured record;
begin
  for captured in
    select * from (values
      (other_assistant, patient, true),
      (patient, patient, true),
      (creator, patient, false),
      (creator, inactive_dossier, true)
    ) as scenario(actor, target, consent)
  loop
    perform set_config('request.jwt.claims', jsonb_build_object('sub', captured.actor)::text, true);
    begin
      perform public.cardio_secretary_request_patient_association(captured.target, captured.consent);
      raise exception 'FAIL: unexpected permission';
    exception when insufficient_privilege then
      null;
    end;
  end loop;

  perform set_config('request.jwt.claims', jsonb_build_object('sub', creator)::text, true);
  perform public.cardio_secretary_request_patient_association(patient, true);
  perform public.cardio_secretary_request_patient_association(patient, true);
  begin
    perform public.cardio_approve_patient_association(patient);
    raise exception 'FAIL: approved without identity verification';
  exception when insufficient_privilege then
    null;
  end;
end;
$$;

reset role;
do $$
begin
  if not exists (
    select 1 from private.patient_onboarding o
    where o.id = 'ee150008-0001-4000-8000-000000000004'
      and o.association_requested_at is not null and o.approved_at is null
  ) or exists (
    select 1 from private.doctor_patients l
    where l.patient_id = 'ee150008-0000-4000-8000-000000000004'
  ) then
    raise exception 'FAIL: expected one pending request and no active link';
  end if;
  raise notice 'PASS: owner, consent, activation, retry and identity approval fence';
end;
$$;
rollback;
