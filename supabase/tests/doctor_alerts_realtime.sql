-- Synthetic users in a disposable local Supabase database.
begin;
do $$
begin
  if not exists (
    select 1 from pg_catalog.pg_publication_tables t
    join pg_catalog.pg_publication p on p.pubname = t.pubname
    where p.pubname = 'supabase_realtime' and t.schemaname = 'public'
      and t.tablename = 'alerts' and p.pubinsert and p.pubupdate
  ) then
    raise exception 'public.alerts must publish INSERT and UPDATE';
  end if;
end;
$$;

insert into auth.users (id, raw_user_meta_data)
select ('61000000-0000-4000-8000-00000000000' || i)::uuid, '{}'::jsonb
from generate_series(1, 5) i;
insert into public.account_roles (user_id, role, is_active)
select ('61000000-0000-4000-8000-00000000000' || i)::uuid,
       case when i <= 2 then 'doctor' when i = 5 then 'secretary' else 'patient' end, true
from generate_series(1, 5) i;
insert into private.doctor_patients (doctor_id, patient_id, approved_by, is_active)
select ('61000000-0000-4000-8000-00000000000' || i)::uuid,
       ('61000000-0000-4000-8000-00000000000' || (i+2))::uuid,
       '61000000-0000-4000-8000-000000000005', true
from generate_series(1, 2) i;
insert into public.alerts (id, patient_id, type, severity, occurred_at, simulated)
select gen_random_uuid(), ('61000000-0000-4000-8000-00000000000' || i)::uuid,
       'sos', 'critical', now(), true
from generate_series(3, 4) i;

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"61000000-0000-4000-8000-000000000001"}', true);
do $$
begin
  if (select count(*) from public.alerts) <> 1 or not exists (
    select 1 from public.alerts where patient_id = '61000000-0000-4000-8000-000000000003'
  ) then
    raise exception 'The doctor must see only the alert of their own linked patient';
  end if;
end;
$$;
reset role;
update private.doctor_patients set is_active = false
where doctor_id = '61000000-0000-4000-8000-000000000001';
set local role authenticated;
do $$
begin
  if exists (select 1 from public.alerts) then
    raise exception 'The doctor must lose access after revocation';
  end if;
end;
$$;
rollback;
