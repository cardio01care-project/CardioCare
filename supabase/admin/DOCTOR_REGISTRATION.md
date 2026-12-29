# Validation manuelle d’une candidature Médecin

Procédure réservée au SQL Editor de **CardioCare-Test** et à un administrateur
habilité, après application approuvée de la migration `202612150002`.

1. Lire la liste des candidatures. Vérifier l’identité et le numéro d’inscription
   auprès de l’Ordre avant toute approbation.

   ```sql
   SELECT user_id, full_name, specialty, order_number, email, requested_at,
          email_verified_at
   FROM private.doctor_applications
   WHERE approved_at IS NULL
   ORDER BY requested_at;
   ```

2. Pour la seule candidature contrôlée, exécuter la requête suivante avec son
   UUID. Une réponse `true` confirme l’approbation. Une réponse `false` indique
   que les conditions de l’approbation ne sont pas réunies.

   ```sql
   SELECT public.cardio_approve_doctor_application('<UUID vérifié>'::uuid);
   ```

3. Confirmer l’état du compte pour le même UUID.

   ```sql
   SELECT r.role, r.is_active, r.permissions_version, d.approved_at
   FROM public.account_roles r
   JOIN private.doctor_applications d ON d.user_id = r.user_id
   WHERE r.user_id = '<UUID vérifié>'::uuid;
   ```

   Valeurs attendues : `doctor`, `true`, une version d’autorisation incrémentée
   et une date d’approbation. L’accès médical dépend ensuite des associations
   Patient–Médecin existantes.

Avant l’essai Cloud, confirmer l’en-tête IP que la passerelle écrase
systématiquement, puis configurer `DOCTOR_REGISTRATION_CLIENT_IP_HEADER` et
`DOCTOR_REGISTRATION_RATE_SECRET` (clé aléatoire de 32 octets encodés en
hexadécimal). Configurer la livraison OTP et vérifier que les deux modèles Auth
concernés affichent le code. L’inscription renvoie un accusé générique et traite
l’envoi en arrière-plan. Cet accusé ne confirme pas la livraison.
