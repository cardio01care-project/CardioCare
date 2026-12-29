import { createAutonomousPatient } from "./handler.ts";

Deno.serve((req) =>
  createAutonomousPatient(req, {
    supabaseUrl: Deno.env.get("SUPABASE_URL") ?? "",
    serviceKey: Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
    enabled: Deno.env.get("CARDIOCARE_ENABLE_LOCAL_AUTONOMOUS") === "true",
  })
);
