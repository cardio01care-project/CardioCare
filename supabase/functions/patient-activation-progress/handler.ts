import { activationDigest } from "../_shared/patient_identity.ts";

interface ProgressConfig {
  supabaseUrl: string;
  serviceKey: string;
  secret: string;
}

function json(status: number, body: object): Response {
  return Response.json(body, {
    status,
    headers: { "Cache-Control": "no-store" },
  });
}

export async function patientActivationProgress(
  request: Request,
  config: ProgressConfig,
  transport: typeof fetch = fetch,
): Promise<Response> {
  if (request.method !== "POST") {
    return json(405, { error: "Method not allowed" });
  }

  try {
    const reader = request.body?.getReader();

    if (!reader) {
      return json(400, { error: "Demande invalide" });
    }

    const decoder = new TextDecoder();
    let size = 0;
    let text = "";

    while (true) {
      const { done, value } = await reader.read();
      if (done) break;

      size += value.byteLength;

      if (size > 2048) {
        await reader.cancel();
        return json(413, { error: "Requete trop grande" });
      }

      text += decoder.decode(value, { stream: true });
    }

    text += decoder.decode();

    let body: Record<string, unknown>;

    try {
      body = JSON.parse(text);
    } catch {
      return json(400, { error: "Demande invalide" });
    }

    if (
      !body || typeof body !== "object" ||
      Array.isArray(body)
    ) {
      return json(400, { error: "Demande invalide" });
    }

    const allowed = [
      "request_id",
      "email",
      "activation_token",
    ];

    if (
      Object.keys(body).some(
        (key) => !allowed.includes(key),
      )
    ) {
      return json(400, { error: "Champ non autorise" });
    }

    const {
      request_id,
      email,
      activation_token,
    } = body;

    if (
      typeof request_id !== "string" ||
      !/^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/i
        .test(request_id) ||
      typeof email !== "string" ||
      email.length > 254 ||
      !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email.trim()) ||
      typeof activation_token !== "string" ||
      !/^[0-9a-f]{64}$/.test(activation_token)
    ) {
      return json(400, { error: "Demande invalide" });
    }

    if (
      !config.supabaseUrl || !config.serviceKey ||
      !/^[0-9a-f]{64}$/i.test(config.secret)
    ) {
      return json(503, { error: "Service indisponible" });
    }

    const id = request_id.toLowerCase();

    const digest = await activationDigest(
      config.secret,
      id,
      activation_token,
    );

    const result = await transport(
      config.supabaseUrl.replace(/\/$/, "") +
        "/rest/v1/rpc/cardio_patient_activation_progress",
      {
        method: "POST",
        headers: {
          apikey: config.serviceKey,
          Authorization: `Bearer ${config.serviceKey}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({
          p_request_id: id,
          p_email: email.trim().toLowerCase(),
          p_activation_digest: digest,
        }),
        redirect: "error",
        signal: AbortSignal.timeout(10000),
      },
    );

    if (!result.ok) {
      return json(503, { error: "Service indisponible" });
    }

    const status = await result.json();

    if (
      ![
        "pending_approval",
        "email_required",
        "password_required",
        "ready",
        "unavailable",
      ].includes(status)
    ) {
      return json(503, { error: "Statut inconnu" });
    }

    return json(200, { status });
  } catch {
    return json(503, { error: "Service indisponible" });
  }
}
