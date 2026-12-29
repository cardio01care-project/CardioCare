alter table private.pending_secretaries
add column password_set_at timestamptz,
add column activated_at timestamptz;

create function private.cardio_secretary_password_changed()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if new.raw_app_meta_data->>'cardio_secretary_flow' = 'email-v1'
       and old.email_confirmed_at is not null
       and new.email_confirmed_at is not null
       and new.encrypted_password is not null
       and new.encrypted_password <> ''
       and new.encrypted_password
           is distinct from old.encrypted_password
    then
        update private.pending_secretaries
        set password_set_at = pg_catalog.clock_timestamp()
        where user_id = new.id
          and activated_at is null;
    end if;

    return new;
end;
$$;

revoke all on function
private.cardio_secretary_password_changed()
from public, anon, authenticated, service_role;

create trigger cardio_secretary_password_changed
after update of encrypted_password on auth.users
for each row execute function
private.cardio_secretary_password_changed();

create function public.cardio_activate_secretary()
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
    uid uuid := auth.uid();
    req private.pending_secretaries%rowtype;
begin
    if uid is null then
        return false;
    end if;

    perform 1
    from auth.users
    where id = uid
      and email_confirmed_at is not null
      and (banned_until is null or banned_until <= now())
      and raw_app_meta_data->>'cardio_secretary_flow' = 'email-v1'
    for update;

    if not found then
        return false;
    end if;

    select * into req
    from private.pending_secretaries
    where user_id = uid
    for update;

    if not found
       or req.password_set_at is null
       or req.password_set_at < req.requested_at
       or req.activated_at is not null
    then
        return false;
    end if;

    perform 1
    from public.account_roles
    where user_id = req.requested_by
      and role = 'doctor'
      and is_active
    for update;

    if not found then
        return false;
    end if;

    perform 1
    from public.account_roles
    where user_id = uid
      and role = 'secretary'
      and not is_active
    for update;

    if not found then
        return false;
    end if;

    insert into private.doctor_secretaries (
        secretary_id, doctor_id, is_active
    )
    values (uid, req.requested_by, true);

    update public.account_roles
    set is_active = true
    where user_id = uid;

    update private.pending_secretaries
    set activated_at = pg_catalog.clock_timestamp()
    where user_id = uid;

    return true;
end;
$$;

revoke all on function
public.cardio_activate_secretary()
from public, anon, authenticated, service_role;

grant execute on function
public.cardio_activate_secretary()
to authenticated;

notify pgrst, 'reload schema';