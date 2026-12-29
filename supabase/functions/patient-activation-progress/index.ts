import { patientActivationProgress } from "./handler.ts";

Deno.serve((request) =>
  patientActivationProgress(request, {
    supabaseUrl: Deno.env.get("SUPABASE_URL") ?? "",
    serviceKey: Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
    secret: Deno.env.get("PATIENT_ONBOARDING_SECRET") ?? "",
  })
);
