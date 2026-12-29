create table private.patient_onboarding_credentials (
  request_id uuid primary key
    references private.patient_onboarding(id),

  identity_digest bytea not null
    check (octet_length(identity_digest) = 32),

  failed_attempts integer not null default 0
    check (failed_attempts between 0 and 5),

  activation_digest bytea
    check (
      activation_digest is null
      or octet_length(activation_digest) = 32
    ),

  verified_at timestamptz
);

alter table private.patient_onboarding_credentials
enable row level security;

revoke all on private.patient_onboarding_credentials
from public, anon, authenticated, service_role;

-- Preparation atomique du dossier.
-- Appel exclusivement depuis le serveur.

create function public.cardio_prepare_patient_onboarding(
  p_request_id uuid,
  p_patient_id uuid,
  p_secretary_id uuid,
  p_identity_digest text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  target_doctor uuid;
begin
  if p_request_id is null
     or p_patient_id is null
     or p_secretary_id is null
     or p_identity_digest is null
     or p_identity_digest !~ '^[0-9a-f]{64}$'
  then
    raise exception 'Creation refusee'
      using errcode = '42501';
  end if;

  select ds.doctor_id into target_doctor
  from private.doctor_secretaries ds
  join public.account_roles s
    on s.user_id = ds.secretary_id
  join public.account_roles d
    on d.user_id = ds.doctor_id
  where ds.secretary_id = p_secretary_id
    and ds.is_active
    and s.role = 'secretary'
    and s.is_active
    and d.role = 'doctor'
    and d.is_active
  for update of ds, s, d;

  if not found then
    raise exception 'Creation refusee'
      using errcode = '42501';
  end if;

  -- Ne jamais remplacer un compte deja attribue.
  insert into public.account_roles (
    user_id, role, is_active
  )
  values (
    p_patient_id, 'patient', false
  );

  insert into private.patient_onboarding (
    id, patient_id, doctor_id, created_by
  )
  values (
    p_request_id,
    p_patient_id,
    target_doctor,
    p_secretary_id
  );

  insert into private.patient_onboarding_credentials (
    request_id, identity_digest
  )
  values (
    p_request_id,
    pg_catalog.decode(p_identity_digest, 'hex')
  );

  return p_request_id;
end;
$$;

revoke all on function
  public.cardio_prepare_patient_onboarding(
    uuid, uuid, uuid, text
  )
from public, anon, authenticated, service_role;

grant execute on function
  public.cardio_prepare_patient_onboarding(
    uuid, uuid, uuid, text
  )
to service_role;

-- Verification de l'empreinte d'identite.

create function public.cardio_verify_patient_identity(
  p_request_id uuid,
  p_identity_digest text,
  p_activation_digest text
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  req private.patient_onboarding%rowtype;
  credential private.patient_onboarding_credentials%rowtype;
  verified_time timestamptz;
begin

  if p_request_id is null
     or p_identity_digest is null
     or p_activation_digest is null
     or p_identity_digest !~ '^[0-9a-f]{64}$'
     or p_activation_digest !~ '^[0-9a-f]{64}$'
  then
    return false;
  end if;

  select * into req
  from private.patient_onboarding
  where id = p_request_id
  for update;

  if not found
     or req.activated_at is not null
     or req.expires_at <= pg_catalog.clock_timestamp()
  then
    return false;
  end if;

  if not exists (
    select 1
    from public.account_roles
    where user_id = req.patient_id
      and role = 'patient'
      and not is_active
  ) then
    return false;
  end if;

  if not exists (
    select 1
    from private.doctor_secretaries ds
    join public.account_roles s
      on s.user_id = ds.secretary_id
    join public.account_roles d
      on d.user_id = ds.doctor_id
    where ds.secretary_id = req.created_by
      and ds.doctor_id = req.doctor_id
      and ds.is_active
      and s.role = 'secretary'
      and s.is_active
      and d.role = 'doctor'
      and d.is_active
  ) then
    return false;
  end if;

  select * into credential
  from private.patient_onboarding_credentials
  where request_id = p_request_id
  for update;

  if not found or credential.failed_attempts >= 5 then
    return false;
  end if;

  if credential.identity_digest <>
     pg_catalog.decode(p_identity_digest, 'hex')
  then
    update private.patient_onboarding_credentials
    set failed_attempts = failed_attempts + 1
    where request_id = p_request_id;

    -- Pas d'exception : conserver la tentative echouee.
    return false;
  end if;

  verified_time := pg_catalog.clock_timestamp();

  update private.patient_onboarding_credentials
  set verified_at = verified_time,
      activation_digest =
        pg_catalog.decode(p_activation_digest, 'hex')
  where request_id = p_request_id;

  update private.patient_onboarding
  set identity_verified_at =
    coalesce(identity_verified_at, verified_time)
  where id = p_request_id;

  return true;
end;
$$;

revoke all on function
  public.cardio_verify_patient_identity(uuid,text,text)
from public, anon, authenticated, service_role;

grant execute on function
  public.cardio_verify_patient_identity(uuid,text,text)
to service_role;

notify pgrst, 'reload schema';