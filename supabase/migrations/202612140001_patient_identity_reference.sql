
-- =====================================================
-- CardioCare
-- Migration: 202612140001
-- Immutable patient identity reference
-- =====================================================

-- 1. Add immutable reference columns.

ALTER TABLE private.patient_creation_staging
ADD COLUMN identity_reference_digest text
CHECK (
    identity_reference_digest ~ '^[0-9a-f]{64}$'
);

ALTER TABLE private.patient_onboarding_credentials
ADD COLUMN identity_reference_digest bytea
CHECK (
    identity_reference_digest IS NULL
    OR octet_length(identity_reference_digest) = 32
);


-- 2. Drop old RPC signatures.

DROP FUNCTION public.cardio_stage_patient_creation(
    uuid, uuid, text, text
);

DROP FUNCTION public.cardio_prepare_patient_onboarding(
    uuid, uuid, uuid, text
);

DROP FUNCTION public.cardio_reissue_patient_code(
    uuid, uuid, text
);


-- 3. New preparation RPC.

CREATE FUNCTION public.cardio_prepare_patient_onboarding(
    p_request_id uuid,
    p_patient_id uuid,
    p_secretary_id uuid,
    p_identity_digest text,
    p_identity_reference_digest text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    target_doctor uuid;
BEGIN
    IF p_request_id IS NULL
       OR p_patient_id IS NULL
       OR p_secretary_id IS NULL
       OR p_identity_digest IS NULL
       OR p_identity_digest !~ '^[0-9a-f]{64}$'
       OR p_identity_reference_digest IS NULL
       OR p_identity_reference_digest !~ '^[0-9a-f]{64}$'
    THEN
        RAISE EXCEPTION 'Creation refusee'
            USING errcode = '42501';
    END IF;

    SELECT ds.doctor_id INTO target_doctor
    FROM private.doctor_secretaries ds
    JOIN public.account_roles s
        ON s.user_id = ds.secretary_id
    JOIN public.account_roles d
        ON d.user_id = ds.doctor_id
    WHERE ds.secretary_id = p_secretary_id
        AND ds.is_active
        AND s.role = 'secretary'
        AND s.is_active
        AND d.role = 'doctor'
        AND d.is_active
    FOR UPDATE OF ds, s, d;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Creation refusee'
            USING errcode = '42501';
    END IF;

    INSERT INTO public.account_roles (
        user_id, role, is_active
    )
    VALUES (
        p_patient_id, 'patient', false
    );

    INSERT INTO private.patient_onboarding (
        id, patient_id, doctor_id, created_by
    )
    VALUES (
        p_request_id,
        p_patient_id,
        target_doctor,
        p_secretary_id
    );

    INSERT INTO private.patient_onboarding_credentials (
        request_id,
        identity_digest,
        identity_reference_digest
    )
    VALUES (
        p_request_id,
        pg_catalog.decode(p_identity_digest, 'hex'),
        pg_catalog.decode(p_identity_reference_digest, 'hex')
    );

    RETURN p_request_id;
END;
$$;

REVOKE ALL ON FUNCTION
public.cardio_prepare_patient_onboarding(
    uuid, uuid, uuid, text, text
)
FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION
public.cardio_prepare_patient_onboarding(
    uuid, uuid, uuid, text, text
)
TO service_role;


-- 4. New staging RPC.

CREATE FUNCTION public.cardio_stage_patient_creation(
    p_request_id uuid,
    p_secretary_id uuid,
    p_email text,
    p_identity_digest text,
    p_identity_reference_digest text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN

    IF p_request_id IS NULL
       OR p_secretary_id IS NULL
       OR p_email IS NULL
       OR length(p_email) > 254
       OR position('@' IN p_email) < 2
       OR p_identity_digest IS NULL
       OR p_identity_digest !~ '^[0-9a-f]{64}$'
       OR p_identity_reference_digest IS NULL
       OR p_identity_reference_digest !~ '^[0-9a-f]{64}$'
    THEN
        RAISE EXCEPTION 'Creation refusee'
            USING errcode = '42501';
    END IF;

    PERFORM 1
    FROM private.doctor_secretaries ds
    JOIN public.account_roles s
        ON s.user_id = ds.secretary_id
    JOIN public.account_roles d
        ON d.user_id = ds.doctor_id
    WHERE ds.secretary_id = p_secretary_id
        AND ds.is_active
        AND s.role = 'secretary'
        AND s.is_active
        AND d.role = 'doctor'
        AND d.is_active
    FOR UPDATE OF ds, s, d;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Creation refusee'
            USING errcode = '42501';
    END IF;

    INSERT INTO private.patient_creation_staging (
        request_id,
        secretary_id,
        email,
        identity_digest,
        identity_reference_digest
    )
    VALUES (
        p_request_id,
        p_secretary_id,
        lower(trim(p_email)),
        p_identity_digest,
        p_identity_reference_digest
    );

    RETURN p_request_id;
END;
$$;

REVOKE ALL ON FUNCTION
public.cardio_stage_patient_creation(
    uuid, uuid, text, text, text
)
FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION
public.cardio_stage_patient_creation(
    uuid, uuid, text, text, text
)
TO service_role;


-- 5. Update the existing Auth trigger function.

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

    DELETE FROM private.patient_creation_staging
    WHERE request_id = request_uuid;

    RETURN new;
END;
$$;

REVOKE ALL ON FUNCTION
private.cardio_finish_patient_creation()
FROM PUBLIC, anon, authenticated, service_role;


-- 6. New secure patient-code reissue RPC.

CREATE FUNCTION public.cardio_reissue_patient_code(
    p_secretary_id uuid,
    p_request_id uuid,
    p_identity_digest text,
    p_identity_reference_digest text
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
       OR p_identity_digest IS NULL
       OR p_identity_digest !~ '^[0-9a-f]{64}$'
       OR p_identity_reference_digest IS NULL
       OR p_identity_reference_digest !~ '^[0-9a-f]{64}$'
    THEN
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

    -- NULL or different reference: generic refusal.

    IF cred.identity_reference_digest IS NULL
       OR cred.identity_reference_digest <>
          pg_catalog.decode(
              p_identity_reference_digest,
              'hex'
          )
    THEN
        RETURN false;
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

    IF cred.identity_digest =
       pg_catalog.decode(p_identity_digest, 'hex')
    THEN
        RETURN false;
    END IF;

    -- Update the code digest only.
    -- The immutable identity reference is NEVER updated.

    UPDATE private.patient_onboarding_credentials
    SET identity_digest =
            pg_catalog.decode(p_identity_digest, 'hex'),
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

REVOKE ALL ON FUNCTION
public.cardio_reissue_patient_code(
    uuid, uuid, text, text
)
FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION
public.cardio_reissue_patient_code(
    uuid, uuid, text, text
)
TO service_role;


NOTIFY pgrst, 'reload schema';
