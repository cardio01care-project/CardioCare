create or replace function public.cardio_secretary_request_patient_association(
  p_patient_id uuid, p_patient_consent_confirmed boolean
)
returns void
language plpgsql security definer set search_path = ''
as $$
declare
  actor uuid := auth.uid();
  dossier private.patient_onboarding%rowtype;
begin
  if actor is null or p_patient_consent_confirmed is distinct from true then
    raise exception 'Demande non autorisée' using errcode = '42501';
  end if;

  select * into dossier
  from private.patient_onboarding o
  where o.patient_id = p_patient_id and o.created_by = actor
    and o.account_activated_at is not null
  for update;
  if not found then
    raise exception 'Demande non autorisée' using errcode = '42501';
  end if;

  perform 1
  from private.doctor_secretaries ds
  join public.account_roles s on s.user_id = ds.secretary_id
  join public.account_roles d on d.user_id = ds.doctor_id
  join public.account_roles p on p.user_id = dossier.patient_id
  join auth.users su on su.id = s.user_id
  where ds.secretary_id = actor and ds.doctor_id = dossier.doctor_id
    and ds.is_active and s.role = 'secretary' and s.is_active
    and d.role = 'doctor' and d.is_active and p.role = 'patient' and p.is_active
    and su.email_confirmed_at is not null
    and (su.banned_until is null or su.banned_until <= pg_catalog.now())
  for update of ds, s, d, p;
  if not found or dossier.approved_at is not null or exists (
    select 1 from private.doctor_patients l where l.patient_id = dossier.patient_id
  ) then
    raise exception 'Demande non autorisée' using errcode = '42501';
  end if;

  if dossier.association_requested_at is not null then
    return;
  end if;

  update private.patient_onboarding
  set association_requested_at = pg_catalog.clock_timestamp(),
      association_invite_hash = null,
      association_invite_expires_at = null
  where id = dossier.id;
end;
$$;

revoke all on function public.cardio_secretary_request_patient_association(uuid, boolean)
from public, anon, authenticated, service_role;
grant execute on function public.cardio_secretary_request_patient_association(uuid, boolean)
to authenticated;

notify pgrst, 'reload schema';
