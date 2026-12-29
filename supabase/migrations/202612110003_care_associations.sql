create table private.doctor_secretaries (
  secretary_id uuid primary key
    references public.account_roles(user_id),
  doctor_id uuid not null
    references public.account_roles(user_id),
  is_active boolean not null default false,
  created_at timestamptz not null default now(),
  check (doctor_id <> secretary_id)
);

create table private.doctor_patients (
  patient_id uuid primary key
    references public.account_roles(user_id),
  doctor_id uuid not null
    references public.account_roles(user_id),
  approved_by uuid not null
    references public.account_roles(user_id),
  is_active boolean not null default false,
  created_at timestamptz not null default now(),
  check (patient_id <> doctor_id),
  check (approved_by <> patient_id),
  check (approved_by <> doctor_id)
);

create index doctor_patients_doctor_idx
on private.doctor_patients (doctor_id, patient_id)
where is_active;

alter table private.doctor_patients
enable row level security;

alter table private.doctor_secretaries
enable row level security;

revoke all on
  private.doctor_patients,
  private.doctor_secretaries
from public, anon, authenticated, service_role;

-- Controle des droits du medecin.

create function public.cardio_doctor_can_read(
  target_patient uuid
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from private.doctor_patients link
    join public.account_roles doctor
      on doctor.user_id = link.doctor_id
    join public.account_roles patient
      on patient.user_id = link.patient_id
    where link.doctor_id = auth.uid()
      and link.patient_id = target_patient
      and link.is_active
      and doctor.role = 'doctor'
      and doctor.is_active
      and patient.role = 'patient'
      and patient.is_active
  );
$$;

revoke all on function
  public.cardio_doctor_can_read(uuid)
from public, anon, authenticated, service_role;

grant execute on function
  public.cardio_doctor_can_read(uuid)
to authenticated;

-- Invalidation des autorisations lors des changements
-- d'associations.

create function private.cardio_association_changed()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  old_data jsonb := '{}'::jsonb;
  new_data jsonb := '{}'::jsonb;
begin
  if TG_OP <> 'INSERT' then
    old_data := pg_catalog.to_jsonb(old);
  end if;

  if TG_OP <> 'DELETE' then
    new_data := pg_catalog.to_jsonb(new);
  end if;

  update public.account_roles
  set is_active = is_active
  where user_id in (
    (old_data->>'doctor_id')::uuid,
    (old_data->>'patient_id')::uuid,
    (old_data->>'secretary_id')::uuid,
    (new_data->>'doctor_id')::uuid,
    (new_data->>'patient_id')::uuid,
    (new_data->>'secretary_id')::uuid
  );

  return null;
end;
$$;

revoke all on function
  private.cardio_association_changed()
from public, anon, authenticated, service_role;

create trigger cardio_patient_link_changed
after insert or update or delete
on private.doctor_patients
for each row execute function
private.cardio_association_changed();

create trigger cardio_secretary_link_changed
after insert or update or delete
on private.doctor_secretaries
for each row execute function
private.cardio_association_changed();

-- Lecture du medecin associe.
-- Ecritures medicales conservees pour le patient proprietaire.

do $migration$
declare
  t text;
  owner_guard text := '
    patient_id = (select auth.uid())
    and exists (
      select 1 from public.account_roles r
      where r.user_id = (select auth.uid())
        and r.role = ''patient''
        and r.is_active
    )
  ';
begin
  foreach t in array array[
    'measurements',
    'alerts',
    'symptoms'
  ] loop

    execute format(
      'drop policy cardio_active_patient on public.%I',
      t
    );

    execute format(
      'create policy cardio_read_guard
       on public.%I as restrictive
       for select to authenticated
       using ((%s) or
         public.cardio_doctor_can_read(patient_id))',
      t, owner_guard
    );

    execute format(
      'create policy cardio_doctor_read
       on public.%I for select to authenticated
       using (public.cardio_doctor_can_read(patient_id))',
      t
    );

    execute format(
      'create policy cardio_insert_guard
       on public.%I as restrictive
       for insert to public with check (%s)',
      t, owner_guard
    );

    execute format(
      'create policy cardio_update_guard
       on public.%I as restrictive
       for update to public
       using (%s) with check (%s)',
      t, owner_guard, owner_guard
    );

    execute format(
      'create policy cardio_delete_guard
       on public.%I as restrictive
       for delete to public using (%s)',
      t, owner_guard
    );

  end loop;
end;
$migration$;

notify pgrst, 'reload schema';