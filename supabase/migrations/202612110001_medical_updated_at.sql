-- Server-side timestamps for medical synchronization.

create function public.cardio_stamp_medical_row()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
begin
  new.updated_at := pg_catalog.clock_timestamp();
  return new;
end;
$$;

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
       add column updated_at timestamptz
       not null default now()',
      t
    );

    execute format(
      'create trigger cardio_stamp_medical_row
       before insert or update on public.%I
       for each row
       execute function public.cardio_stamp_medical_row()',
      t
    );

    execute format(
      'create index %I on public.%I
       (patient_id, updated_at, id)',
      t || '_patient_updated_id',
      t
    );

  end loop;
end;
$migration$;

revoke all on function
  public.cardio_stamp_medical_row()
from public, anon, authenticated, service_role;

notify pgrst, 'reload schema';