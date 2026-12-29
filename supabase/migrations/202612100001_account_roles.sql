-- Candidate locale uniquement. Avant application, inventorier les profils,
-- grants, vues, RPC et policies distants. Adapter si une autorité existe déjà.
-- Après 202612030001. Préparer la reprise vérifiée des comptes et coordonner
-- la bascule client/serveur : sans ligne active les accès patient seront refusés.
-- Exécuter la migration entière dans une transaction du runner.
-- Échec volontaire si la table existe ou si une table attendue manque.

create table public.account_roles (
  user_id uuid primary key references auth.users(id) on delete restrict,
  role text not null check (role in ('patient', 'doctor', 'secretary')),
  is_active boolean not null default false,
  permissions_version bigint not null default 1 check (permissions_version > 0),
  updated_at timestamptz not null default now()
);

-- Même une modification administrative sans changement de rôle peut
-- invalider les autorisations locales (futures associations, par exemple).
create function public.cardio_stamp_role() returns trigger
language plpgsql security invoker set search_path = '' as $$
begin
  if TG_OP = 'INSERT' then
    new.permissions_version := 1;
  else
    if new.user_id is distinct from old.user_id then
      raise exception 'Immutable account identity';
    end if;
    new.permissions_version := old.permissions_version + 1;
  end if;
  new.updated_at := pg_catalog.clock_timestamp();
  return new;
end;
$$;
revoke all on function public.cardio_stamp_role() from public, anon, authenticated, service_role;
create trigger cardio_stamp_role before insert or update on public.account_roles
for each row execute function public.cardio_stamp_role();

alter table public.account_roles enable row level security;
revoke all on public.account_roles from public, anon, authenticated, service_role;
grant select on public.account_roles to authenticated, service_role;
grant insert (user_id, role, is_active), update (role, is_active)
  on public.account_roles to service_role;
-- service_role est exclusivement serveur et contourne RLS dans Supabase.
-- Aucun endpoint générique d'attribution. Vérifier l'acteur et imposer
-- le rôle cible côté serveur. Suspendre par UPDATE, conserver la version.
create policy read_own_active_role on public.account_roles
  for select to authenticated
  using (user_id = (select auth.uid()) and is_active);

-- Garde supplémentaire en ET avec les policies permissives owner existantes.
-- Aucun accès médecin ou secrétaire aux dossiers avant les associations.
-- Ne donne aucun nouveau droit. Les champs cliniques des alertes nécessitent
-- encore des restrictions dédiées avant ouverture des écritures réelles.
do $migration$
declare
  t text;
begin
  foreach t in array array['measurements', 'alerts', 'symptoms'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format($policy$
      create policy cardio_active_patient on public.%I
      as restrictive for all to public
      using (patient_id = (select auth.uid()) and exists (
        select 1 from public.account_roles r
        where r.user_id = (select auth.uid()) and r.is_active and r.role = 'patient'
      ))
      with check (patient_id = (select auth.uid()) and exists (
        select 1 from public.account_roles r
        where r.user_id = (select auth.uid()) and r.is_active and r.role = 'patient'
      ))
    $policy$, t);
  end loop;
end;
$migration$;

/*
Recette SQL manuelle uniquement sur Supabase local jetable, après migrations.
Créer trois utilisateurs Auth fictifs A, B, C via le banc de test.
En administrateur, attribuer patient actif à A, patient inactif à B,
aucune ligne à C. Insérer une mesure témoin par compte avec son UUID.
Pour chaque scénario remplacer les paramètres, ouvrir une transaction neuve
et terminer par ROLLBACK, y compris après erreur attendue.

BEGIN;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"<UUID>","role":"authenticated","user_metadata":{"role":"doctor"}}', true);
SELECT auth.uid(); -- vérifier le sujet avant les assertions
SELECT user_id, role FROM public.account_roles;
SELECT patient_id FROM public.measurements;
ROLLBACK;

Attendu A : uniquement A, patient et sa mesure. B et C : zéro ligne.
Répéter avec metadata secretary, puis pour alerts et symptoms avec témoins.
Dans le même contexte, une commande par transaction :
UPDATE public.account_roles SET role='doctor' WHERE user_id=auth.uid();
UPDATE public.account_roles SET role='secretary' WHERE user_id=auth.uid();
UPDATE public.account_roles SET is_active=true WHERE user_id='<B>';
INSERT INTO public.account_roles(user_id,role,is_active) VALUES ('<C>','doctor',true);
DELETE FROM public.account_roles WHERE user_id=auth.uid();
Toutes doivent échouer (42501). Vérifier les lignes comme administrateur.
Tester aussi anon (aucune lecture), insertion de mesure pour autrui (refus),
insertion propre A (succès avec grants métier), B/C (refus).
Comme serveur, suspendre A : version +1, même JWT désormais sans lecture
ni écriture médicale. Réactiver : version +1. Vérifier rôle invalide (23514),
doublon (23505), utilisateur inconnu (23503). Contrôler les grants effectifs.
Tester séparément create-secretary avec A/B/C : attendre 403 après durcissement
de la fonction. La migration seule ne protège pas les appels admin existants.
*/
