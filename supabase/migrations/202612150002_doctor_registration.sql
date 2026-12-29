create table private.doctor_applications (
  user_id uuid primary key references auth.users(id) on delete restrict,
  email text not null check (email = lower(btrim(email)) and char_length(email) between 3 and 254),
  full_name text not null check (char_length(full_name) between 2 and 120),
  specialty text not null check (char_length(specialty) between 1 and 120),
  order_number text not null check (char_length(order_number) between 1 and 64),
  requested_at timestamptz not null default now(),
  email_verified_at timestamptz,
  approved_at timestamptz,
  check (approved_at is null or email_verified_at is not null)
);

alter table private.doctor_applications enable row level security;
revoke all on private.doctor_applications from public, anon, authenticated, service_role;

create table private.doctor_application_staging (
  id uuid primary key default gen_random_uuid(),
  email text not null check (email = lower(btrim(email)) and char_length(email) between 3 and 254),
  full_name text not null check (char_length(full_name) between 2 and 120),
  specialty text not null check (char_length(specialty) between 1 and 120),
  order_number text not null check (char_length(order_number) between 1 and 64),
  expires_at timestamptz not null default (now() + interval '10 minutes')
);
create index doctor_application_staging_expiry_idx
  on private.doctor_application_staging (expires_at);
alter table private.doctor_application_staging enable row level security;
revoke all on private.doctor_application_staging from public, anon, authenticated, service_role;

create function public.cardio_stage_doctor_application(
  p_email text, p_full_name text, p_specialty text, p_order_number text
) returns uuid language plpgsql security definer set search_path = ''
as $$
declare
  staged_id uuid;
begin
  delete from private.doctor_application_staging where id in (
    select id from private.doctor_application_staging
    where expires_at < pg_catalog.statement_timestamp()
    order by expires_at limit 100 for update skip locked
  );
  insert into private.doctor_application_staging(email, full_name, specialty, order_number)
    values (p_email, p_full_name, p_specialty, p_order_number) returning id into staged_id;
  return staged_id;
end;
$$;

create function private.cardio_stage_doctor_application()
returns trigger language plpgsql security definer set search_path = ''
as $$
declare
  staged private.doctor_application_staging%rowtype;
begin
  if new.raw_app_meta_data->>'cardio_request' is distinct from 'pending_doctor' then
    return new;
  end if;
  if tg_op = 'UPDATE' then
    if old.raw_app_meta_data->>'cardio_request' = 'pending_doctor' then
      return new;
    end if;
  end if;

  delete from private.doctor_application_staging
  where id = (new.raw_app_meta_data->>'cardio_doctor_application')::uuid
    and email = pg_catalog.lower(pg_catalog.btrim(new.email))
    and expires_at > pg_catalog.statement_timestamp()
  returning * into staged;
  if not found then
    raise exception 'Doctor application unavailable' using errcode = '42501';
  end if;

  insert into public.account_roles(user_id, role, is_active)
    values (new.id, 'doctor', false);
  insert into private.doctor_applications(user_id, email, full_name, specialty, order_number)
    values (new.id, staged.email, staged.full_name, staged.specialty, staged.order_number);
  return new;
end;
$$;

revoke all on function private.cardio_stage_doctor_application()
  from public, anon, authenticated, service_role;

create trigger cardio_stage_doctor_application
after insert or update of raw_app_meta_data on auth.users
for each row execute function private.cardio_stage_doctor_application();

create table private.doctor_registration_limits (
  bucket text not null check (bucket ~ '^[0-9a-f]{64}$'),
  window_start timestamptz not null,
  attempts integer not null check (attempts between 1 and 31),
  primary key (bucket, window_start)
);
create index doctor_registration_limits_window_idx
  on private.doctor_registration_limits (window_start);
alter table private.doctor_registration_limits enable row level security;
revoke all on private.doctor_registration_limits from public, anon, authenticated, service_role;

create function public.cardio_consume_doctor_registration_attempt(
  p_ip_bucket text, p_email_bucket text
) returns boolean language plpgsql security definer set search_path = ''
as $$
declare
  current_window timestamptz := pg_catalog.date_bin(
    interval '15 minutes', pg_catalog.statement_timestamp(),
    timestamptz '2000-01-01 00:00:00+00'
  );
  used integer;
begin
  if p_ip_bucket is null or p_email_bucket is null
     or p_ip_bucket = p_email_bucket
     or p_ip_bucket !~ '^[0-9a-f]{64}$'
     or p_email_bucket !~ '^[0-9a-f]{64}$' then
    return false;
  end if;
  delete from private.doctor_registration_limits
  where (bucket, window_start) in (
    select bucket, window_start from private.doctor_registration_limits
    where window_start < current_window - interval '15 minutes'
    order by window_start limit 100 for update skip locked
  );
  insert into private.doctor_registration_limits as limits values (p_ip_bucket, current_window, 1)
  on conflict (bucket, window_start)
    do update set attempts = least(limits.attempts + 1, 31)
  returning attempts into used;
  if used > 30 then return false; end if;
  insert into private.doctor_registration_limits as limits values (p_email_bucket, current_window, 1)
  on conflict (bucket, window_start)
    do update set attempts = least(limits.attempts + 1, 6)
  returning attempts into used;
  return used <= 5;
end;
$$;

create function public.cardio_pending_doctor_application(p_email text)
returns uuid language sql stable security definer set search_path = ''
as $$
  select case when count(*) = 1 then (array_agg(d.user_id))[1] end
  from private.doctor_applications d
  join auth.users u on u.id = d.user_id
  join public.account_roles r on r.user_id = d.user_id
  where d.email = p_email and pg_catalog.lower(pg_catalog.btrim(u.email)) = d.email
    and d.email_verified_at is null and d.approved_at is null
    and r.role = 'doctor' and not r.is_active;
$$;

create function public.cardio_verify_doctor_application_email(p_user_id uuid, p_email text)
returns boolean language plpgsql security definer set search_path = ''
as $$
begin
  perform 1 from auth.users
  where id = p_user_id and email_confirmed_at is not null
    and pg_catalog.lower(pg_catalog.btrim(email)) = p_email
  for share;
  if not found then return false; end if;

  update private.doctor_applications
  set email_verified_at = pg_catalog.clock_timestamp()
  where user_id = p_user_id and email = p_email
    and email_verified_at is null and approved_at is null
    and exists (
      select 1 from public.account_roles
      where user_id = p_user_id and role = 'doctor' and not is_active
    );
  return found;
end;
$$;

create function public.cardio_approve_doctor_application(p_user_id uuid)
returns boolean language plpgsql security invoker set search_path = ''
as $$
declare
  verified_email text;
begin
  select pg_catalog.lower(pg_catalog.btrim(email)) into verified_email
  from auth.users where id = p_user_id and email_confirmed_at is not null for share;
  if not found then return false; end if;

  perform 1 from private.doctor_applications
  where user_id = p_user_id and email = verified_email
    and email_verified_at is not null and approved_at is null
  for update;
  if not found then return false; end if;

  update public.account_roles set is_active = true
  where user_id = p_user_id and role = 'doctor' and not is_active;
  if not found then return false; end if;

  update private.doctor_applications
  set approved_at = pg_catalog.clock_timestamp() where user_id = p_user_id;
  return true;
end;
$$;

revoke all on function public.cardio_consume_doctor_registration_attempt(text,text),
  public.cardio_stage_doctor_application(text,text,text,text),
  public.cardio_pending_doctor_application(text),
  public.cardio_verify_doctor_application_email(uuid,text),
  public.cardio_approve_doctor_application(uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.cardio_consume_doctor_registration_attempt(text,text),
  public.cardio_stage_doctor_application(text,text,text,text),
  public.cardio_pending_doctor_application(text),
  public.cardio_verify_doctor_application_email(uuid,text) to service_role;

notify pgrst, 'reload schema';
