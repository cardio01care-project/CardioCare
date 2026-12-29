-- GoTrue can populate trusted app_metadata after the initial auth.users insert.
-- Enrollment occurs only on insertion or first server-controlled marker transition.
create or replace function private.cardio_autonomous_enroll()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.raw_app_meta_data ->> 'cardio_autonomous_flow' is distinct from 'email-v1' then
    return new;
  end if;
  if TG_OP = 'UPDATE' then
    if old.raw_app_meta_data ->> 'cardio_autonomous_flow' = 'email-v1' then
      return new;
    end if;
    if old.raw_app_meta_data ? 'cardio_autonomous_flow' then
      raise exception 'Unexpected enrollment marker transition' using errcode = '42501';
    end if;
  end if;
  if new.email is null or pg_catalog.btrim(new.email) = ''
     or new.email_confirmed_at is not null
     or new.raw_app_meta_data ? 'cardiocare_patient_request'
     or new.raw_app_meta_data ? 'cardio_request'
     or new.raw_app_meta_data ? 'cardio_secretary_flow'
     or (new.banned_until is not null and new.banned_until > pg_catalog.now())
     or exists (select 1 from public.account_roles r where r.user_id = new.id)
     or exists (select 1 from private.autonomous_patient_enrollment e where e.user_id = new.id)
  then
    raise exception 'Invalid autonomous enrollment' using errcode = '42501';
  end if;
  insert into public.account_roles(user_id, role, is_active)
  values (new.id, 'patient', false);
  insert into private.autonomous_patient_enrollment(user_id, email)
  values (new.id, pg_catalog.lower(pg_catalog.btrim(new.email)));
  return new;
end;
$$;
revoke all on function private.cardio_autonomous_enroll() from public, anon, authenticated, service_role;
drop trigger cardio_autonomous_enroll on auth.users;
create trigger cardio_autonomous_enroll after insert or update of raw_app_meta_data on auth.users
for each row execute function private.cardio_autonomous_enroll();
notify pgrst, 'reload schema';
