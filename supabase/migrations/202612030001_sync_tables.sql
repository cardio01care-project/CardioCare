-- PROPOSITION pour le développeur backend (non appliquée par le front).
-- Tables qui reçoivent la synchronisation du téléphone
-- (lib/data/sync/supabase_remote_sync.dart).
--
-- Principes :
--  * `id` est un UUID créé sur le téléphone : l'upsert est idempotent, un
--    nouvel essai ne crée jamais de doublon ;
--  * le patient n'écrit / ne lit que ses propres lignes (RLS) ;
--  * le patient ne peut pas écrire pour un autre patient (patient_id = auth.uid()).
-- À compléter plus tard : lecture par le médecin lié et par la secrétaire,
-- selon la table de liaison patient–médecin–secrétaire (à définir).

create table if not exists public.measurements (
  id uuid primary key,
  patient_id uuid not null references auth.users(id) on delete cascade,
  bpm integer not null check (bpm between 20 and 300),
  simulated boolean not null default false,
  measured_at timestamptz not null,
  created_at timestamptz not null default now()
);
create index if not exists measurements_patient_time
  on public.measurements (patient_id, measured_at desc);

create table if not exists public.alerts (
  id uuid primary key,
  patient_id uuid not null references auth.users(id) on delete cascade,
  patient_name text not null default '',
  type text not null,
  severity text not null check (severity in ('normal', 'attention', 'critical')),
  bpm integer,
  duration_s integer not null default 0,
  rule text,
  low integer,
  high integer,
  status text not null default 'sent'
    check (status in ('sent', 'seen', 'inProgress', 'handled')),
  note text,
  position text,
  simulated boolean not null default false,
  occurred_at timestamptz not null,
  created_at timestamptz not null default now()
);
create index if not exists alerts_patient_time
  on public.alerts (patient_id, occurred_at desc);

create table if not exists public.symptoms (
  id uuid primary key,
  patient_id uuid not null references auth.users(id) on delete cascade,
  symptoms jsonb not null,
  comment text not null default '',
  alert_id uuid,
  noted_at timestamptz not null,
  created_at timestamptz not null default now()
);
create index if not exists symptoms_patient_time
  on public.symptoms (patient_id, noted_at desc);

alter table public.measurements enable row level security;
alter table public.alerts enable row level security;
alter table public.symptoms enable row level security;

-- Le téléphone fait `upsert(...).select('id')` : il faut INSERT, SELECT, UPDATE.
do $$
declare t text;
begin
  foreach t in array array['measurements', 'alerts', 'symptoms'] loop
    execute format('drop policy if exists %I_owner_select on public.%I', t, t);
    execute format('drop policy if exists %I_owner_insert on public.%I', t, t);
    execute format('drop policy if exists %I_owner_update on public.%I', t, t);
    execute format('create policy %I_owner_select on public.%I for select to authenticated using (patient_id = auth.uid())', t, t);
    execute format('create policy %I_owner_insert on public.%I for insert to authenticated with check (patient_id = auth.uid())', t, t);
    execute format('create policy %I_owner_update on public.%I for update to authenticated using (patient_id = auth.uid()) with check (patient_id = auth.uid())', t, t);
  end loop;
end $$;
