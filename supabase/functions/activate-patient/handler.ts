import {
  activationDigest,
  normalizePatientEmail,
  resolvePatientOnboarding,
} from "../_shared/patient_identity.ts";

import type { CreationConfig } from "../create-patient/handler.ts";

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

export async function activatePatient(
  request: Request,
  config: CreationConfig,
  transport: typeof fetch = fetch,
): Promise<Response> {
  if (request.method !== "POST") {
    return json(405, { error: "Method not allowed" });
  }

  const authorization = request.headers.get("Authorization") ?? "";

  if (!/^Bearer \S+$/i.test(authorization)) {
    return json(401, { error: "Authentification requise" });
  }

  try {
    if (
      !config.supabaseUrl ||
      !config.anonKey ||
      !config.serviceKey ||
      !/^[0-9a-f]{64}$/i.test(config.secret)
    ) {
      return json(503, { error: "Service indisponible" });
    }

    const base = config.supabaseUrl.replace(/\/$/, "");

    // Verification du JWT par Supabase Auth.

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
      return json(
        auth.status === 401 || auth.status === 403 ? 401 : 503,
        { error: "Authentification non verifiee" },
      );
    }

    const user = await auth.json();

    if (!isUuid(user.id)) {
      return json(401, { error: "Authentification refusee" });
    }

    const email = normalizePatientEmail(user.email);
    if (!user.email_confirmed_at || !email) {
      return json(403, { error: "Activation refusee" });
    }

    // Lecture limitee de la requete.

    let body: Record<string, unknown>;

    try {
      const reader = request.body?.getReader();

      if (!reader) throw new Error("Missing body");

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
      body = JSON.parse(text);

      if (
        !body || typeof body !== "object" ||
        Array.isArray(body)
      ) {
        throw new Error("Invalid body");
      }
    } catch {
      return json(400, { error: "Donnees invalides" });
    }

    // Aucun patient_id ni mot de passe accepte du client.

    const allowed = ["request_id", "activation_token"];

    if (Object.keys(body).some((key) => !allowed.includes(key))) {
      return json(400, { error: "Champ non autorise" });
    }

    const { request_id, activation_token } = body;

    if (
      (request_id !== undefined && !isUuid(request_id)) ||
      typeof activation_token !== "string" ||
      !/^[0-9a-f]{64}$/.test(activation_token)
    ) {
      return json(400, { error: "Donnees invalides" });
    }

    const requestId = await resolvePatientOnboarding(config, transport, email, user.id);
    if (!requestId || (isUuid(request_id) && request_id.toLowerCase() !== requestId)) {
      return json(403, { error: "Activation refusee" });
    }

    const digest = await activationDigest(
      config.secret,
      requestId,
      activation_token,
    );

    // Le patient_id provient uniquement du JWT verifie.
    // Le serveur SQL reverifie toutes les conditions.

    const result = await transport(
      base + "/rest/v1/rpc/cardio_complete_patient_activation",
      {
        method: "POST",
        headers: {
          apikey: config.serviceKey,
          Authorization: `Bearer ${config.serviceKey}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({
          p_request_id: requestId,
          p_patient_id: user.id,
          p_activation_digest: digest,
        }),
        redirect: "error",
        signal: AbortSignal.timeout(15000),
      },
    );

    if (!result.ok) {
      return json(503, { error: "Activation non confirmee" });
    }

    if (await result.json() !== true) {
      return json(403, { error: "Activation refusee" });
    }

    return json(200, {
      status: "activated",
    });
  } catch {
    return json(503, { error: "Service indisponible" });
  }
}
