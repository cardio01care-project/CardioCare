-- CardioCare-Test only. Existing medical CASCADE actions stay in place.
-- Rolling back the FK definitions does not recover rows already deleted.
-- Before restoring NOT NULL, resolve any NULLs created since application
-- using verified provenance. Never invent an actor. Otherwise rollback fails.
-- Rollback DDL (run together in one transaction):
-- begin;
-- alter table public.account_roles
--   drop constraint account_roles_user_id_fkey,
--   add constraint account_roles_user_id_fkey
--     foreign key (user_id) references auth.users(id) on delete restrict;
--
-- alter table private.doctor_applications
--   drop constraint doctor_applications_user_id_fkey,
--   add constraint doctor_applications_user_id_fkey
--     foreign key (user_id) references auth.users(id) on delete restrict;
--
-- alter table private.pending_secretaries
--   drop constraint pending_secretaries_user_id_fkey,
--   add constraint pending_secretaries_user_id_fkey
--     foreign key (user_id) references auth.users(id) on delete no action;
--
-- alter table private.pending_secretaries
--   drop constraint pending_secretaries_requested_by_fkey,
--   alter column requested_by set not null,
--   add constraint pending_secretaries_requested_by_fkey
--     foreign key (requested_by) references auth.users(id) on delete no action;
--
-- alter table private.doctor_secretaries
--   drop constraint doctor_secretaries_secretary_id_fkey,
--   add constraint doctor_secretaries_secretary_id_fkey
--     foreign key (secretary_id) references public.account_roles(user_id) on delete no action;
--
-- alter table private.doctor_secretaries
--   drop constraint doctor_secretaries_doctor_id_fkey,
--   add constraint doctor_secretaries_doctor_id_fkey
--     foreign key (doctor_id) references public.account_roles(user_id) on delete no action;
--
-- alter table private.doctor_patients
--   drop constraint doctor_patients_patient_id_fkey,
--   add constraint doctor_patients_patient_id_fkey
--     foreign key (patient_id) references public.account_roles(user_id) on delete no action;
--
-- alter table private.doctor_patients
--   drop constraint doctor_patients_doctor_id_fkey,
--   add constraint doctor_patients_doctor_id_fkey
--     foreign key (doctor_id) references public.account_roles(user_id) on delete no action;
--
-- alter table private.doctor_patients
--   drop constraint doctor_patients_approved_by_fkey,
--   alter column approved_by set not null,
--   add constraint doctor_patients_approved_by_fkey
--     foreign key (approved_by) references public.account_roles(user_id) on delete no action;
--
-- alter table private.patient_onboarding
--   drop constraint patient_onboarding_patient_id_fkey,
--   add constraint patient_onboarding_patient_id_fkey
--     foreign key (patient_id) references public.account_roles(user_id) on delete no action;
--
-- alter table private.patient_onboarding
--   drop constraint patient_onboarding_doctor_id_fkey,
--   add constraint patient_onboarding_doctor_id_fkey
--     foreign key (doctor_id) references public.account_roles(user_id) on delete no action;
--
-- alter table private.patient_onboarding
--   drop constraint patient_onboarding_created_by_fkey,
--   add constraint patient_onboarding_created_by_fkey
--     foreign key (created_by) references public.account_roles(user_id) on delete no action;
--
-- alter table private.patient_onboarding
--   drop constraint patient_onboarding_approved_by_fkey,
--   add constraint patient_onboarding_approved_by_fkey
--     foreign key (approved_by) references public.account_roles(user_id) on delete no action;
--
-- alter table private.patient_onboarding_credentials
--   drop constraint patient_onboarding_credentials_request_id_fkey,
--   add constraint patient_onboarding_credentials_request_id_fkey
--     foreign key (request_id) references private.patient_onboarding(id) on delete no action;
--
-- alter table private.patient_creation_staging
--   drop constraint patient_creation_staging_secretary_id_fkey,
--   add constraint patient_creation_staging_secretary_id_fkey
--     foreign key (secretary_id) references public.account_roles(user_id) on delete no action;
-- commit;

-- Run atomically with the migration runner.
-- Dossiers require their original creator and doctor for authorization. A
-- dossier whose creator or doctor was deleted cannot proceed. Keep the
-- surviving patient's Auth account, medical rows and any independent links.

alter table public.account_roles
  drop constraint account_roles_user_id_fkey,
  add constraint account_roles_user_id_fkey
    foreign key (user_id) references auth.users(id) on delete cascade;

alter table private.doctor_applications
  drop constraint doctor_applications_user_id_fkey,
  add constraint doctor_applications_user_id_fkey
    foreign key (user_id) references auth.users(id) on delete cascade;

alter table private.pending_secretaries
  drop constraint pending_secretaries_user_id_fkey,
  add constraint pending_secretaries_user_id_fkey
    foreign key (user_id) references auth.users(id) on delete cascade;

alter table private.pending_secretaries
  drop constraint pending_secretaries_requested_by_fkey,
  alter column requested_by drop not null,
  add constraint pending_secretaries_requested_by_fkey
    foreign key (requested_by) references auth.users(id) on delete set null;

alter table private.doctor_secretaries
  drop constraint doctor_secretaries_secretary_id_fkey,
  add constraint doctor_secretaries_secretary_id_fkey
    foreign key (secretary_id) references public.account_roles(user_id) on delete cascade;

alter table private.doctor_secretaries
  drop constraint doctor_secretaries_doctor_id_fkey,
  add constraint doctor_secretaries_doctor_id_fkey
    foreign key (doctor_id) references public.account_roles(user_id) on delete cascade;

alter table private.doctor_patients
  drop constraint doctor_patients_patient_id_fkey,
  add constraint doctor_patients_patient_id_fkey
    foreign key (patient_id) references public.account_roles(user_id) on delete cascade;

alter table private.doctor_patients
  drop constraint doctor_patients_doctor_id_fkey,
  add constraint doctor_patients_doctor_id_fkey
    foreign key (doctor_id) references public.account_roles(user_id) on delete cascade;

alter table private.doctor_patients
  drop constraint doctor_patients_approved_by_fkey,
  alter column approved_by drop not null,
  add constraint doctor_patients_approved_by_fkey
    foreign key (approved_by) references public.account_roles(user_id) on delete set null;

alter table private.patient_onboarding
  drop constraint patient_onboarding_patient_id_fkey,
  add constraint patient_onboarding_patient_id_fkey
    foreign key (patient_id) references public.account_roles(user_id) on delete cascade;

alter table private.patient_onboarding
  drop constraint patient_onboarding_doctor_id_fkey,
  add constraint patient_onboarding_doctor_id_fkey
    foreign key (doctor_id) references public.account_roles(user_id) on delete cascade;

alter table private.patient_onboarding
  drop constraint patient_onboarding_created_by_fkey,
  add constraint patient_onboarding_created_by_fkey
    foreign key (created_by) references public.account_roles(user_id) on delete cascade;

alter table private.patient_onboarding
  drop constraint patient_onboarding_approved_by_fkey,
  add constraint patient_onboarding_approved_by_fkey
    foreign key (approved_by) references public.account_roles(user_id) on delete set null;

alter table private.patient_onboarding_credentials
  drop constraint patient_onboarding_credentials_request_id_fkey,
  add constraint patient_onboarding_credentials_request_id_fkey
    foreign key (request_id) references private.patient_onboarding(id) on delete cascade;

alter table private.patient_creation_staging
  drop constraint patient_creation_staging_secretary_id_fkey,
  add constraint patient_creation_staging_secretary_id_fkey
    foreign key (secretary_id) references public.account_roles(user_id) on delete cascade;

-- A live schema may have more foreign keys than the repository. Abort the
-- migration if a remaining restrictive edge can still block an Auth delete.
do $$
declare
  blockers text;
begin
  with recursive cascade_targets(relid) as (
    select 'auth.users'::regclass::oid
    union
    select f.conrelid
    from pg_catalog.pg_constraint f
    join cascade_targets p on p.relid = f.confrelid
    where f.contype = 'f' and f.confdeltype = 'c'
  )
  select pg_catalog.string_agg(
    pg_catalog.format('%s.%I', f.conrelid::regclass, f.conname), ', '
  ) into blockers
  from pg_catalog.pg_constraint f
  join cascade_targets p on p.relid = f.confrelid
  where f.contype = 'f' and f.confdeltype in ('a', 'r', 'd');

  if blockers is not null then
    raise exception 'Unexpected Auth deletion blockers: %', blockers;
  end if;
end;
$$;
