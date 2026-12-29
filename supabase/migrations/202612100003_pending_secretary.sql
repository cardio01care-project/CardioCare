-- Provenance only. This request never grants access to a doctor's patients.
create table private.pending_secretaries (
  user_id uuid primary key references auth.users(id),
  requested_by uuid not null references auth.users(id),
  requested_at timestamptz not null default now(),
  check (user_id <> requested_by)
);
alter table private.pending_secretaries enable row level security;
revoke all on private.pending_secretaries from public, anon, authenticated, service_role;

-- GoTrue may write app metadata by UPDATE during the creation transaction.
-- Only the trusted admin API can
-- supply raw_app_meta_data. Never derive this marker from user metadata.
create or replace function private.stage_cardio_secretary() returns trigger
language plpgsql security definer set search_path = '' as $$
declare doctor uuid;
begin
  if new.raw_app_meta_data->>'cardio_request' is distinct from 'pending_secretary' then
    return new;
  end if;
  if tg_op = 'UPDATE' then
    if old.raw_app_meta_data->>'cardio_request' = 'pending_secretary' then
      return new;
    end if;
  end if;
  doctor := (new.raw_app_meta_data->>'requested_by')::uuid;
  perform 1 from public.account_roles
    where user_id = doctor and role = 'doctor' and is_active for update;
  if not found then
    raise exception 'Unauthorized provisioning' using errcode='42501';
  end if;
  insert into public.account_roles(user_id,role,is_active)
    values(new.id,'secretary',false);
  insert into private.pending_secretaries(user_id,requested_by)
    values(new.id,doctor);
  return new;
end $$;
revoke all on function private.stage_cardio_secretary() from public,anon,authenticated;
create or replace trigger cardio_stage_secretary after insert or update of raw_app_meta_data on auth.users
for each row execute function private.stage_cardio_secretary();
