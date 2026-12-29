-- Disposable local database only. Synthetic fixtures, rolled back on success.
begin;
insert into auth.users(id, raw_user_meta_data)
select ('10000000-0000-4000-8000-00000000000'||i)::uuid,
       jsonb_build_object('name','Fixture '||i)
from generate_series(1,5) i;
insert into public.account_roles(user_id,role,is_active)
select ('10000000-0000-4000-8000-00000000000'||i)::uuid,
       case when i < 3 then 'doctor' when i=5 then 'secretary' else 'patient' end,true
from generate_series(1,5) i;
insert into private.doctor_patients(patient_id,doctor_id,approved_by,is_active)
select ('10000000-0000-4000-8000-00000000000'||(i+2))::uuid,
       ('10000000-0000-4000-8000-00000000000'||i)::uuid,
       '10000000-0000-4000-8000-000000000005',true from generate_series(1,2) i;
insert into public.measurements(id,patient_id,bpm,measured_at,simulated)
select gen_random_uuid(),patient_id,72,now(),true from private.doctor_patients
where patient_id::text like '10000000-0000-4000-8000-00000000000%';
insert into public.alerts(id,patient_id,type,severity,occurred_at,simulated)
select gen_random_uuid(),patient_id,'sos','attention',now(),true from private.doctor_patients
where patient_id::text like '10000000-0000-4000-8000-00000000000%';
set local role authenticated;
do $$
declare i int; expected int; subject text; other_id uuid;
begin
  if has_function_privilege('anon','public.cardio_doctor_patients()','execute')
    or has_function_privilege('anon','public.cardio_my_doctor()','execute')
    or has_column_privilege('public.alerts','status','insert,update')
    or has_column_privilege('public.alerts','note','insert,update') then
    raise exception 'excess privileges';
  end if;
  for i in 1..5 loop
    subject := '10000000-0000-4000-8000-00000000000'||i;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',subject)::text,true);
    if auth.uid() is distinct from subject::uuid then raise exception 'wrong identity'; end if;
    expected := case when i=5 then 0 else 1 end;
    other_id := ('10000000-0000-4000-8000-00000000000'||(4-mod(i,2)))::uuid;
    if (select count(*) from public.measurements) <> expected
       or (select count(*) from public.alerts) <> expected
       or exists(select from public.measurements where patient_id <> other_id)
       or exists(select from public.alerts where patient_id <> other_id)
       or jsonb_array_length(public.cardio_doctor_patients()) <> (case when i<3 then 1 else 0 end)
       or (i<3 and (public.cardio_doctor_patients()->0->>'patient_id')::uuid is distinct from other_id)
       or jsonb_array_length(public.cardio_my_doctor()) <> (case when i in (3,4) then 1 else 0 end)
       or (i in (3,4) and public.cardio_my_doctor()->0->>'name' is distinct from 'Fixture '||(i-2))
       then raise exception 'isolation failure for %',i; end if;
  end loop;
end $$;
reset role;
update private.doctor_patients set is_active=false where doctor_id='10000000-0000-4000-8000-000000000001';
set local role authenticated;
select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-8000-000000000001"}',true);
do $$ begin
  if public.cardio_doctor_patients() <> '[]'::jsonb or exists(select from public.measurements)
    or exists(select from public.alerts) then raise exception 'revocation failed'; end if;
end $$;
rollback;
