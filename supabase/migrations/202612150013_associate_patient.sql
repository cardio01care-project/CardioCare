create or replace function public.cardio_associate_patient(
  p_patient_id uuid, p_consent_confirmed boolean
)
returns void
language plpgsql security definer set search_path = ''
as $$
declare
  actor uuid := auth.uid();
  requested timestamptz;
begin
  if actor is null or p_consent_confirmed is distinct from true or not exists (
    select 1 from auth.users u
    where u.id = actor and u.email_confirmed_at is not null
      and (u.banned_until is null or u.banned_until <= pg_catalog.now())
  ) then
    raise exception 'Association non autorisée' using errcode = '42501';
  end if;

  select o.association_requested_at into requested
  from private.patient_onboarding o
  where o.patient_id = p_patient_id and o.created_by = actor
    and o.account_activated_at is not null and o.approved_at is null
  for update;

  if not found then
    -- Legacy rows expose only request_id and require pre-activation approval.
    if exists (
      select 1 from private.patient_onboarding o
      join public.account_roles p on p.user_id = o.patient_id
      where o.id = p_patient_id and o.created_by = actor
        and o.account_activated_at is null and o.activated_at is null
        and o.identity_verified_at is not null and o.approved_at is null
        and p.role = 'patient' and not p.is_active
    ) then
      perform public.cardio_approve_patient(p_patient_id);
      return;
    end if;
    raise exception 'Association non autorisée ou déjà effectuée' using errcode = '42501';
  end if;

  if requested is null then
    perform public.cardio_secretary_request_patient_association(p_patient_id, p_consent_confirmed);
  end if;

  -- Audit server-side access only. Discard the encrypted CIN.
  perform 1 from public.cardio_view_patient_cin(p_patient_id, actor);
  if not exists (
    select 1 from private.patient_identity i
    where i.patient_id = p_patient_id and i.verified_by = actor
      and i.verified_at >= requested
  ) then
    perform public.cardio_verify_patient_identity(p_patient_id);
  end if;
  perform public.cardio_approve_patient_association(p_patient_id);
end;
$$;

revoke all on function public.cardio_associate_patient(uuid, boolean)
  from public, anon, authenticated, service_role;
grant execute on function public.cardio_associate_patient(uuid, boolean) to authenticated;

notify pgrst, 'reload schema';
