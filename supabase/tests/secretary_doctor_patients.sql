-- Disposable test database only, after 202612150018. No mail or network calls.
begin;

do $$
declare
    ids uuid[] := array(
        select ('cc150018-0000-4000-8000-' || lpad(i::text, 12, '0'))::uuid
        from generate_series(1, 18) i order by i
    );
    own_request uuid := gen_random_uuid();
    other_request uuid := gen_random_uuid();
    actor uuid;
    target uuid;
    statuses jsonb;
    total integer;
    entries jsonb;
begin
    -- 1 and 4 are doctors. Assistants 2 and 3 share doctor 1.
    -- 5 has an inactive link, 16 an inactive role, 18 an inactive doctor.
    insert into auth.users(id, email, email_confirmed_at, raw_user_meta_data)
    select ids[i], 'roster-' || i || '@example.invalid', now(),
           jsonb_build_object('name', 'Fixture ' || i,
                              'full_name', case when i = 9 then 'Linked' end)
    from generate_series(1, 18) i;

    insert into public.account_roles(user_id, role, is_active)
    select ids[i], case when i in (1, 4, 17) then 'doctor'
                        when i in (2, 3, 5, 16, 18) then 'secretary'
                        else 'patient' end,
           i not in (6, 13, 16, 17)
    from generate_series(1, 18) i;

    insert into private.doctor_secretaries(secretary_id, doctor_id, is_active)
    values (ids[2], ids[1], true), (ids[3], ids[1], true),
           (ids[5], ids[1], false), (ids[16], ids[1], true),
           (ids[18], ids[17], true);

    -- 6: new, 7: activated, 8: both sources, 9: colleague's active patient,
    -- 11: colleague's pending patient, 14: old dossier, now linked elsewhere.
    insert into private.patient_onboarding(
        id, patient_id, doctor_id, created_by, account_activated_at
    ) values
        (own_request, ids[6], ids[1], ids[2], null),
        (gen_random_uuid(), ids[7], ids[1], ids[2], now()),
        (gen_random_uuid(), ids[8], ids[1], ids[2], now()),
        (other_request, ids[9], ids[1], ids[3], now()),
        (gen_random_uuid(), ids[11], ids[1], ids[3], now()),
        (gen_random_uuid(), ids[14], ids[1], ids[2], now());

    insert into private.patient_identity(patient_id, created_by, cin_encrypted, cin_hash)
    values (ids[7], ids[2], 'fixture', repeat('7', 64));

    -- 10: active without a dossier or approver. 12/13: inactive link/role.
    insert into private.doctor_patients(patient_id, doctor_id, approved_by, is_active)
    values (ids[8], ids[1], ids[2], true),
           (ids[9], ids[1], ids[3], true),
           (ids[10], ids[1], null, true),
           (ids[12], ids[1], ids[3], false),
           (ids[13], ids[1], ids[3], true),
           (ids[14], ids[4], null, true),
           (ids[15], ids[17], null, true);

    set local role authenticated;
    perform set_config('request.jwt.claim.sub', ids[2]::text, true);
    if auth.uid() is distinct from ids[2] then raise exception 'Invalid test actor'; end if;

    select count(*), jsonb_object_agg(patient_id, onboarding_status)
    into total, statuses from public.cardio_secretary_patients();
    if total <> 5 or statuses is distinct from jsonb_build_object(
        ids[6]::text, 'pending_identity', ids[7]::text, 'activated',
        ids[8]::text, 'active', ids[9]::text, 'active', ids[10]::text, 'active'
    ) then raise exception 'Wrong patient scope, duplicates or status'; end if;

    if not exists (select 1 from public.cardio_secretary_patients()
                   where patient_id = ids[6] and request_id = own_request
                     and expires_at is not null)
       or exists (select 1 from public.cardio_secretary_patients()
                  where patient_id in (ids[9], ids[10])
                    and (request_id is not null or expires_at is not null))
       or not exists (select 1 from public.cardio_secretary_patients()
                      where patient_id = ids[9] and full_name = 'Linked'
                        and email = 'roster-9@example.invalid')
       or not exists (select 1 from public.cardio_secretary_patients()
                      where patient_id = ids[10] and full_name = 'Fixture 10')
    then raise exception 'Wrong projection for owner or read-only patient'; end if;

    entries := public.cardio_secretary_association_requests();
    if jsonb_array_length(entries) <> 1
       or entries -> 0 ->> 'patient_id' is distinct from ids[7]::text
    then raise exception 'Association requests escaped creator scope'; end if;

    foreach target in array array[ids[9], ids[10], ids[11]] loop
        begin
            perform public.cardio_associate_patient(target, true);
            raise exception 'Allowed association without an owned dossier';
        exception when insufficient_privilege then null;
        end;
    end loop;
    if has_function_privilege('anon', 'public.cardio_secretary_patients()', 'EXECUTE')
       or has_function_privilege('authenticated',
          'public.cardio_rotate_patient_mail_code(uuid,uuid,text,text)', 'EXECUTE')
       or has_function_privilege('authenticated',
          'public.cardio_reissue_patient_code(uuid,uuid,text,text)', 'EXECUTE')
    then raise exception 'Unexpected RPC grants'; end if;

    perform set_config('request.jwt.claim.sub', ids[3]::text, true);
    if not exists (select 1 from public.cardio_secretary_patients()
                   where patient_id = ids[9] and request_id = other_request)
       or exists (select 1 from public.cardio_secretary_patients()
                  where patient_id in (ids[6], ids[7])
                     or (patient_id = ids[8] and request_id is not null))
    then raise exception 'Dossier ownership did not switch with the assistant'; end if;

    -- The actual one-step approval moves the patient between the two sources.
    perform set_config('request.jwt.claim.sub', ids[2]::text, true);
    perform public.cardio_associate_patient(ids[7], true);
    if (select count(*) from public.cardio_secretary_patients()) <> 5
       or not exists (select 1 from public.cardio_secretary_patients()
                      where patient_id = ids[7] and onboarding_status = 'active')
       or public.cardio_secretary_association_requests() <> '[]'::jsonb
    then raise exception 'Approval left a duplicate, stale badge or request'; end if;

    perform set_config('request.jwt.claim.sub', ids[3]::text, true);
    if not exists (select 1 from public.cardio_secretary_patients()
                   where patient_id = ids[7] and onboarding_status = 'active'
                     and request_id is null and expires_at is null)
    then raise exception 'Newly linked patient should now be read-only'; end if;

    foreach actor in array array[ids[1], ids[5], ids[6], ids[16], ids[18]] loop
        perform set_config('request.jwt.claim.sub', actor::text, true);
        if exists (select 1 from public.cardio_secretary_patients()) then
            raise exception 'Invalid role or inactive relationship has access';
        end if;
    end loop;
end $$;

rollback;
