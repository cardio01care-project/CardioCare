import { activatePatient } from "./handler.ts";

Deno.serve((request) =>
  activatePatient(request, {
    supabaseUrl: Deno.env.get("SUPABASE_URL") ?? "",
    anonKey: Deno.env.get("SUPABASE_ANON_KEY") ?? "",
    serviceKey: Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
    secret: Deno.env.get("PATIENT_ONBOARDING_SECRET") ?? "",
  })
);
