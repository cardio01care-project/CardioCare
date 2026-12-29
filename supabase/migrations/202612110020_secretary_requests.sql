create function public.cardio_secretary_requests()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  actor uuid := auth.uid();
begin
  if actor is null or not exists (
    select 1
    from private.doctor_secretaries ds
    join public.account_roles s on s.user_id = ds.secretary_id
    join public.account_roles d on d.user_id = ds.doctor_id
    join auth.users su on su.id = s.user_id
    where ds.secretary_id = actor
      and ds.is_active
      and s.role = 'secretary' and s.is_active
      and d.role = 'doctor' and d.is_active
      and su.email_confirmed_at is not null
      and (su.banned_until is null or su.banned_until <= now())
  ) then
    raise exception 'Acces refuse' using errcode = '42501';
  end if;

  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'request_id', p.id,
      'patient_name', coalesce(
        nullif(u.raw_user_meta_data ->> 'full_name', ''),
        nullif(u.raw_user_meta_data ->> 'name', ''),
        'Patient'
      ),
      'verified_at', p.identity_verified_at,
      'status', case when p.approved_at is null
                     then 'pending' else 'accepted' end
    ) order by p.identity_verified_at desc)
    from private.patient_onboarding p
    join private.doctor_secretaries ds
      on ds.secretary_id = p.created_by and ds.doctor_id = p.doctor_id
    join public.account_roles s on s.user_id = ds.secretary_id
    join public.account_roles d on d.user_id = ds.doctor_id
    join public.account_roles r on r.user_id = p.patient_id
    join auth.users u on u.id = p.patient_id
    where p.created_by = actor
      and ds.is_active
      and s.role = 'secretary' and s.is_active
      and d.role = 'doctor' and d.is_active
      and r.role = 'patient' and not r.is_active
      and p.identity_verified_at is not null
      and p.identity_verified_at >= p.created_at
      and p.identity_verified_at <= now()
      and p.expires_at > now()
      and p.activated_at is null
  ), '[]'::jsonb);
end;
$$;

revoke all on function public.cardio_secretary_requests()
from public, anon, authenticated, service_role;
grant execute on function public.cardio_secretary_requests()
to authenticated;
notify pgrst, 'reload schema';