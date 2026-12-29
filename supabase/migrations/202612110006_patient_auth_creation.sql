create table private.patient_creation_staging (
  request_id uuid primary key,
  secretary_id uuid not null
    references public.account_roles(user_id),
  email text not null,
  identity_digest text not null
    check (identity_digest ~ '^[0-9a-f]{64}$'),
  expires_at timestamptz not null
    default (now() + interval '5 minutes')
);

alter table private.patient_creation_staging
enable row level security;

revoke all on private.patient_creation_staging
from public, anon, authenticated, service_role;

create function public.cardio_stage_patient_creation(
  p_request_id uuid,
  p_secretary_id uuid,
  p_email text,
  p_identity_digest text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
begin

  if p_request_id is null
     or p_secretary_id is null
     or p_email is null
     or length(p_email) > 254
     or position('@' in p_email) < 2
     or p_identity_digest is null
     or p_identity_digest !~ '^[0-9a-f]{64}$'
  then
    raise exception 'Creation refusee'
      using errcode = '42501';
  end if;

  perform 1
  from private.doctor_secretaries ds
  join public.account_roles s
    on s.user_id = ds.secretary_id
  join public.account_roles d
    on d.user_id = ds.doctor_id
  where ds.secretary_id = p_secretary_id
    and ds.is_active
    and s.role = 'secretary'
    and s.is_active
    and d.role = 'doctor'
    and d.is_active
  for update of ds, s, d;

  if not found then
    raise exception 'Creation refusee'
      using errcode = '42501';
  end if;

  insert into private.patient_creation_staging (
    request_id,
    secretary_id,
    email,
    identity_digest
  )
  values (
    p_request_id,
    p_secretary_id,
    lower(trim(p_email)),
    p_identity_digest
  );

  return p_request_id;
end;
$$;

revoke all on function
  public.cardio_stage_patient_creation(uuid,uuid,text,text)
from public, anon, authenticated, service_role;

grant execute on function
  public.cardio_stage_patient_creation(uuid,uuid,text,text)
to service_role;

create function private.cardio_finish_patient_creation()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  marker text;
  request_uuid uuid;
  staged private.patient_creation_staging%rowtype;
begin

  marker := new.raw_app_meta_data
    ->> 'cardiocare_patient_request';

  if marker is null then
    return new;
  end if;

  request_uuid := marker::uuid;

  -- Autoriser les mises a jour Auth ulterieures.
  if exists (
    select 1
    from private.patient_onboarding
    where id = request_uuid
      and patient_id = new.id
  ) then
    return new;
  end if;

  select * into staged
  from private.patient_creation_staging
  where request_id = request_uuid
  for update;

  if not found
     or staged.expires_at <= pg_catalog.clock_timestamp()
     or new.email is null
     or lower(trim(new.email)) <> staged.email
  then
    raise exception 'Creation patient refusee'
      using errcode = '42501';
  end if;

  perform public.cardio_prepare_patient_onboarding(
    staged.request_id,
    new.id,
    staged.secretary_id,
    staged.identity_digest
  );

  -- Consommation unique de la preparation.
  delete from private.patient_creation_staging
  where request_id = request_uuid;

  return new;
end;
$$;

revoke all on function
  private.cardio_finish_patient_creation()
from public, anon, authenticated, service_role;

create trigger cardio_finish_patient_creation
after insert or update of raw_app_meta_data
on auth.users
for each row execute function
private.cardio_finish_patient_creation();

notify pgrst, 'reload schema';