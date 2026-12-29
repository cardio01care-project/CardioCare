CREATE FUNCTION public.cardio_patient_activation_progress(
    p_request_id uuid,
    p_email text,
    p_activation_digest text
)
RETURNS text
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
    SELECT COALESCE((
        SELECT CASE

            WHEN o.approved_at IS NULL
                THEN 'pending_approval'

            WHEN dp.patient_id IS NULL
                OR dp.is_active
                OR dp.approved_by IS DISTINCT FROM o.approved_by
                THEN 'unavailable'

            WHEN u.email_confirmed_at IS NULL
                THEN 'email_required'

            WHEN o.password_set_at IS NULL
                OR o.password_set_at < o.approved_at
                THEN 'password_required'

            ELSE 'ready'

        END

        FROM private.patient_onboarding o

        JOIN private.patient_onboarding_credentials c
            ON c.request_id = o.id

        JOIN auth.users u
            ON u.id = o.patient_id

        JOIN public.account_roles p
            ON p.user_id = o.patient_id

        JOIN public.account_roles d
            ON d.user_id = o.doctor_id

        JOIN public.account_roles s
            ON s.user_id = o.created_by

        JOIN private.doctor_secretaries ds
            ON ds.doctor_id = o.doctor_id
            AND ds.secretary_id = o.created_by

        LEFT JOIN private.doctor_patients dp
            ON dp.patient_id = o.patient_id
            AND dp.doctor_id = o.doctor_id

        WHERE o.id = p_request_id

          AND lower(u.email) = lower(trim(p_email))

          AND o.identity_verified_at IS NOT NULL
          AND o.activated_at IS NULL
          AND o.expires_at > statement_timestamp()

          AND c.verified_at IS NOT NULL
          AND c.failed_attempts < 5

          AND c.activation_digest = CASE
              WHEN p_activation_digest ~ '^[0-9a-f]{64}$'
              THEN pg_catalog.decode(p_activation_digest, 'hex')
              ELSE NULL
          END

          AND u.raw_app_meta_data
              ->> 'cardiocare_patient_request' = o.id::text

          AND (
              u.banned_until IS NULL
              OR u.banned_until <= statement_timestamp()
          )

          AND p.role = 'patient'
          AND NOT p.is_active

          AND d.role = 'doctor'
          AND d.is_active

          AND s.role = 'secretary'
          AND s.is_active

          AND ds.is_active

          AND (
              o.approved_at IS NULL
              OR o.approved_by = o.created_by
          )

    ), 'unavailable');
$$;

REVOKE ALL ON FUNCTION
    public.cardio_patient_activation_progress(uuid,text,text)
FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION
    public.cardio_patient_activation_progress(uuid,text,text)
TO service_role;

NOTIFY pgrst, 'reload schema';