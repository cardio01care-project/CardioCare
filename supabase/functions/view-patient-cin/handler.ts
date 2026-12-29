import { revealPatientCin } from "../_shared/patient_cin.ts";

const uuid = /^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/i;

export async function viewPatientCin(
  request: Request,
  config: { url: string; anon: string; service: string; key: string },
  transport: typeof fetch = fetch,
): Promise<Response> {
  const reply = (status: number, body: object) =>
    Response.json(body, { status, headers: { "Cache-Control": "no-store" } });
  if (request.method !== "POST") return reply(405, {});
  const authorization = request.headers.get("Authorization") ?? "";
  if (!/^Bearer \S+$/i.test(authorization)) return reply(401, {});
  try {
    const body = await request.json();
    if (typeof body?.patient_id !== "string" || !uuid.test(body.patient_id) ||
        Object.keys(body).length !== 1) return reply(400, {});
    const auth = await transport(config.url + "/auth/v1/user", {
      headers: { apikey: config.anon, Authorization: authorization },
      redirect: "error",
      signal: AbortSignal.timeout(10000),
    });
    if (!auth.ok) return reply(auth.status >= 500 ? 503 : 401, {});
    const actor = await auth.json();
    if (typeof actor.id !== "string" || !uuid.test(actor.id) ||
        !actor.email_confirmed_at) return reply(401, {});
    const view = await transport(config.url + "/rest/v1/rpc/cardio_view_patient_cin", {
      method: "POST",
      headers: {
        apikey: config.service, Authorization: "Bearer " + config.service,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({ p_patient_id: body.patient_id, p_actor: actor.id }),
      redirect: "error",
      signal: AbortSignal.timeout(10000),
    });
    if (!view.ok) return reply(view.status >= 500 ? 503 : 403, {});
    const rows = await view.json();
    if (!Array.isArray(rows) || rows.length !== 1) return reply(403, {});
    const { cin_encrypted, request_id } = rows[0];
    const cin = await revealPatientCin(cin_encrypted, request_id, config.key);
    return reply(200, { cin });
  } catch {
    return reply(503, {});
  }
}
