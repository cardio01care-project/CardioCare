-- Autonomous patients: trusted server-created enrollment only.
-- Do not grant a role to existing or public-signup Auth accounts.
create table private.autonomous_patient_enrollment (
  user_id uuid primary key references auth.users(id) on delete cascade,
  email text not null,
  created_at timestamptz not null default pg_catalog.clock_timestamp(),
  password_set_at timestamptz,
  activated_at timestamptz
);
alter table private.autonomous_patient_enrollment enable row level security;
revoke all on private.autonomous_patient_enrollment from public, anon, authenticated, service_role;

create function private.cardio_autonomous_enroll()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.raw_app_meta_data ->> 'cardio_autonomous_flow' is distinct from 'email-v1' then
    return new;
  end if;
  if new.email is null or pg_catalog.btrim(new.email) = ''
     or new.email_confirmed_at is not null
     or new.raw_app_meta_data ? 'cardiocare_patient_request'
     or new.raw_app_meta_data ? 'cardio_request'
     or new.raw_app_meta_data ? 'cardio_secretary_flow' then
    raise exception 'Invalid autonomous enrollment' using errcode = '42501';
  end if;
  insert into public.account_roles(user_id, role, is_active)
  values (new.id, 'patient', false);
  insert into private.autonomous_patient_enrollment(user_id, email)
  values (new.id, pg_catalog.lower(pg_catalog.btrim(new.email)));
  return new;
end;
$$;
revoke all on function private.cardio_autonomous_enroll() from public, anon, authenticated, service_role;
create trigger cardio_autonomous_enroll after insert on auth.users
for each row execute function private.cardio_autonomous_enroll();

create function private.cardio_autonomous_password_changed()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.raw_app_meta_data ->> 'cardio_autonomous_flow' = 'email-v1'
     and old.email_confirmed_at is not null and new.email_confirmed_at is not null
     and new.encrypted_password is not null and new.encrypted_password <> ''
     and new.encrypted_password is distinct from old.encrypted_password
     and (new.banned_until is null or new.banned_until <= pg_catalog.now()) then
    update private.autonomous_patient_enrollment
    set password_set_at = pg_catalog.clock_timestamp()
    where user_id = new.id and activated_at is null
      and email = pg_catalog.lower(pg_catalog.btrim(new.email));
  end if;
  return new;
end;
$$;
revoke all on function private.cardio_autonomous_password_changed() from public, anon, authenticated, service_role;
create trigger cardio_autonomous_password_changed after update of encrypted_password on auth.users
for each row execute function private.cardio_autonomous_password_changed();

create function public.cardio_autonomous_status()
returns text language sql stable security definer set search_path = '' as $$
  select coalesce((
    select case
      when e.activated_at is not null and r.is_active then 'activated'
      when e.activated_at is not null or r.is_active then 'unavailable'
      when e.password_set_at is not null and e.password_set_at >= e.created_at then 'ready'
      else 'password_required'
    end
    from private.autonomous_patient_enrollment e
    join auth.users u on u.id = e.user_id
    join public.account_roles r on r.user_id = e.user_id
    where e.user_id = auth.uid() and r.role = 'patient'
      and u.raw_app_meta_data ->> 'cardio_autonomous_flow' = 'email-v1'
      and u.email_confirmed_at is not null
      and (u.banned_until is null or u.banned_until <= pg_catalog.now())
      and e.email = pg_catalog.lower(pg_catalog.btrim(u.email))
      and not exists (select 1 from private.patient_onboarding p where p.patient_id = e.user_id)
      and not exists (select 1 from private.doctor_patients p where p.patient_id = e.user_id)
  ), 'unavailable');
$$;
revoke all on function public.cardio_autonomous_status() from public, anon, authenticated, service_role;
grant execute on function public.cardio_autonomous_status() to authenticated;

create function public.cardio_activate_autonomous()
returns boolean language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
  s text;
begin
  if actor is null then return false; end if;
  perform 1 from auth.users where id = actor for update;
  if not found then return false; end if;
  perform 1 from private.autonomous_patient_enrollment where user_id = actor for update;
  if not found then return false; end if;
  perform 1 from public.account_roles where user_id = actor for update;
  if not found then return false; end if;
  s := public.cardio_autonomous_status();
  if s = 'activated' then return true; end if;
  if s <> 'ready' then return false; end if;
  update public.account_roles set is_active = true
  where user_id = actor and role = 'patient' and not is_active;
  if not found then return false; end if;
  update private.autonomous_patient_enrollment set activated_at = pg_catalog.clock_timestamp()
  where user_id = actor and activated_at is null;
  if not found then raise exception 'Enrollment state changed'; end if;
  return true;
end;
$$;
revoke all on function public.cardio_activate_autonomous() from public, anon, authenticated, service_role;
grant execute on function public.cardio_activate_autonomous() to authenticated;
notify pgrst, 'reload schema';
