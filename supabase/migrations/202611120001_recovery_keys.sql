create schema if not exists private;
create extension if not exists pgcrypto with schema extensions;
create table private.recovery_keys (
  user_id uuid primary key references auth.users(id) on delete cascade,
  fingerprint bytea not null,
  failures integer not null default 0,
  locked_until timestamptz
);
revoke all on private.recovery_keys from public, anon, authenticated;
alter table private.recovery_keys enable row level security;

create function public.issue_recovery_key(regenerate boolean default false)
returns text language plpgsql security definer set search_path = '' as $$
declare
  uid uuid := auth.uid();
  secret text := upper(encode(extensions.gen_random_bytes(12), 'hex'));
begin
  if uid is null then raise exception 'Authentication required'; end if;
  insert into private.recovery_keys (user_id, fingerprint)
    values (uid, extensions.digest(uid::text || secret, 'sha256'))
    on conflict (user_id) do update set fingerprint = excluded.fingerprint,
      failures = 0, locked_until = null where regenerate;
  if not found then return null; end if;
  return rtrim(regexp_replace(secret, '(.{4})', '\1-', 'g'), '-');
end $$;
revoke all on function public.issue_recovery_key(boolean) from public, anon;
grant execute on function public.issue_recovery_key(boolean) to authenticated;

create function public.claim_recovery_key(login text, supplied text, replacement text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  uid uuid;
  k private.recovery_keys%rowtype;
  attempts integer;
begin
  select id into uid from auth.users where lower(email) = lower(trim(login));
  select * into k from private.recovery_keys where user_id = uid for update;
  if not found or k.locked_until > now() then return null; end if;
  if k.fingerprint <> extensions.digest(uid::text || supplied, 'sha256') then
    attempts := (case when k.locked_until is null then k.failures else 0 end) + 1;
    update private.recovery_keys set failures = attempts,
      locked_until = case when attempts >= 5 then now() + interval '1 hour' end
      where user_id = uid;
    return null;
  end if;
  update private.recovery_keys set fingerprint = extensions.digest(uid::text || replacement, 'sha256'),
    failures = 0, locked_until = null where user_id = uid;
  return uid;
end $$;
revoke all on function public.claim_recovery_key(text,text,text) from public, anon, authenticated;
grant execute on function public.claim_recovery_key(text,text,text) to service_role;

create function public.restore_recovery_key(uid uuid, reserved text, original text)
returns void language sql security definer set search_path = '' as $$
  update private.recovery_keys set fingerprint = extensions.digest(uid::text || original, 'sha256')
  where user_id = uid and fingerprint = extensions.digest(uid::text || reserved, 'sha256');
$$;
revoke all on function public.restore_recovery_key(uuid,text,text) from public, anon, authenticated;
grant execute on function public.restore_recovery_key(uuid,text,text) to service_role;
