create function public.cardio_secretary_activation_status()
returns text
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce((
        select case
            when p.activated_at is not null
                 and r.is_active
                 and exists (
                     select 1
                     from private.doctor_secretaries l
                     where l.secretary_id = u.id
                       and l.doctor_id = p.requested_by
                       and l.is_active
                 )
            then 'activated'

            when p.activated_at is null
                 and not r.is_active
                 and not exists (
                     select 1
                     from private.doctor_secretaries l
                     where l.secretary_id = u.id
                 )
            then case
                when p.password_set_at >= p.requested_at
                then 'ready'
                else 'pending_password'
            end

            else 'unavailable'
        end

        from auth.users u

        join private.pending_secretaries p
          on p.user_id = u.id

        join public.account_roles r
          on r.user_id = u.id

        join public.account_roles d
          on d.user_id = p.requested_by

        where u.id = auth.uid()
          and u.email_confirmed_at is not null
          and (u.banned_until is null
               or u.banned_until <= now())
          and u.raw_app_meta_data
              ->> 'cardio_secretary_flow' = 'email-v1'
          and r.role = 'secretary'
          and d.role = 'doctor'
          and d.is_active

    ), 'unavailable');
$$;

revoke all on function
public.cardio_secretary_activation_status()
from public, anon, authenticated, service_role;

grant execute on function
public.cardio_secretary_activation_status()
to authenticated;

notify pgrst, 'reload schema';