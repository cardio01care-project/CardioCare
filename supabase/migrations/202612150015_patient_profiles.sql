-- A row exists only after all required fields have been validated.
create table public.patient_profiles (
  patient_id uuid primary key references public.account_roles(user_id) on delete cascade,
  birth_date date not null check (isfinite(birth_date) and
    birth_date <= (now() at time zone 'Africa/Casablanca')::date),
  sex text not null check (sex in ('Homme', 'Femme')),
  phone text not null check (phone ~ '^[+]?[0-9]{8,15}$'),
  conditions text not null check (conditions ~ '[^[:space:]]' and char_length(conditions) <= 1000)
);

alter table public.patient_profiles enable row level security;
revoke all on public.patient_profiles from public, anon, authenticated;
grant select, insert, update on public.patient_profiles to authenticated;

-- WITH CHECK defaults to the same expression for this ALL policy.
create policy patient_own_profile on public.patient_profiles
for all to authenticated using (
  patient_id = (select auth.uid()) and exists (
    select 1 from public.account_roles r
    where r.user_id = (select auth.uid()) and r.role = 'patient' and r.is_active
  )
);

-- Doctors receive age rather than the birth date through the existing roster.
create or replace function public.cardio_doctor_patients()
returns jsonb language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'patient_id', l.patient_id,
    'name', coalesce(nullif(trim(u.raw_user_meta_data ->> 'full_name'), ''),
                     nullif(trim(u.raw_user_meta_data ->> 'name'), '')),
    'age', extract(year from age((now() at time zone 'Africa/Casablanca')::date,
                                 p.birth_date))::integer,
    'sex', p.sex, 'phone', p.phone, 'conditions', p.conditions
  ) order by l.patient_id), '[]'::jsonb)
  from private.doctor_patients l
  join auth.users u on u.id = l.patient_id
  left join public.patient_profiles p on p.patient_id = l.patient_id
  where auth.uid() is not null and l.doctor_id = auth.uid()
    and public.cardio_doctor_can_read(l.patient_id)
$$;

revoke all on function public.cardio_doctor_patients() from public, anon;
grant execute on function public.cardio_doctor_patients() to authenticated;
notify pgrst, 'reload schema';
