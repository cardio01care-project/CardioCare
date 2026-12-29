alter table private.patient_onboarding_credentials
    add column reissue_count integer not null default 0
        check (reissue_count between 0 and 3),
    add column last_reissued_at timestamptz;

-- Recherche du dossier autorise.
-- Accessible uniquement au backend.

create function public.cardio_patient_code_context(
    p_secretary_id uuid,
    p_patient_id uuid
)
returns uuid
language sql
security definer
set search_path = ''
as $$
    select p.id
    from private.patient_onboarding p
    join private.patient_onboarding_credentials c
        on c.request_id = p.id
    join private.doctor_secretaries ds
        on ds.secretary_id = p.created_by
        and ds.doctor_id = p.doctor_id
    join public.account_roles s
        on s.user_id = p.created_by
    join public.account_roles d
        on d.user_id = p.doctor_id
    join public.account_roles pr
        on pr.user_id = p.patient_id
    where p.patient_id = p_patient_id
        and p.created_by = p_secretary_id
        and p.identity_verified_at is null
        and p.approved_at is null
        and p.activated_at is null
        and c.verified_at is null
        and c.activation_digest is null
        and c.reissue_count < 3
        and ds.is_active
        and s.role = 'secretary'
        and s.is_active
        and d.role = 'doctor'
        and d.is_active
        and pr.role = 'patient'
        and not pr.is_active;
$$;

revoke all on function
    public.cardio_patient_code_context(uuid, uuid)
from public, anon, authenticated, service_role;

grant execute on function
    public.cardio_patient_code_context(uuid, uuid)
to service_role;


-- Rotation atomique du code temporaire.

create function public.cardio_reissue_patient_code(
    p_secretary_id uuid,
    p_request_id uuid,
    p_identity_digest text
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
    req private.patient_onboarding%rowtype;
    cred private.patient_onboarding_credentials%rowtype;
    issued_at timestamptz;
begin
    if p_secretary_id is null
        or p_request_id is null
        or p_identity_digest is null
        or p_identity_digest !~ '^[0-9a-f]{64}$'
    then
        return false;
    end if;

    select * into req
    from private.patient_onboarding
    where id = p_request_id
    for update;

    if not found
        or req.created_by <> p_secretary_id
        or req.identity_verified_at is not null
        or req.approved_at is not null
        or req.activated_at is not null
    then
        return false;
    end if;

    perform 1
    from private.doctor_secretaries ds
    join public.account_roles s
        on s.user_id = ds.secretary_id
    join public.account_roles d
        on d.user_id = ds.doctor_id
    join public.account_roles pr
        on pr.user_id = req.patient_id
    where ds.secretary_id = p_secretary_id
        and ds.doctor_id = req.doctor_id
        and ds.is_active
        and s.role = 'secretary'
        and s.is_active
        and d.role = 'doctor'
        and d.is_active
        and pr.role = 'patient'
        and not pr.is_active
    for update of ds, s, d, pr;

    if not found then
        return false;
    end if;

    select * into cred
    from private.patient_onboarding_credentials
    where request_id = req.id
    for update;

    if not found
        or cred.verified_at is not null
        or cred.activation_digest is not null
        or cred.reissue_count >= 3
    then
        return false;
    end if;

    issued_at := pg_catalog.clock_timestamp();

    if coalesce(
        cred.last_reissued_at,
        req.created_at
    ) + interval '60 seconds' > issued_at
    then
        return false;
    end if;

    if cred.identity_digest =
        pg_catalog.decode(p_identity_digest, 'hex')
    then
        return false;
    end if;

    update private.patient_onboarding_credentials
    set identity_digest =
            pg_catalog.decode(p_identity_digest, 'hex'),
        failed_attempts = 0,
        reissue_count = reissue_count + 1,
        last_reissued_at = issued_at
    where request_id = req.id;

    update private.patient_onboarding
    set expires_at = issued_at + interval '24 hours'
    where id = req.id;

    return true;
end;
$$;

revoke all on function
    public.cardio_reissue_patient_code(uuid, uuid, text)
from public, anon, authenticated, service_role;

grant execute on function
    public.cardio_reissue_patient_code(uuid, uuid, text)
to service_role;

notify pgrst, 'reload schema';