import { registerDoctor } from "./handler.ts";

declare const EdgeRuntime: { waitUntil(work: Promise<unknown>): void };

// This header must be overwritten by the gateway on every request.
const ipHeader = Deno.env.get("DOCTOR_REGISTRATION_CLIENT_IP_HEADER");

Deno.serve((request) =>
  registerDoctor(request, {
    url: Deno.env.get("SUPABASE_URL") ?? "",
    publicKey: Deno.env.get("SUPABASE_ANON_KEY") ?? "",
    serviceKey: Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
    rateSecret: Deno.env.get("DOCTOR_REGISTRATION_RATE_SECRET") ?? "",
  }, ipHeader ? request.headers.get(ipHeader) : null, (work) => EdgeRuntime.waitUntil(work))
);
