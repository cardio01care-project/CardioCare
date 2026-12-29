create table private.patient_onboarding (
  id uuid primary key default gen_random_uuid(),

  patient_id uuid not null unique
    references public.account_roles(user_id),

  doctor_id uuid not null
    references public.account_roles(user_id),

  created_by uuid not null
    references public.account_roles(user_id),

  created_at timestamptz not null default now(),

  expires_at timestamptz not null
    default (now() + interval '24 hours'),

  identity_verified_at timestamptz,

  approved_at timestamptz,

  approved_by uuid
    references public.account_roles(user_id),

  activated_at timestamptz,

  check (expires_at > created_at),

  check (
    patient_id <> doctor_id
    and patient_id <> created_by
    and doctor_id <> created_by
  ),

  check (
    (approved_at is null and approved_by is null)
    or
    (approved_at is not null
      and approved_by = created_by
      and identity_verified_at is not null)
  ),

  check (
    activated_at is null
    or approved_at is not null
  )
);

alter table private.patient_onboarding
enable row level security;

revoke all on private.patient_onboarding
from public, anon, authenticated, service_role;

create function public.cardio_approve_patient(
  request_id uuid
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor uuid := auth.uid();
  req private.patient_onboarding%rowtype;
begin

  select * into req
  from private.patient_onboarding
  where id = request_id
  for update;

  if not found
     or actor is null
     or req.created_by <> actor
     or req.identity_verified_at is null
     or req.identity_verified_at < req.created_at
     or req.identity_verified_at > pg_catalog.clock_timestamp()
     or req.expires_at <= pg_catalog.clock_timestamp()
  then
    raise exception 'Approbation refusee'
      using errcode = '42501';
  end if;

  perform 1
  from private.doctor_secretaries ds
  join public.account_roles s
    on s.user_id = ds.secretary_id
  join public.account_roles d
    on d.user_id = ds.doctor_id
  where ds.secretary_id = actor
    and ds.doctor_id = req.doctor_id
    and ds.is_active
    and s.role = 'secretary'
    and s.is_active
    and d.role = 'doctor'
    and d.is_active
  for update of ds, s, d;

  if not found then
    raise exception 'Approbation refusee'
      using errcode = '42501';
  end if;

  -- Repetition de la meme approbation.
  if req.approved_at is not null then

    if not exists (
      select 1
      from private.doctor_patients link
      where link.patient_id = req.patient_id
        and link.doctor_id = req.doctor_id
        and link.approved_by = actor
    ) then
      raise exception 'Approbation refusee'
        using errcode = '42501';
    end if;

    return req.patient_id;
  end if;

  -- Le patient doit rester inactif jusqu'au mot de passe.
  perform 1
  from public.account_roles
  where user_id = req.patient_id
    and role = 'patient'
    and not is_active
  for update;

  if not found then
    raise exception 'Approbation refusee'
      using errcode = '42501';
  end if;

  insert into private.doctor_patients (
    patient_id,
    doctor_id,
    approved_by,
    is_active
  )
  values (
    req.patient_id,
    req.doctor_id,
    actor,
    false
  );

  update private.patient_onboarding
  set approved_at = pg_catalog.clock_timestamp(),
      approved_by = actor
  where id = request_id;

  return req.patient_id;
end;
$$;

revoke all on function
  public.cardio_approve_patient(uuid)
from public, anon, authenticated, service_role;

grant execute on function
  public.cardio_approve_patient(uuid)
to authenticated;

notify pgrst, 'reload schema';