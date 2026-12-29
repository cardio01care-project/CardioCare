import { normalizePatientEmail } from "../_shared/patient_identity.ts";

import type { CreationConfig } from "../create-patient/handler.ts";
import { maskPatientEmail } from "../_shared/patient_code_mail.ts";

function json(status: number, body: object): Response {
  return Response.json(body, {
    status,
    headers: { "Cache-Control": "no-store" },
  });
}

function isUuid(value: unknown): value is string {
  return typeof value === "string" &&
    /^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/i
      .test(value);
}

async function readBody(request: Request): Promise<unknown> {
  const reader = request.body?.getReader();
  if (!reader) throw new Error("Missing body");

  const chunks: Uint8Array[] = [];
  let size = 0;

  while (true) {
    const { done, value } = await reader.read();
    if (done) break;

    size += value.byteLength;

    if (size > 4096) {
      await reader.cancel();
      throw new Error("Request too large");
    }

    chunks.push(value);
  }

  const bytes = new Uint8Array(size);
  let offset = 0;

  for (const chunk of chunks) {
    bytes.set(chunk, offset);
    offset += chunk.byteLength;
  }

  return JSON.parse(new TextDecoder().decode(bytes));
}

export async function reissuePatientCode(
  request: Request,
  config: CreationConfig,
  transport: typeof fetch = fetch,
): Promise<Response> {
  if (request.method !== "POST") {
    return json(405, { error: "Method not allowed" });
  }

  const authorization = request.headers.get("Authorization") ?? "";

  if (!/^Bearer \S+$/i.test(authorization)) {
    return json(401, {
      error: "Authentification requise",
    });
  }

  let phase = "configuration";
  function unavailable(reason: string, upstreamStatus?: number) {
    console.warn(JSON.stringify({
      event: "patient_code_reissue_unavailable",
      phase,
      reason,
      upstream_status: upstreamStatus,
    }));
    return json(503, {
      error: "Service indisponible",
      code: "reissue_not_started",
    });
  }

  if (
    !config.supabaseUrl ||
    !config.anonKey ||
    !config.serviceKey
  ) {
    return unavailable("invalid_configuration");
  }

  const base = config.supabaseUrl.replace(/\/$/, "");
  try {
    phase = "auth_lookup";
    // Verification du compte par Supabase Auth.
    const auth = await transport(
      base + "/auth/v1/user",
      {
        headers: {
          apikey: config.anonKey,
          Authorization: authorization,
        },
        redirect: "error",
        signal: AbortSignal.timeout(10000),
      },
    );

    if (!auth.ok) {
      if (auth.status === 401 || auth.status === 403) {
        return json(401, { error: "Authentification non verifiee" });
      }
      return unavailable("upstream_rejected", auth.status);
    }

    const actor = await auth.json();

    if (!isUuid(actor.id) || !actor.email_confirmed_at) {
      return json(401, {
        error: "Compte non verifie",
      });
    }

    // Validation stricte des informations.
    let body: Record<string, unknown>;

    try {
      const parsed = await readBody(request);

      if (
        !parsed ||
        typeof parsed !== "object" ||
        Array.isArray(parsed)
      ) {
        throw new Error("Invalid body");
      }

      body = parsed as Record<string, unknown>;
    } catch {
      return json(400, {
        error: "Informations invalides",
      });
    }

    const { request_id } = body;

    if (
      !isUuid(request_id) || Object.keys(body).length !== 1
    ) {
      return json(400, {
        error: "Dossier invalide",
      });
    }

    const serviceHeaders = {
      apikey: config.serviceKey,
      Authorization: `Bearer ${config.serviceKey}`,
      "Content-Type": "application/json",
    };

    phase = "dossier_lookup";
    const lookup = new URL(base + "/rest/v1/rpc/cardio_secretary_patients");
    lookup.searchParams.set("select", "patient_id");
    lookup.searchParams.set("request_id", "eq." + request_id.toLowerCase());
    const dossierResponse = await transport(lookup.toString(), {
      headers: { apikey: config.anonKey, Authorization: authorization },
      redirect: "error",
      signal: AbortSignal.timeout(10000),
    });
    if (!dossierResponse.ok) {
      return unavailable("upstream_rejected", dossierResponse.status);
    }
    const dossiers = await dossierResponse.json();
    const patientId = Array.isArray(dossiers) && dossiers.length === 1
      ? dossiers[0]?.patient_id
      : null;
    if (!isUuid(patientId)) {
      return json(403, { code: "reissue_not_eligible" });
    }

    // Recherche du dossier autorise.
    phase = "context";
    const contextResponse = await transport(
      base + "/rest/v1/rpc/cardio_patient_code_context",
      {
        method: "POST",
        headers: serviceHeaders,
        body: JSON.stringify({
          p_secretary_id: actor.id,
          p_patient_id: patientId,
        }),
        redirect: "error",
        signal: AbortSignal.timeout(10000),
      },
    );

    if (!contextResponse.ok) {
      const error = await contextResponse.json().catch(() => null);
      return unavailable(
        error?.code === "PGRST202" ? "rpc_signature_unavailable" : "upstream_rejected",
        contextResponse.status,
      );
    }

    const requestId = await contextResponse.json();

    if (!isUuid(requestId)) {
      return json(403, {
        error: "Reedition non autorisee",
        code: "reissue_not_eligible",
      });
    }

    if (request_id.toLowerCase() !== requestId.toLowerCase()) {
      return json(409, {
        error: "Dossier selectionne incorrect",
        code: "request_mismatch",
      });
    }

    const recipientResponse = await transport(
      base + "/auth/v1/admin/users/" + patientId.toLowerCase(),
      { headers: serviceHeaders, redirect: "error", signal: AbortSignal.timeout(8000) },
    );
    if (!recipientResponse.ok) {
      return unavailable("recipient_lookup_failed", recipientResponse.status);
    }
    const account = await recipientResponse.json();
    const recipient = normalizePatientEmail(account?.email);
    if (account?.id !== patientId.toLowerCase() || !recipient) {
      return json(400, { code: "patient_email_missing" });
    }

    if (account.app_metadata?.cardio_patient_activation_flow !== "email-otp-v1" ||
        account.app_metadata?.cardiocare_patient_request !== requestId) {
      return json(403, { code: "reissue_not_eligible" });
    }

    phase = "auth_otp";
    let delivery = "provider_failed";
    try {
      const otp = await transport(base + "/auth/v1/otp", {
        method: "POST",
        headers: { apikey: config.anonKey, "Content-Type": "application/json" },
        body: JSON.stringify({ email: recipient, create_user: false }),
        redirect: "error",
        signal: AbortSignal.timeout(10000),
      });
      await otp.body?.cancel();
      if (otp.status === 429) return json(429, { code: "otp_rate_limited" });
      if (otp.ok) delivery = "sent";
    } catch (error) {
      if (error instanceof DOMException && error.name === "TimeoutError") {
        delivery = "timeout";
      }
    }
    return json(200, {
      status: "pending_identity",
      patient_id: patientId.toLowerCase(),
      request_id: requestId,
      delivery_status: delivery,
      masked_email: maskPatientEmail(recipient),
    });
  } catch {
    return unavailable("request_or_response_failure");
  }
}
