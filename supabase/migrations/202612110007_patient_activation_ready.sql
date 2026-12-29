create function public.cardio_activation_ready(
  p_request_id uuid,
  p_patient_id uuid,
  p_activation_digest text
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select case
    when p_activation_digest is null
      or p_activation_digest !~ '^[0-9a-f]{64}$'
    then false
    else exists (
      select 1
      from private.patient_onboarding o

      join private.patient_onboarding_credentials c
        on c.request_id = o.id

      join auth.users u
        on u.id = o.patient_id

      join public.account_roles p
        on p.user_id = o.patient_id

      join public.account_roles d
        on d.user_id = o.doctor_id

      join public.account_roles s
        on s.user_id = o.created_by

      join private.doctor_secretaries ds
        on ds.secretary_id = o.created_by
        and ds.doctor_id = o.doctor_id

      join private.doctor_patients dp
        on dp.patient_id = o.patient_id
        and dp.doctor_id = o.doctor_id

      where o.id = p_request_id
        and o.patient_id = p_patient_id
        and o.identity_verified_at is not null
        and o.approved_at is not null
        and o.approved_by = o.created_by
        and o.activated_at is null
        and o.expires_at > statement_timestamp()

        and c.verified_at is not null
        and c.failed_attempts < 5
        and c.activation_digest =
          pg_catalog.decode(p_activation_digest, 'hex')

        and u.email_confirmed_at is not null
        and u.email is not null

        and u.raw_app_meta_data
          ->> 'cardiocare_patient_request' = o.id::text

        and p.role = 'patient'
        and not p.is_active

        and d.role = 'doctor'
        and d.is_active

        and s.role = 'secretary'
        and s.is_active

        and ds.is_active
        and not dp.is_active
        and dp.approved_by = o.approved_by
    )
  end;
$$;

revoke all on function
  public.cardio_activation_ready(uuid,uuid,text)
from public, anon, authenticated, service_role;

grant execute on function
  public.cardio_activation_ready(uuid,uuid,text)
to service_role;

notify pgrst, 'reload schema';