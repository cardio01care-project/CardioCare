-- Keep owner + active-patient RLS. No medical writer until verified
-- associations exist. Never grant table-wide UPDATE to the shared client role.
revoke all on public.alerts from public, anon, authenticated;
revoke insert (status, note), update (status, note)
  on public.alerts from public, anon, authenticated;
alter table public.alerts alter column status set default 'sent',
  alter column note drop default;
grant select on public.alerts to authenticated;
grant insert (id, patient_id, patient_name, type, severity, bpm, duration_s,
              rule, low, high, position, simulated, occurred_at, created_at),
      update (id, patient_id, patient_name, type, severity, bpm, duration_s,
              rule, low, high, position, simulated, occurred_at, created_at)
  on public.alerts to authenticated;
-- PostgREST merge on id updates only submitted columns. Fail closed on
-- inherited grants or unexpected privileged membership.
do $$
declare actor text; col text;
begin
  foreach actor in array array['anon','authenticated'] loop
    foreach col in array array['status','note'] loop
      if has_column_privilege(actor,'public.alerts',col,'INSERT,UPDATE')
         or has_table_privilege(actor,'public.alerts','DELETE,TRUNCATE') then
        raise exception 'Unexpected alert privileges for %', actor;
      end if;
    end loop;
  end loop;
end $$;
notify pgrst, 'reload schema';
