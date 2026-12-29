import { protectPatientCin } from "../functions/_shared/patient_cin.ts";
import { viewPatientCin } from "../functions/view-patient-cin/handler.ts";

const config = {
  url: "https://fixture.invalid", anon: "fixture-anon",
  service: "fixture-service", key: "ab".repeat(32),
};
const patient = "11111111-1111-4111-8111-111111111111";
const actor = "22222222-2222-4222-8222-222222222222";
const dossier = "33333333-3333-4333-8333-333333333333";

for (const [authorized, cin] of [[true, "AB12345"], [true, "123"], [false, "AB12345"]] as const) {
  Deno.test(`CIN audité : ${authorized ? "assistant autorisé" : "accès refusé"} (${cin.length} caractères)`, async () => {
    const fixture = await protectPatientCin(cin, dossier, config.key, "cd".repeat(32));
    const mock: typeof fetch = async (input, init) => {
      const path = new URL(String(input)).pathname;
      if (path === "/auth/v1/user") {
        return Response.json({ id: actor, email_confirmed_at: "2026-01-01" });
      }
      if (path !== "/rest/v1/rpc/cardio_view_patient_cin" ||
          new Headers(init?.headers).get("Authorization") !== "Bearer fixture-service" ||
          JSON.parse(String(init?.body)).p_actor !== actor) {
        throw new Error("Unexpected upstream request");
      }
      return authorized
        ? Response.json([{ request_id: dossier, cin_encrypted: fixture.encrypted }])
        : Response.json({}, { status: 403 });
    };
    const response = await viewPatientCin(new Request(config.url, {
      method: "POST", headers: { Authorization: "Bearer fixture-session" },
      body: JSON.stringify({ patient_id: patient }),
    }), config, mock);
    const result = await response.json();
    if (response.status !== (authorized ? 200 : 403) ||
        result.cin !== (authorized ? cin : undefined) ||
        response.headers.get("Cache-Control") !== "no-store") {
      throw new Error("Unexpected CIN response");
    }
  });
}
