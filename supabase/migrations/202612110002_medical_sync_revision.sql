create schema if not exists private;

create table private.medical_sync_counters (
  patient_id uuid primary key
    references auth.users(id) on delete cascade,
  last_revision bigint not null
    check (last_revision > 0)
);

revoke all on private.medical_sync_counters
from public, anon, authenticated, service_role;

create function public.cardio_assign_medical_revision()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if TG_OP = 'UPDATE' then
    if new.id is distinct from old.id
       or new.patient_id is distinct from old.patient_id then
      raise exception 'Immutable medical identity';
    end if;
  end if;

  insert into private.medical_sync_counters as counters
    (patient_id, last_revision)
  values (new.patient_id, 1)
  on conflict (patient_id)
  do update set
    last_revision = counters.last_revision + 1
  returning last_revision into new.sync_revision;

  return new;
end;
$$;

revoke all on function
  public.cardio_assign_medical_revision()
from public, anon, authenticated, service_role;

do $migration$
declare
  t text;
begin
  foreach t in array array[
    'measurements',
    'alerts',
    'symptoms'
  ] loop

    execute format(
      'alter table public.%I
       add column sync_revision bigint',
      t
    );

    execute format(
      'create trigger cardio_assign_medical_revision
       before insert or update on public.%I
       for each row execute function
       public.cardio_assign_medical_revision()',
      t
    );

    execute format(
      'update public.%I
       set sync_revision = 0',
      t
    );

    execute format(
      'alter table public.%I
       alter column sync_revision set not null',
      t
    );

    execute format(
      'alter table public.%I
       add check (sync_revision > 0)',
      t
    );

    execute format(
      'create unique index %I
       on public.%I (patient_id, sync_revision)',
      t || '_patient_revision',
      t
    );

  end loop;
end;
$migration$;

notify pgrst, 'reload schema';