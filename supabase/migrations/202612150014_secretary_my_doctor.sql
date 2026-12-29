create or replace function public.cardio_secretary_my_doctor()
returns table (name text)
language sql stable security definer set search_path = ''
as $$
  select coalesce(
    nullif(trim(a.full_name), ''),
    nullif(trim(u.raw_user_meta_data ->> 'name'), ''),
    nullif(trim(u.raw_user_meta_data ->> 'full_name'), '')
  )
  from private.doctor_secretaries ds
  join public.account_roles s on s.user_id = ds.secretary_id
  join public.account_roles d on d.user_id = ds.doctor_id
  join auth.users u on u.id = ds.doctor_id
  left join private.doctor_applications a on a.user_id = ds.doctor_id
  where ds.secretary_id = auth.uid() and ds.is_active
    and s.role = 'secretary' and s.is_active
    and d.role = 'doctor' and d.is_active;
$$;

revoke all on function public.cardio_secretary_my_doctor()
  from public, anon, authenticated, service_role;
grant execute on function public.cardio_secretary_my_doctor() to authenticated;

notify pgrst, 'reload schema';
