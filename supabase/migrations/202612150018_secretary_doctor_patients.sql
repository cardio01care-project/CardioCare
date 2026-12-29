-- The active roster follows the same doctor and role checks as secretary alerts.
-- Only the creator may receive a request_id or other onboarding information.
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
    with assistant as (
        select ds.secretary_id, ds.doctor_id
        from private.doctor_secretaries ds
        join public.account_roles s on s.user_id = ds.secretary_id
        join public.account_roles d on d.user_id = ds.doctor_id
        where ds.secretary_id = auth.uid() and ds.is_active
          and s.role = 'secretary' and s.is_active
          and d.role = 'doctor' and d.is_active
    ), own_dossiers as (
        select o.id, o.patient_id, o.created_at, o.expires_at,
               o.account_activated_at, o.activated_at, o.approved_at,
               o.identity_verified_at
        from assistant a
        join private.patient_onboarding o
          on o.created_by = a.secretary_id and o.doctor_id = a.doctor_id
    ), roster as (
        -- Both sources have a unique patient_id. An active link wins, even
        -- without a dossier. Never expose another doctor's patient as pending.
        select l.patient_id, l.created_at, true as associated
        from assistant a
        join private.doctor_patients l on l.doctor_id = a.doctor_id
        where l.is_active
        union all
        select o.patient_id, o.created_at, false
        from own_dossiers o
        where not exists (
            select 1 from private.doctor_patients l
            where l.patient_id = o.patient_id and l.is_active
        )
    )
    select r.patient_id,
           o.id,
           coalesce(nullif(trim(u.raw_user_meta_data ->> 'full_name'), ''),
                    nullif(trim(u.raw_user_meta_data ->> 'name'), ''), 'Patient'),
           coalesce(u.email::text, ''),
           case
               when r.associated then 'active'
               when coalesce(o.account_activated_at, o.activated_at) is not null
                   then case when pr.is_active then 'activated' else 'inactive' end
               when o.expires_at <= now() then 'expired'
               when o.approved_at is not null then 'approved'
               when o.identity_verified_at is not null then 'verified'
               else 'pending_identity'
           end::text,
           o.expires_at
    from roster r
    join auth.users u on u.id = r.patient_id
    join public.account_roles pr on pr.user_id = r.patient_id
    left join own_dossiers o on o.patient_id = r.patient_id
    where pr.role = 'patient' and (not r.associated or pr.is_active)
    order by r.created_at desc, r.patient_id;
$$;

-- Keep the existing authenticated-only grant and the RPC response shape.
notify pgrst, 'reload schema';
