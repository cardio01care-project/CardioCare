alter table private.patient_onboarding
  add column if not exists association_requested_at timestamptz,
  add column if not exists association_invite_hash bytea,
  add column if not exists association_invite_expires_at timestamptz;

-- One dossier and one pending request per patient, enforced by patient_id UNIQUE.
create or replace function public.cardio_issue_patient_association_invite(p_patient_id uuid)
returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  code uuid := pg_catalog.gen_random_uuid();
begin
  update private.patient_onboarding o
  set association_invite_hash = pg_catalog.sha256(pg_catalog.uuid_send(code)),
      association_invite_expires_at = pg_catalog.now() + interval '24 hours'
  where o.patient_id = p_patient_id
    and o.doctor_id = auth.uid()
    and o.account_activated_at is not null
    and o.association_requested_at is null and o.approved_at is null
    and exists (
      select 1 from public.account_roles d
      where d.user_id = o.doctor_id and d.role = 'doctor' and d.is_active
    )
    and not exists (
      select 1 from private.doctor_patients l where l.patient_id = o.patient_id
    );
  if not found then
    raise exception 'Invitation refusée' using errcode = '42501';
  end if;
  return code;
end;
$$;

create or replace function public.cardio_request_patient_association(p_code uuid)
returns void
language plpgsql security definer set search_path = ''
as $$
begin
  update private.patient_onboarding o
  set association_requested_at = pg_catalog.clock_timestamp(),
      association_invite_hash = null,
      association_invite_expires_at = null
  where o.patient_id = auth.uid()
    and o.account_activated_at is not null
    and o.association_requested_at is null and o.approved_at is null
    and o.association_invite_expires_at > pg_catalog.now()
    and o.association_invite_hash = pg_catalog.sha256(pg_catalog.uuid_send(p_code))
    and exists (
      select 1 from public.account_roles p
      where p.user_id = o.patient_id and p.role = 'patient' and p.is_active
    )
    and not exists (
      select 1 from private.doctor_patients l where l.patient_id = o.patient_id
    );
  if not found then
    raise exception 'Invitation invalide ou demande déjà en attente' using errcode = '42501';
  end if;
end;
$$;

create or replace function private.cardio_lock_patient_association(p_patient_id uuid, p_actor uuid)
returns private.patient_onboarding
language plpgsql security definer set search_path = ''
as $$
declare
  dossier private.patient_onboarding%rowtype;
begin
  select * into dossier from private.patient_onboarding o
  where o.patient_id = p_patient_id and o.created_by = p_actor
    and o.account_activated_at is not null
    and o.association_requested_at is not null
    and o.approved_at is null
  for update;
  if not found then
    raise exception 'Demande non autorisée' using errcode = '42501';
  end if;

  perform 1 from private.doctor_secretaries ds
  join public.account_roles s on s.user_id = ds.secretary_id
  join public.account_roles d on d.user_id = ds.doctor_id
  join public.account_roles p on p.user_id = dossier.patient_id
  where ds.secretary_id = p_actor and ds.doctor_id = dossier.doctor_id
    and ds.is_active and s.role = 'secretary' and s.is_active
    and d.role = 'doctor' and d.is_active and p.role = 'patient' and p.is_active
  for update of ds, s, d, p;
  if not found then
    raise exception 'Demande non autorisée' using errcode = '42501';
  end if;
  return dossier;
end;
$$;

create or replace function public.cardio_view_patient_cin(p_patient_id uuid, p_actor uuid)
returns table (request_id uuid, cin_encrypted text)
language plpgsql security definer set search_path = ''
as $$
declare
  dossier private.patient_onboarding%rowtype;
begin
  dossier := private.cardio_lock_patient_association(p_patient_id, p_actor);
  return query select dossier.id, i.cin_encrypted
  from private.patient_identity i where i.patient_id = dossier.patient_id;
  if not found then
    raise exception 'Identité indisponible' using errcode = '42501';
  end if;
  insert into private.patient_identity_audit(patient_id, actor_id, action, created_at)
  values (dossier.patient_id, p_actor, 'view', pg_catalog.clock_timestamp());
end;
$$;

create or replace function public.cardio_verify_patient_identity(p_patient_id uuid)
returns void
language plpgsql security definer set search_path = ''
as $$
declare
  dossier private.patient_onboarding%rowtype;
begin
  dossier := private.cardio_lock_patient_association(p_patient_id, auth.uid());
  if not exists (
    select 1 from private.patient_identity_audit a
    where a.patient_id = dossier.patient_id and a.actor_id = auth.uid()
      and a.action = 'view' and a.created_at >= dossier.association_requested_at
  ) then
    raise exception 'Vérification non autorisée' using errcode = '42501';
  end if;
  update private.patient_identity i
  set verified_at = pg_catalog.clock_timestamp(), verified_by = auth.uid()
  where i.patient_id = dossier.patient_id and i.verified_at is null;
  if found then
    insert into private.patient_identity_audit(patient_id, actor_id, action)
    values (dossier.patient_id, auth.uid(), 'verify');
  end if;
end;
$$;

create or replace function public.cardio_approve_patient_association(p_patient_id uuid)
returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  dossier private.patient_onboarding%rowtype;
  verified timestamptz;
begin
  dossier := private.cardio_lock_patient_association(p_patient_id, auth.uid());
  select i.verified_at into verified from private.patient_identity i
  where i.patient_id = dossier.patient_id and i.verified_by = auth.uid()
    and i.verified_at >= dossier.association_requested_at;
  if not found then
    raise exception 'Identité non vérifiée' using errcode = '42501';
  end if;
  insert into private.doctor_patients(patient_id, doctor_id, approved_by, is_active)
  values (dossier.patient_id, dossier.doctor_id, auth.uid(), true);
  update private.patient_onboarding
  set identity_verified_at = verified,
      approved_at = pg_catalog.clock_timestamp(), approved_by = auth.uid()
  where id = dossier.id;
  return dossier.patient_id;
end;
$$;

revoke all on function private.cardio_lock_patient_association(uuid, uuid),
  public.cardio_issue_patient_association_invite(uuid),
  public.cardio_request_patient_association(uuid),
  public.cardio_view_patient_cin(uuid, uuid),
  public.cardio_verify_patient_identity(uuid),
  public.cardio_approve_patient_association(uuid)
from public, anon, authenticated, service_role;
grant execute on function public.cardio_view_patient_cin(uuid, uuid) to service_role;
grant execute on function public.cardio_issue_patient_association_invite(uuid),
  public.cardio_request_patient_association(uuid),
  public.cardio_verify_patient_identity(uuid),
  public.cardio_approve_patient_association(uuid) to authenticated;

create or replace function public.cardio_patient_association_pending()
returns boolean language sql stable security definer set search_path = ''
as $$
  select exists (
    select 1 from private.patient_onboarding o
    join public.account_roles p on p.user_id = o.patient_id
    where o.patient_id = auth.uid() and p.role = 'patient' and p.is_active
      and o.association_requested_at is not null and o.approved_at is null
  );
$$;

create or replace function public.cardio_secretary_association_requests()
returns jsonb language sql stable security definer set search_path = ''
as $$
  select public.cardio_secretary_requests() || coalesce(
    (select pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
      'request_id', o.id, 'patient_id', o.patient_id,
      'patient_name', coalesce(u.raw_user_meta_data ->> 'name', 'Patient'),
      'verified_at', o.association_requested_at,
      'identity_verified', i.verified_at >= o.association_requested_at,
      'status', case when o.approved_at is null then 'pending' else 'accepted' end
    ) order by o.association_requested_at desc)
    from private.patient_onboarding o
    join private.patient_identity i on i.patient_id = o.patient_id
    join auth.users u on u.id = o.patient_id
    join private.doctor_secretaries ds on ds.secretary_id = o.created_by
      and ds.doctor_id = o.doctor_id
    join public.account_roles s on s.user_id = ds.secretary_id
    join public.account_roles d on d.user_id = ds.doctor_id
    join public.account_roles p on p.user_id = o.patient_id
    where o.created_by = auth.uid() and ds.is_active
      and s.role = 'secretary' and s.is_active
      and d.role = 'doctor' and d.is_active and p.role = 'patient' and p.is_active
      and o.account_activated_at is not null and o.association_requested_at is not null),
    '[]'::jsonb);
$$;

revoke all on function public.cardio_patient_association_pending(),
  public.cardio_secretary_association_requests()
from public, anon, authenticated, service_role;
grant execute on function public.cardio_patient_association_pending(),
  public.cardio_secretary_association_requests() to authenticated;

notify pgrst, 'reload schema';
