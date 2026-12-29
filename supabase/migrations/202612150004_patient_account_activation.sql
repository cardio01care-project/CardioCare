alter table private.patient_onboarding
  add column if not exists account_password_set_at timestamptz,
  add column if not exists account_activated_at timestamptz;

create or replace function private.cardio_patient_account_password_changed()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.raw_app_meta_data ->> 'cardio_patient_activation_flow' = 'email-otp-v1'
     and old.email_confirmed_at is not null
     and new.email_confirmed_at is not null
     and new.encrypted_password is not null
     and new.encrypted_password <> ''
     and new.encrypted_password is distinct from old.encrypted_password then
    update private.patient_onboarding
    set account_password_set_at = pg_catalog.clock_timestamp()
    where patient_id = new.id
      and id::text = new.raw_app_meta_data ->> 'cardiocare_patient_request'
      and account_activated_at is null;
  end if;
  return new;
end;
$$;

revoke all on function private.cardio_patient_account_password_changed()
from public, anon, authenticated, service_role;

drop trigger if exists cardio_patient_account_password_changed on auth.users;
create trigger cardio_patient_account_password_changed
after update of encrypted_password on auth.users
for each row execute function private.cardio_patient_account_password_changed();

create or replace function public.cardio_activate_patient()
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor uuid := auth.uid();
  account auth.users%rowtype;
  dossier private.patient_onboarding%rowtype;
begin
  if actor is null then
    return false;
  end if;

  select * into account
  from auth.users
  where id = actor
    and email_confirmed_at is not null
    and (banned_until is null or banned_until <= pg_catalog.now())
    and raw_app_meta_data ->> 'cardio_patient_activation_flow' = 'email-otp-v1'
  for update;

  if not found then
    return false;
  end if;

  select * into dossier
  from private.patient_onboarding
  where patient_id = actor
    and id::text = account.raw_app_meta_data ->> 'cardiocare_patient_request'
  for update;

  if not found
     or dossier.account_activated_at is not null
     or dossier.account_password_set_at is null
     or dossier.account_password_set_at < dossier.created_at
     or dossier.account_password_set_at < account.email_confirmed_at
     or account.encrypted_password is null
     or account.encrypted_password = '' then
    return false;
  end if;

  perform 1
  from private.doctor_secretaries ds
  join public.account_roles s on s.user_id = ds.secretary_id
  join public.account_roles d on d.user_id = ds.doctor_id
  where ds.secretary_id = dossier.created_by
    and ds.doctor_id = dossier.doctor_id
    and ds.is_active
    and s.role = 'secretary' and s.is_active
    and d.role = 'doctor' and d.is_active
  for update of ds, s, d;

  if not found then
    return false;
  end if;

  update public.account_roles
  set is_active = true
  where user_id = actor and role = 'patient' and not is_active;

  if not found then
    return false;
  end if;

  update private.patient_onboarding
  set account_activated_at = pg_catalog.clock_timestamp()
  where id = dossier.id;
  return true;
end;
$$;

revoke all on function public.cardio_activate_patient()
from public, anon, authenticated, service_role;
grant execute on function public.cardio_activate_patient() to authenticated;

notify pgrst, 'reload schema';
