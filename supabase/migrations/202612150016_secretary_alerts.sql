-- Read-only projection. Keep alerts table grants and RLS unchanged.
create function public.cardio_secretary_alerts()
returns jsonb language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'patient_name', coalesce(nullif(trim(u.raw_user_meta_data ->> 'full_name'), ''),
                             nullif(trim(u.raw_user_meta_data ->> 'name'), ''),
                             nullif(trim(a.patient_name), ''), 'Nom non disponible'),
    'type', a.type,
    'severity', a.severity,
    'bpm', a.bpm,
    'duration_s', a.duration_s,
    'occurred_at', a.occurred_at,
    'status', a.status
  ) order by a.occurred_at desc, a.id), '[]'::jsonb)
  from private.doctor_secretaries ds
  join public.account_roles s on s.user_id = ds.secretary_id
  join public.account_roles d on d.user_id = ds.doctor_id
  join private.doctor_patients dp on dp.doctor_id = ds.doctor_id and dp.is_active
  join public.account_roles p on p.user_id = dp.patient_id
  join auth.users u on u.id = dp.patient_id
  join public.alerts a on a.patient_id = dp.patient_id
  where ds.secretary_id = auth.uid() and ds.is_active
    and s.role = 'secretary' and s.is_active
    and d.role = 'doctor' and d.is_active
    and p.role = 'patient' and p.is_active
$$;

revoke all on function public.cardio_secretary_alerts()
  from public, anon, authenticated, service_role;
grant execute on function public.cardio_secretary_alerts() to authenticated;
