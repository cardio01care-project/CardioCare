-- Keep the existing JSON keys. For OTP rows, null identity_verified means
-- no association request yet; a boolean means a request was submitted.
create or replace function public.cardio_secretary_association_requests()
returns jsonb language sql stable security definer set search_path = ''
as $$
  select coalesce((
    select pg_catalog.jsonb_agg(legacy.item order by legacy.ordinality)
    from pg_catalog.jsonb_array_elements(public.cardio_secretary_requests())
      with ordinality as legacy(item, ordinality)
    join private.patient_onboarding o on o.id = (legacy.item ->> 'request_id')::uuid
    where o.approved_at is null
      and not exists (
        select 1 from private.doctor_patients l where l.patient_id = o.patient_id
      )
  ), '[]'::jsonb) || coalesce((
    select pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
      'request_id', o.id, 'patient_id', o.patient_id,
      'patient_name', coalesce(u.raw_user_meta_data ->> 'name', 'Patient'),
      'verified_at', coalesce(o.association_requested_at, o.account_activated_at),
      'identity_verified', case when o.association_requested_at is not null
        then coalesce(i.verified_at >= o.association_requested_at, false)
      end,
      'status', 'pending'
    ) order by coalesce(o.association_requested_at, o.account_activated_at) desc)
    from private.patient_onboarding o
    left join private.patient_identity i on i.patient_id = o.patient_id
    join auth.users u on u.id = o.patient_id
    join private.doctor_secretaries ds on ds.secretary_id = o.created_by
      and ds.doctor_id = o.doctor_id
    join public.account_roles s on s.user_id = ds.secretary_id
    join public.account_roles d on d.user_id = ds.doctor_id
    join public.account_roles p on p.user_id = o.patient_id
    where o.created_by = auth.uid() and ds.is_active
      and s.role = 'secretary' and s.is_active
      and d.role = 'doctor' and d.is_active and p.role = 'patient' and p.is_active
      and o.account_activated_at is not null and o.approved_at is null
      and not exists (
        select 1 from private.doctor_patients l where l.patient_id = o.patient_id
      )
  ), '[]'::jsonb);
$$;

notify pgrst, 'reload schema';
