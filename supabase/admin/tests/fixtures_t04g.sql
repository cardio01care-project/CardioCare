-- Disposable T04-G schema. Do not apply to an existing project database.
CREATE SCHEMA auth;
CREATE SCHEMA private;
CREATE TABLE auth.users (
  id uuid PRIMARY KEY,
  email text,
  email_confirmed_at timestamptz,
  phone_confirmed_at timestamptz,
  last_sign_in_at timestamptz
);
CREATE TABLE public.account_roles (
  user_id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE RESTRICT,
  role text NOT NULL CHECK (role IN ('patient', 'doctor', 'secretary')),
  is_active boolean NOT NULL DEFAULT false,
  permissions_version bigint NOT NULL DEFAULT 1 CHECK (permissions_version > 0)
);
CREATE TABLE public.measurements (
  patient_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE
);
CREATE TABLE public.alerts (
  patient_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE
);
CREATE TABLE public.symptoms (
  patient_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE
);
CREATE TABLE private.recovery_keys (
  user_id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE
);
CREATE TABLE private.medical_sync_counters (
  patient_id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE
);
CREATE TABLE private.autonomous_patient_enrollment (
  user_id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE
);
CREATE TABLE private.pending_secretaries (
  user_id uuid PRIMARY KEY REFERENCES auth.users(id),
  requested_by uuid NOT NULL REFERENCES auth.users(id)
);
CREATE TABLE private.doctor_patients (
  patient_id uuid PRIMARY KEY REFERENCES public.account_roles(user_id),
  doctor_id uuid NOT NULL REFERENCES public.account_roles(user_id),
  approved_by uuid NOT NULL REFERENCES public.account_roles(user_id),
  is_active boolean NOT NULL DEFAULT false
);
CREATE TABLE private.doctor_secretaries (
  secretary_id uuid PRIMARY KEY REFERENCES public.account_roles(user_id),
  doctor_id uuid NOT NULL REFERENCES public.account_roles(user_id),
  is_active boolean NOT NULL DEFAULT false
);
CREATE TABLE private.patient_onboarding (
  id uuid PRIMARY KEY,
  patient_id uuid NOT NULL UNIQUE REFERENCES public.account_roles(user_id),
  doctor_id uuid NOT NULL REFERENCES public.account_roles(user_id),
  created_by uuid NOT NULL REFERENCES public.account_roles(user_id),
  approved_by uuid REFERENCES public.account_roles(user_id)
);
CREATE TABLE private.patient_onboarding_credentials (
  request_id uuid PRIMARY KEY REFERENCES private.patient_onboarding(id)
);
CREATE TABLE private.patient_creation_staging (
  request_id uuid PRIMARY KEY,
  secretary_id uuid NOT NULL REFERENCES public.account_roles(user_id),
  email text NOT NULL
);

-- IDs 01–19 are scenario accounts. 20 and 21 are association fixtures.
INSERT INTO auth.users (id, email, email_confirmed_at, last_sign_in_at)
SELECT ('00000000-0000-4000-8000-0000000000' || lpad(n::text, 2, '0'))::uuid,
       'fixture-' || n || '@example.invalid',
       CASE WHEN n = 3 THEN now() END,
       CASE WHEN n = 4 THEN now() END
FROM generate_series(1, 21) AS fixture(n);

INSERT INTO public.account_roles (user_id, role, is_active)
SELECT id,
       CASE email WHEN 'fixture-20@example.invalid' THEN 'doctor'
                  WHEN 'fixture-21@example.invalid' THEN 'secretary'
                  WHEN 'fixture-10@example.invalid' THEN 'secretary'
                  ELSE 'patient' END,
       email IN ('fixture-2@example.invalid', 'fixture-20@example.invalid', 'fixture-21@example.invalid')
FROM auth.users;

INSERT INTO public.measurements VALUES ('00000000-0000-4000-8000-000000000005');
INSERT INTO public.alerts VALUES ('00000000-0000-4000-8000-000000000006');
INSERT INTO public.symptoms VALUES ('00000000-0000-4000-8000-000000000007');
INSERT INTO private.doctor_patients VALUES (
  '00000000-0000-4000-8000-000000000008',
  '00000000-0000-4000-8000-000000000020',
  '00000000-0000-4000-8000-000000000021', false
);
INSERT INTO private.doctor_secretaries VALUES (
  '00000000-0000-4000-8000-000000000010',
  '00000000-0000-4000-8000-000000000020', false
);
INSERT INTO private.patient_onboarding (id, patient_id, doctor_id, created_by)
VALUES
  ('00000000-0000-4000-9000-000000000009', '00000000-0000-4000-8000-000000000009',
   '00000000-0000-4000-8000-000000000020', '00000000-0000-4000-8000-000000000021'),
  ('00000000-0000-4000-9000-000000000011', '00000000-0000-4000-8000-000000000011',
   '00000000-0000-4000-8000-000000000020', '00000000-0000-4000-8000-000000000021');
INSERT INTO private.patient_onboarding_credentials VALUES ('00000000-0000-4000-9000-000000000011');
INSERT INTO private.patient_creation_staging VALUES (
  '00000000-0000-4000-9000-000000000012',
  '00000000-0000-4000-8000-000000000021',
  'Fixture-12@EXAMPLE.INVALID'
);
