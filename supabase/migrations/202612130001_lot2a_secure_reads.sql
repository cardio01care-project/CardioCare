-- A single JSON value avoids a truncated roster being mistaken for revocations.
create function public.cardio_doctor_patients()
returns jsonb language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'patient_id', l.patient_id,
    'name', coalesce(nullif(trim(u.raw_user_meta_data ->> 'full_name'), ''),
                     nullif(trim(u.raw_user_meta_data ->> 'name'), ''))
  ) order by l.patient_id), '[]'::jsonb)
  from private.doctor_patients l
  join auth.users u on u.id = l.patient_id
  where auth.uid() is not null and l.doctor_id = auth.uid()
    and public.cardio_doctor_can_read(l.patient_id)
$$;

create function public.cardio_my_doctor()
returns jsonb language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'name', coalesce(nullif(trim(u.raw_user_meta_data ->> 'full_name'), ''),
                     nullif(trim(u.raw_user_meta_data ->> 'name'), ''))
  )), '[]'::jsonb)
  from private.doctor_patients l
  join public.account_roles p on p.user_id = l.patient_id
  join public.account_roles d on d.user_id = l.doctor_id
  join auth.users u on u.id = d.user_id
  where auth.uid() is not null and l.patient_id = auth.uid()
    and l.is_active and p.role = 'patient' and p.is_active
    and d.role = 'doctor' and d.is_active
$$;

revoke all on function public.cardio_doctor_patients(), public.cardio_my_doctor()
  from public, anon, authenticated;
grant execute on function public.cardio_doctor_patients(), public.cardio_my_doctor()
  to authenticated;
grant select on public.measurements to authenticated;
notify pgrst, 'reload schema';
