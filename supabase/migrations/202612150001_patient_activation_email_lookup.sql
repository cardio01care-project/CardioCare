create table private.patient_activation_limits (
  bucket text not null check (bucket ~ '^[0-9a-f]{64}$'),
  window_start timestamptz not null,
  attempts integer not null check (attempts between 1 and 31),
  primary key (bucket, window_start)
);

create index patient_activation_limits_window_idx
  on private.patient_activation_limits (window_start);

alter table private.patient_activation_limits enable row level security;
revoke all on private.patient_activation_limits
  from public, anon, authenticated, service_role;

create function public.cardio_consume_patient_activation_attempt(
  p_email_ip_bucket text, p_ip_bucket text
) returns boolean
language plpgsql security definer set search_path = ''
as $$
declare
  current_window timestamptz := pg_catalog.date_bin(
    interval '15 minutes', pg_catalog.statement_timestamp(),
    timestamptz '2000-01-01 00:00:00+00'
  );
  pair_attempts integer;
  ip_attempts integer;
begin
  if p_email_ip_bucket is null or p_ip_bucket is null
     or p_email_ip_bucket = p_ip_bucket
     or p_email_ip_bucket !~ '^[0-9a-f]{64}$'
     or p_ip_bucket !~ '^[0-9a-f]{64}$' then
    return false;
  end if;

  delete from private.patient_activation_limits
  where (bucket, window_start) in (
    select bucket, window_start from private.patient_activation_limits
    where window_start < current_window - interval '15 minutes'
    order by window_start
    limit 100 for update skip locked
  );

  insert into private.patient_activation_limits as limits
    (bucket, window_start, attempts)
  values (p_ip_bucket, current_window, 1)
  on conflict (bucket, window_start)
    do update set attempts = least(limits.attempts + 1, 31)
  returning attempts into ip_attempts;

  if ip_attempts > 30 then
    return false;
  end if;

  insert into private.patient_activation_limits as limits
    (bucket, window_start, attempts)
  values (p_email_ip_bucket, current_window, 1)
  on conflict (bucket, window_start)
    do update set attempts = least(limits.attempts + 1, 6)
  returning attempts into pair_attempts;

  return pair_attempts <= 5;
end;
$$;

create function public.cardio_resolve_patient_onboarding(
  p_email text, p_patient_id uuid
) returns uuid
language sql stable security definer set search_path = ''
as $$
  select case when count(*) = 1
                 and bool_and(candidate.eligible)
              then (array_agg(candidate.id))[1] end
  from (
    select o.id, (
      (p_patient_id is null or o.patient_id = p_patient_id)
      and o.activated_at is null
      and o.expires_at > pg_catalog.statement_timestamp()
      and r.role = 'patient'
      and not r.is_active
    ) as eligible
    from private.patient_onboarding o
    join auth.users u on u.id = o.patient_id
    join public.account_roles r on r.user_id = o.patient_id
    where p_email is not null and char_length(p_email) between 3 and 254
      and pg_catalog.lower(pg_catalog.btrim(u.email)) = p_email
    limit 2
  ) candidate;
$$;

create function public.cardio_verify_patient_identity_for_email(
  p_email text, p_request_id uuid, p_identity_reference_digest text,
  p_identity_digest text, p_activation_digest text
) returns boolean
language plpgsql security definer set search_path = ''
as $$
declare
  credentials private.patient_onboarding_credentials%rowtype;
begin
  if p_request_id is null or p_identity_digest is null
     or p_identity_reference_digest is null or p_activation_digest is null
     or p_identity_digest !~ '^[0-9a-f]{64}$'
     or p_identity_reference_digest !~ '^[0-9a-f]{64}$'
     or p_activation_digest !~ '^[0-9a-f]{64}$' then
    return false;
  end if;

  perform u.id
  from auth.users u
  join private.patient_onboarding o on o.patient_id = u.id
  where o.id = p_request_id
    and pg_catalog.lower(pg_catalog.btrim(u.email)) = p_email
  for share of u;
  if not found then return false; end if;

  perform id from private.patient_onboarding
  where id = p_request_id for update;
  if not found
     or public.cardio_resolve_patient_onboarding(p_email, null)
        is distinct from p_request_id then
    return false;
  end if;

  select * into credentials from private.patient_onboarding_credentials
  where request_id = p_request_id for update;
  if not found then return false; end if;

  -- Only verified knowledge of the original identity can consume a dossier attempt.
  -- On legacy dossiers, the existing full digest is the sole proof available.
  if credentials.identity_reference_digest is null then
    if credentials.identity_digest <> pg_catalog.decode(p_identity_digest, 'hex')
    then return false; end if;
  elsif credentials.identity_reference_digest <>
        pg_catalog.decode(p_identity_reference_digest, 'hex') then
    return false;
  end if;

  return public.cardio_verify_patient_identity(
    p_request_id, p_identity_digest, p_activation_digest
  );
end;
$$;

revoke all on function public.cardio_consume_patient_activation_attempt(text,text),
  public.cardio_resolve_patient_onboarding(text,uuid),
  public.cardio_verify_patient_identity_for_email(text,uuid,text,text,text)
  from public, anon, authenticated, service_role;

grant execute on function public.cardio_consume_patient_activation_attempt(text,text),
  public.cardio_resolve_patient_onboarding(text,uuid),
  public.cardio_verify_patient_identity_for_email(text,uuid,text,text,text)
  to service_role;

notify pgrst, 'reload schema';
