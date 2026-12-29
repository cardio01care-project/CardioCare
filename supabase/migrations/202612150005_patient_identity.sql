create table if not exists private.patient_identity (
  patient_id uuid primary key references public.account_roles(user_id) on delete cascade,
  cin_encrypted text not null,
  cin_hash text unique not null check (cin_hash ~ '^[0-9a-f]{64}$'),
  created_by uuid not null,
  created_at timestamptz not null default pg_catalog.now(),
  verified_at timestamptz,
  verified_by uuid,
  check ((verified_at is null) = (verified_by is null))
);

create table if not exists private.patient_identity_audit (
  id uuid primary key default gen_random_uuid(),
  patient_id uuid not null,
  actor_id uuid not null,
  action text not null check (action in ('create', 'view', 'verify')),
  created_at timestamptz not null default pg_catalog.now()
);

create table if not exists private.patient_identity_staging (
  request_id uuid primary key references private.patient_creation_staging(request_id) on delete cascade,
  cin_encrypted text not null check (cin_encrypted ~ '^v1:[0-9a-f]{24}:[0-9a-f]{44,48}$'),
  cin_hash text unique not null check (cin_hash ~ '^[0-9a-f]{64}$')
);

alter table private.patient_identity enable row level security;
alter table private.patient_identity_audit enable row level security;
alter table private.patient_identity_staging enable row level security;
revoke all on private.patient_identity, private.patient_identity_audit,
  private.patient_identity_staging from public, anon, authenticated, service_role;

create or replace function public.cardio_stage_patient_otp_creation(
  p_request_id uuid, p_secretary_id uuid, p_email text,
  p_identity_digest text, p_identity_reference_digest text,
  p_cin_encrypted text, p_cin_hash text
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  staged_id uuid;
begin
  staged_id := public.cardio_stage_patient_creation(
    p_request_id, p_secretary_id, p_email, p_identity_digest,
    p_identity_reference_digest
  );
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_cin_hash, 0));
  delete from private.patient_identity_staging i
  using private.patient_creation_staging s
  where s.request_id = i.request_id and i.cin_hash = p_cin_hash
    and s.expires_at <= pg_catalog.clock_timestamp();
  if exists (select 1 from private.patient_identity where cin_hash = p_cin_hash)
     or exists (select 1 from private.patient_identity_staging where cin_hash = p_cin_hash) then
    raise exception 'CIN déjà réservé' using errcode = 'P4102';
  end if;
  insert into private.patient_identity_staging(request_id, cin_encrypted, cin_hash)
  values (staged_id, p_cin_encrypted, p_cin_hash);
  return staged_id;
end;
$$;

revoke all on function public.cardio_stage_patient_otp_creation(uuid, uuid, text, text, text, text, text)
from public, anon, authenticated, service_role;
grant execute on function public.cardio_stage_patient_otp_creation(uuid, uuid, text, text, text, text, text)
to service_role;

create or replace function private.cardio_finish_patient_identity()
returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  staged private.patient_identity_staging%rowtype;
begin
  if not exists (
    select 1 from auth.users u
    where u.id = new.patient_id
      and u.raw_app_meta_data ->> 'cardio_patient_activation_flow' = 'email-otp-v1'
  ) then
    return new;
  end if;

  select * into staged from private.patient_identity_staging
  where request_id = new.id for update;
  if not found then
    raise exception 'Identité patient indisponible' using errcode = '42501';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(staged.cin_hash, 0));
  insert into private.patient_identity(patient_id, cin_encrypted, cin_hash, created_by)
  values (new.patient_id, staged.cin_encrypted, staged.cin_hash, new.created_by);
  insert into private.patient_identity_audit(patient_id, actor_id, action)
  values (new.patient_id, new.created_by, 'create');
  return new;
end;
$$;

revoke all on function private.cardio_finish_patient_identity()
from public, anon, authenticated, service_role;
drop trigger if exists cardio_finish_patient_identity on private.patient_onboarding;
create trigger cardio_finish_patient_identity
after insert on private.patient_onboarding
for each row execute function private.cardio_finish_patient_identity();

create or replace function public.cardio_patient_account_activation_pending()
returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (
    select 1 from auth.users u
    join public.account_roles r on r.user_id = u.id
    join private.patient_onboarding p on p.patient_id = u.id
    join private.patient_identity i on i.patient_id = u.id
    where u.id = auth.uid()
      and u.email_confirmed_at is not null
      and (u.banned_until is null or u.banned_until <= pg_catalog.now())
      and u.raw_app_meta_data ->> 'cardio_patient_activation_flow' = 'email-otp-v1'
      and u.raw_app_meta_data ->> 'cardiocare_patient_request' = p.id::text
      and r.role = 'patient' and not r.is_active
      and p.account_activated_at is null
  );
$$;

revoke all on function public.cardio_patient_account_activation_pending()
from public, anon, authenticated, service_role;
grant execute on function public.cardio_patient_account_activation_pending() to authenticated;

create or replace function public.cardio_patient_medical_data_available()
returns boolean
language sql stable security definer set search_path = ''
as $$
  select not exists (
    select 1 from auth.users u
    join public.account_roles r on r.user_id = u.id and r.role = 'patient'
    where u.id = auth.uid()
      and u.raw_app_meta_data ->> 'cardio_patient_activation_flow' = 'email-otp-v1'
      and not exists (
        select 1 from private.doctor_patients l
        where l.patient_id = u.id and l.is_active
      )
  );
$$;

revoke all on function public.cardio_patient_medical_data_available()
from public, anon, authenticated, service_role;
grant execute on function public.cardio_patient_medical_data_available() to authenticated;

do $$
declare
  medical_table text;
begin
  foreach medical_table in array array['measurements', 'alerts', 'symptoms'] loop
    execute pg_catalog.format(
      'drop policy if exists cardio_patient_activation_link_guard on public.%I',
      medical_table
    );
    execute pg_catalog.format(
      'create policy cardio_patient_activation_link_guard on public.%I
       as restrictive for all to authenticated
       using ((select public.cardio_patient_medical_data_available()))
       with check ((select public.cardio_patient_medical_data_available()))',
      medical_table
    );
  end loop;
end;
$$;

notify pgrst, 'reload schema';
