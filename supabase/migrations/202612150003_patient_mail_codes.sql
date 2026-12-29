alter table private.patient_creation_staging
  add column if not exists mail_code_digest bytea check (octet_length(mail_code_digest) = 32);
alter table private.patient_onboarding_credentials
  add column if not exists mail_code_digest bytea check (octet_length(mail_code_digest) = 32);

create or replace function public.cardio_stage_patient_mail_creation(
  p_request_id uuid, p_secretary_id uuid, p_email text,
  p_identity_digest text, p_identity_reference_digest text, p_code_digest text
) returns uuid language plpgsql security definer set search_path = ''
as $$
declare staged_id uuid;
begin
  if p_code_digest is null or p_code_digest !~ '^[0-9a-f]{64}$' then
    raise exception 'Creation refusee' using errcode = '42501';
  end if;
  staged_id := public.cardio_stage_patient_creation(
    p_request_id, p_secretary_id, p_email, p_identity_digest, p_identity_reference_digest
  );
  update private.patient_creation_staging
  set mail_code_digest = pg_catalog.decode(p_code_digest, 'hex')
  where request_id = staged_id;
  return staged_id;
end;
$$;

CREATE OR REPLACE FUNCTION private.cardio_finish_patient_creation()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    marker text;
    request_uuid uuid;
    staged private.patient_creation_staging%rowtype;
BEGIN

    marker := new.raw_app_meta_data
        ->> 'cardiocare_patient_request';

    IF marker IS NULL THEN
        RETURN new;
    END IF;

    request_uuid := marker::uuid;

    IF EXISTS (
        SELECT 1
        FROM private.patient_onboarding
        WHERE id = request_uuid
          AND patient_id = new.id
    ) THEN
        RETURN new;
    END IF;

    SELECT * INTO staged
    FROM private.patient_creation_staging
    WHERE request_id = request_uuid
    FOR UPDATE;

    IF NOT FOUND
       OR staged.expires_at <= pg_catalog.clock_timestamp()
       OR new.email IS NULL
       OR lower(trim(new.email)) <> staged.email
       OR staged.identity_reference_digest IS NULL
    THEN
        RAISE EXCEPTION 'Creation patient refusee'
            USING errcode = '42501';
    END IF;

    PERFORM public.cardio_prepare_patient_onboarding(
        staged.request_id,
        new.id,
        staged.secretary_id,
        staged.identity_digest,
        staged.identity_reference_digest
    );

    IF staged.mail_code_digest IS NOT NULL THEN
        UPDATE private.patient_onboarding_credentials
        SET mail_code_digest = staged.mail_code_digest
        WHERE request_id = request_uuid;
    END IF;

    DELETE FROM private.patient_creation_staging
    WHERE request_id = request_uuid;

    RETURN new;
END;
$$;

CREATE OR REPLACE FUNCTION public.cardio_rotate_patient_mail_code(
    p_secretary_id uuid,
    p_request_id uuid,
    p_code_digest text,
    p_email text
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    req private.patient_onboarding%rowtype;
    cred private.patient_onboarding_credentials%rowtype;
    issued_at timestamptz;
BEGIN

    IF p_secretary_id IS NULL
       OR p_request_id IS NULL
       OR p_email IS NULL
       OR p_code_digest IS NULL
       OR p_code_digest !~ '^[0-9a-f]{64}$'
    THEN
        RETURN false;
    END IF;

    PERFORM u.id
    FROM auth.users u
    JOIN private.patient_onboarding o ON o.patient_id = u.id
    WHERE o.id = p_request_id
      AND pg_catalog.lower(pg_catalog.btrim(u.email)) = p_email
    FOR SHARE OF u;
    IF NOT FOUND THEN
        RETURN false;
    END IF;

    SELECT * INTO req
    FROM private.patient_onboarding
    WHERE id = p_request_id
    FOR UPDATE;

    IF NOT FOUND
       OR req.created_by <> p_secretary_id
       OR req.identity_verified_at IS NOT NULL
       OR req.approved_at IS NOT NULL
       OR req.activated_at IS NOT NULL
    THEN
        RETURN false;
    END IF;

    PERFORM 1
    FROM private.doctor_secretaries ds
    JOIN public.account_roles s
        ON s.user_id = ds.secretary_id
    JOIN public.account_roles d
        ON d.user_id = ds.doctor_id
    JOIN public.account_roles pr
        ON pr.user_id = req.patient_id
    WHERE ds.secretary_id = p_secretary_id
        AND ds.doctor_id = req.doctor_id
        AND ds.is_active
        AND s.role = 'secretary'
        AND s.is_active
        AND d.role = 'doctor'
        AND d.is_active
        AND pr.role = 'patient'
        AND NOT pr.is_active
    FOR UPDATE OF ds, s, d, pr;

    IF NOT FOUND THEN
        RETURN false;
    END IF;

    -- Lock credentials before comparing the reference.

    SELECT * INTO cred
    FROM private.patient_onboarding_credentials
    WHERE request_id = req.id
    FOR UPDATE;

    IF NOT FOUND THEN
        RETURN false;
    END IF;

    -- Give recovery guidance only after checking the dossier owner and roles.
    IF cred.identity_reference_digest IS NULL THEN
        RAISE EXCEPTION USING ERRCODE = 'P4101',
            MESSAGE = 'legacy_patient_identity_reference_missing';
    END IF;

    IF cred.verified_at IS NOT NULL
       OR cred.activation_digest IS NOT NULL
       OR cred.reissue_count >= 3
    THEN
        RETURN false;
    END IF;

    issued_at := pg_catalog.clock_timestamp();

    IF coalesce(
        cred.last_reissued_at,
        req.created_at
    ) + interval '60 seconds' > issued_at
    THEN
        RETURN false;
    END IF;

    IF cred.mail_code_digest =
       pg_catalog.decode(p_code_digest, 'hex')
    THEN
        RETURN false;
    END IF;

    -- Update the code digest only.
    -- The immutable identity reference is NEVER updated.

    UPDATE private.patient_onboarding_credentials
    SET mail_code_digest =
            pg_catalog.decode(p_code_digest, 'hex'),
        failed_attempts = 0,
        reissue_count = reissue_count + 1,
        last_reissued_at = issued_at
    WHERE request_id = req.id;

    UPDATE private.patient_onboarding
    SET expires_at = issued_at + interval '24 hours'
    WHERE id = req.id;

    RETURN true;
END;
$$;

create or replace function public.cardio_verify_patient_identity(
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

  if not found or credential.mail_code_digest is not null or credential.failed_attempts >= 5 then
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

create or replace function private.cardio_verify_patient_mail_code(
  p_request_id uuid,
  p_code_digest text,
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
     or p_code_digest is null
     or p_activation_digest is null
     or p_code_digest !~ '^[0-9a-f]{64}$'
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

  if not found or credential.mail_code_digest is null
     or credential.verified_at is not null or credential.failed_attempts >= 5 then
    return false;
  end if;

  if credential.mail_code_digest <>
     pg_catalog.decode(p_code_digest, 'hex')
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

create or replace function public.cardio_verify_patient_identity_for_email(
  p_email text, p_request_id uuid, p_identity_reference_digest text,
  p_identity_digest text, p_activation_digest text, p_code_digest text
) returns boolean
language plpgsql security definer set search_path = ''
as $$
declare
  credentials private.patient_onboarding_credentials%rowtype;
begin
  if p_request_id is null or p_identity_digest is null
     or p_identity_reference_digest is null or p_activation_digest is null
     or p_identity_digest !~ '^[0-9a-f]{64}$'
     or p_identity_reference_digest !~ '^[0-9a-f]{64}$'
     or p_activation_digest !~ '^[0-9a-f]{64}$' then
    return false;
  end if;

  perform u.id
  from auth.users u
  join private.patient_onboarding o on o.patient_id = u.id
  where o.id = p_request_id
    and pg_catalog.lower(pg_catalog.btrim(u.email)) = p_email
  for share of u;
  if not found then return false; end if;

  perform id from private.patient_onboarding
  where id = p_request_id for update;
  if not found
     or public.cardio_resolve_patient_onboarding(p_email, null)
        is distinct from p_request_id then
    return false;
  end if;

  select * into credentials from private.patient_onboarding_credentials
  where request_id = p_request_id for update;
  if not found then return false; end if;

  -- Only verified knowledge of the original identity can consume a dossier attempt.
  -- On legacy dossiers, the existing full digest is the sole proof available.
  if credentials.identity_reference_digest is null then
    if credentials.identity_digest <> pg_catalog.decode(p_identity_digest, 'hex')
    then return false; end if;
  elsif credentials.identity_reference_digest <>
        pg_catalog.decode(p_identity_reference_digest, 'hex') then
    return false;
  end if;

  if credentials.mail_code_digest is not null then
    return private.cardio_verify_patient_mail_code(p_request_id, p_code_digest, p_activation_digest);
  end if;

  return public.cardio_verify_patient_identity(
    p_request_id, p_identity_digest, p_activation_digest
  );
end;
$$;

revoke all on function private.cardio_verify_patient_mail_code(uuid,text,text)
  from public, anon, authenticated, service_role;
revoke all on function
  public.cardio_stage_patient_mail_creation(uuid,uuid,text,text,text,text),
  public.cardio_rotate_patient_mail_code(uuid,uuid,text,text),
  public.cardio_verify_patient_identity_for_email(text,uuid,text,text,text,text)
  from public, anon, authenticated, service_role;
grant execute on function
  public.cardio_stage_patient_mail_creation(uuid,uuid,text,text,text,text),
  public.cardio_rotate_patient_mail_code(uuid,uuid,text,text),
  public.cardio_verify_patient_identity_for_email(text,uuid,text,text,text,text)
  to service_role;

notify pgrst, 'reload schema';
