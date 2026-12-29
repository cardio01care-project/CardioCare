import {
  identityDigest,
  identityReferenceDigest,
  normalizeIdentity,
  randomHex,
} from "../_shared/patient_identity.ts";
import { normalizeCin, protectPatientCin } from "../_shared/patient_cin.ts";

export interface CreationConfig {
  supabaseUrl: string;
  anonKey: string;
  serviceKey: string;
  secret: string;
  cinEncryptionKey?: string;
  cinHmacKey?: string;
  mailKey?: string;
  mailSender?: string;
}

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

export async function createPatient(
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

  let phase = "configuration";
  function unavailable(reason: string, upstreamStatus?: number) {
    console.warn(JSON.stringify({
      event: "create_patient_unavailable",
      phase,
      reason,
      upstream_status: upstreamStatus,
    }));
    return json(503, {
      error: "Operation non confirmee",
      code: phase === "auth_create" || phase === "role_confirmation"
        ? "patient_creation_unconfirmed"
        : "patient_creation_not_started",
    });
  }

  try {
    if (
      !config.supabaseUrl ||
      !config.anonKey ||
      !config.serviceKey ||
      !/^[0-9a-f]{64}$/i.test(config.secret)
    ) {
      return unavailable("invalid_configuration");
    }

    const base = config.supabaseUrl.replace(/\/$/, "");

    // Verification reelle du JWT.
    phase = "auth_lookup";
    const authResponse = await transport(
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

    if (!authResponse.ok) {
      if (authResponse.status === 401 || authResponse.status === 403) {
        return json(401, { error: "Authentification non verifiee" });
      }
      return unavailable("upstream_rejected", authResponse.status);
    }

    const actor = await authResponse.json();

    if (!isUuid(actor.id)) {
      return json(401, { error: "Authentification refusee" });
    }

    // Lecture limitee du corps HTTP.
    let body: Record<string, unknown>;

    try {
      const reader = request.body?.getReader();

      if (!reader) throw new Error("Missing body");

      const decoder = new TextDecoder();
      let text = "";
      let size = 0;

      while (true) {
        const { value, done } = await reader.read();

        if (done) break;

        size += value.byteLength;

        if (size > 4096) {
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

    const allowed = ["full_name", "cin", "email"];

    if (Object.keys(body).some((key) => !allowed.includes(key))) {
      return json(400, { error: "Champ non autorise" });
    }

    const { full_name, cin, email } = body;
    const normalizedCin = typeof cin === "string" ? normalizeCin(cin) : null;

    if (
      typeof full_name !== "string" ||
      full_name.length > 160 ||
      full_name.trim().length < 2 ||
      !normalizedCin ||
      typeof email !== "string" ||
      email.length > 254 ||
      !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email.trim())
    ) {
      return json(400, { error: "Donnees invalides" });
    }

    phase = "identity_preparation";
    const requestId = crypto.randomUUID();
    const code = randomHex(16);

    const identity = normalizeIdentity(full_name, normalizedCin, code);
    const protectedCin = await protectPatientCin(
      normalizedCin, requestId, config.cinEncryptionKey ?? "", config.cinHmacKey ?? "",
    );

    const digest = await identityDigest(
      config.secret,
      requestId,
      identity.fullName,
      identity.cin,
      code,
    );
    const referenceDigest = await identityReferenceDigest(
      config.secret,
      requestId,
      identity.fullName,
      identity.cin,
    );

    const normalizedEmail = email.trim().toLowerCase();

    const adminHeaders = {
      apikey: config.serviceKey,
      Authorization: `Bearer ${config.serviceKey}`,
      "Content-Type": "application/json",
    };

    // Cette RPC verifie le role officiel et l'association.
    phase = "staging";
    const stage = await transport(
      base + "/rest/v1/rpc/cardio_stage_patient_otp_creation",
      {
        method: "POST",
        headers: adminHeaders,
        body: JSON.stringify({
          p_request_id: requestId,
          p_secretary_id: actor.id,
          p_email: normalizedEmail,
          p_identity_digest: digest,
          p_identity_reference_digest: referenceDigest,
          p_cin_encrypted: protectedCin.encrypted,
          p_cin_hash: protectedCin.hash,
        }),
        redirect: "error",
        signal: AbortSignal.timeout(10000),
      },
    );

    if (!stage.ok) {
      const error = await stage.json().catch(() => ({}));
      if (error?.code === "P4102") {
        return json(409, { code: "patient_cin_exists" });
      }

      if (error?.code === "42501") {
        return json(403, { error: "Creation non autorisee ou indisponible" });
      }
      return unavailable(
        error?.code === "PGRST202" || error?.code === "42883"
          ? "rpc_signature_unavailable"
          : "upstream_rejected",
        stage.status,
      );
    }

    if (await stage.json() !== requestId) {
      return unavailable("unexpected_request_id", stage.status);
    }

    // Mot de passe initial aleatoire, jamais communique.
    const temporaryPassword = randomHex(32) + "Aa9!";

    phase = "auth_create";
    const created = await transport(
      base + "/auth/v1/admin/users",
      {
        method: "POST",
        headers: adminHeaders,
        body: JSON.stringify({
          email: normalizedEmail,
          password: temporaryPassword,
          email_confirm: false,
          user_metadata: {
            name: identity.fullName,
          },
          app_metadata: {
            cardiocare_patient_request: requestId,
            cardio_patient_activation_flow: "email-otp-v1",
          },
        }),
        redirect: "error",
        signal: AbortSignal.timeout(15000),
      },
    );

    if (!created.ok) {
      const error = await created.json().catch(() => ({}));

      const duplicate = error?.error_code === "email_exists" ||
        error?.error_code === "user_already_exists";

      if (duplicate) return json(409, { error: "Creation non confirmee" });
      return unavailable("upstream_rejected", created.status);
    }

    const patient = await created.json();

    if (
      !isUuid(patient.id) ||
      patient.app_metadata?.cardiocare_patient_request !== requestId
    ) {
      return unavailable("unexpected_auth_response", created.status);
    }

    // Confirmation du role officiel, jamais user_metadata.
    phase = "role_confirmation";
    const verification = await transport(
      base + "/rest/v1/account_roles" +
        "?select=user_id,role,is_active" +
        "&user_id=eq." + patient.id,
      {
        headers: adminHeaders,
        redirect: "error",
        signal: AbortSignal.timeout(10000),
      },
    );

    if (!verification.ok) {
      return unavailable("upstream_rejected", verification.status);
    }

    const roles = await verification.json();

    if (
      !Array.isArray(roles) ||
      roles.length !== 1 ||
      roles[0]?.user_id !== patient.id ||
      roles[0].role !== "patient" ||
      roles[0].is_active !== false
    ) {
      return unavailable("unexpected_role", verification.status);
    }

    return json(201, {
      status: "pending_identity",
      patient_id: patient.id,
      request_id: requestId,
      delivery_status: "not_requested",
    });
  } catch {
    return unavailable("request_or_response_failure");
  }
}
