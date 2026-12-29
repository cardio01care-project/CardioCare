-- 'active' (Associé) requires an active doctor link; an activated account alone is 'activated'.
create or replace function public.cardio_secretary_patients()
returns table (
    patient_id uuid,
    request_id uuid,
    full_name text,
    email text,
    onboarding_status text,
    expires_at timestamptz
)
language sql
stable
security definer
set search_path = ''
as $$
    select
        p.patient_id,
        p.id,
        coalesce(u.raw_user_meta_data ->> 'name', ''),
        u.email::text,
        case
            when coalesce(p.account_activated_at, p.activated_at) is not null
                then case
                    when not pr.is_active then 'inactive'
                    when exists (
                        select 1 from private.doctor_patients l
                        where l.patient_id = p.patient_id
                            and l.doctor_id = p.doctor_id
                            and l.is_active
                    ) then 'active'
                    else 'activated'
                end
            when p.expires_at <= now()
                then 'expired'
            when p.approved_at is not null
                then 'approved'
            when p.identity_verified_at is not null
                then 'verified'
            else 'pending_identity'
        end::text,
        p.expires_at
    from private.patient_onboarding p
    join auth.users u
        on u.id = p.patient_id
    join public.account_roles pr
        on pr.user_id = p.patient_id
    join private.doctor_secretaries ds
        on ds.secretary_id = p.created_by
        and ds.doctor_id = p.doctor_id
    join public.account_roles s
        on s.user_id = ds.secretary_id
    join public.account_roles d
        on d.user_id = ds.doctor_id
    where p.created_by = auth.uid()
        and ds.is_active
        and s.role = 'secretary' and s.is_active
        and d.role = 'doctor' and d.is_active
        and pr.role = 'patient'
    order by p.created_at desc;
$$;

-- CREATE OR REPLACE preserves the existing authenticated-only grant.
notify pgrst, 'reload schema';
