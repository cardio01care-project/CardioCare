alter table private.patient_onboarding
add column password_set_at timestamptz;

create function private.cardio_patient_password_changed()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.encrypted_password is not null
     and new.encrypted_password <> ''
     and new.encrypted_password
         is distinct from old.encrypted_password
     and new.email_confirmed_at is not null
  then
    update private.patient_onboarding
    set password_set_at = pg_catalog.clock_timestamp()
    where patient_id = new.id
      and identity_verified_at is not null
      and approved_at is not null
      and activated_at is null
      and expires_at > pg_catalog.clock_timestamp();
  end if;

  return new;
end;
$$;

revoke all on function
private.cardio_patient_password_changed()
from public, anon, authenticated, service_role;

create trigger cardio_patient_password_changed
after update of encrypted_password on auth.users
for each row execute function
private.cardio_patient_password_changed();

create function public.cardio_complete_patient_activation(
  p_request_id uuid,
  p_patient_id uuid,
  p_activation_digest text
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  req private.patient_onboarding%rowtype;
begin
  if p_request_id is null
     or p_patient_id is null
     or p_activation_digest is null
     or p_activation_digest !~ '^[0-9a-f]{64}$'
  then
    return false;
  end if;

  perform 1 from auth.users
  where id = p_patient_id
  for update;

  if not found then
    return false;
  end if;

  select * into req
  from private.patient_onboarding
  where id = p_request_id
    and patient_id = p_patient_id
  for update;

  if not found
     or req.activated_at is not null
     or req.password_set_at is null
     or req.approved_at is null
     or req.password_set_at < req.approved_at
     or req.expires_at <= pg_catalog.clock_timestamp()
  then
    return false;
  end if;

  perform 1
  from private.patient_onboarding_credentials
  where request_id = p_request_id
  for update;

  if not found then
    return false;
  end if;

  perform 1
  from private.doctor_secretaries ds
  join private.doctor_patients dp
    on dp.doctor_id = ds.doctor_id
  join public.account_roles s
    on s.user_id = ds.secretary_id
  join public.account_roles d
    on d.user_id = ds.doctor_id
  join public.account_roles p
    on p.user_id = dp.patient_id
  where ds.secretary_id = req.created_by
    and ds.doctor_id = req.doctor_id
    and dp.patient_id = p_patient_id
  for update of ds, dp, s, d, p;

  if not found then
    return false;
  end if;

  if not public.cardio_activation_ready(
    p_request_id,
    p_patient_id,
    p_activation_digest
  ) then
    return false;
  end if;

  if req.expires_at <= pg_catalog.clock_timestamp()
     or not exists (
       select 1 from auth.users
       where id = p_patient_id
         and email_confirmed_at <= req.password_set_at
         and encrypted_password is not null
         and encrypted_password <> ''
     )
  then
    return false;
  end if;

  update public.account_roles
  set is_active = true
  where user_id = p_patient_id;

  update private.doctor_patients
  set is_active = true
  where patient_id = p_patient_id;

  update private.patient_onboarding
  set activated_at = pg_catalog.clock_timestamp()
  where id = p_request_id;

  update private.patient_onboarding_credentials
  set activation_digest = null
  where request_id = p_request_id;

  return true;
end;
$$;

revoke all on function
public.cardio_complete_patient_activation(uuid,uuid,text)
from public, anon, authenticated, service_role;

grant execute on function
public.cardio_complete_patient_activation(uuid,uuid,text)
to service_role;

notify pgrst, 'reload schema';