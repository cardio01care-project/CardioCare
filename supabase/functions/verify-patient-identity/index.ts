import { verifyPatientIdentity } from "../_shared/patient_identity.ts";

// Configure only a single-IP header that the ingress overwrites on every request.
const trustedIpHeader = Deno.env.get("PATIENT_ACTIVATION_CLIENT_IP_HEADER");

Deno.serve((request) =>
  verifyPatientIdentity(request, {
    supabaseUrl: Deno.env.get("SUPABASE_URL") ?? "",
    serviceKey: Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
    secret: Deno.env.get("PATIENT_ONBOARDING_SECRET") ?? "",
  }, fetch, trustedIpHeader ? request.headers.get(trustedIpHeader) : null)
);
