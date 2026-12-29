-- Restore the list definition from 202612150006; run manually if reverting.
begin;
create or replace function public.cardio_secretary_association_requests()
returns jsonb language sql stable security definer set search_path = ''
as $$
  select public.cardio_secretary_requests() || coalesce(
    (select pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
      'request_id', o.id, 'patient_id', o.patient_id,
      'patient_name', coalesce(u.raw_user_meta_data ->> 'name', 'Patient'),
      'verified_at', o.association_requested_at,
      'identity_verified', i.verified_at >= o.association_requested_at,
      'status', case when o.approved_at is null then 'pending' else 'accepted' end
    ) order by o.association_requested_at desc)
    from private.patient_onboarding o
    join private.patient_identity i on i.patient_id = o.patient_id
    join auth.users u on u.id = o.patient_id
    join private.doctor_secretaries ds on ds.secretary_id = o.created_by
      and ds.doctor_id = o.doctor_id
    join public.account_roles s on s.user_id = ds.secretary_id
    join public.account_roles d on d.user_id = ds.doctor_id
    join public.account_roles p on p.user_id = o.patient_id
    where o.created_by = auth.uid() and ds.is_active
      and s.role = 'secretary' and s.is_active
      and d.role = 'doctor' and d.is_active and p.role = 'patient' and p.is_active
      and o.account_activated_at is not null and o.association_requested_at is not null),
    '[]'::jsonb);
$$;

notify pgrst, 'reload schema';
commit;
