import { isIP } from "node:net";

const encoder = new TextEncoder();
const uuid = /^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/i;

export function randomHex(bytes = 32): string {
  return Array.from(
    crypto.getRandomValues(new Uint8Array(bytes)),
    (value) => value.toString(16).padStart(2, "0"),
  ).join("");
}

export function normalizeIdentity(
  fullName: string,
  cin: string,
  code: string,
) {
  return {
    fullName: fullName.normalize("NFKC")
      .trim().replace(/\s+/g, " ").toUpperCase(),
    cin: cin.trim().toUpperCase(),
    code: code.trim().toLowerCase(),
  };
}

export async function fingerprint(
  secret: string,
  values: string[],
): Promise<string> {
  if (!/^[0-9a-f]{64}$/i.test(secret)) {
    throw new Error("Invalid server secret");
  }

  const raw = Uint8Array.from(
    secret.match(/../g)!,
    (value) => parseInt(value, 16),
  );

  const key = await crypto.subtle.importKey(
    "raw",
    raw,
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );

  const result = await crypto.subtle.sign(
    "HMAC",
    key,
    encoder.encode(JSON.stringify(values)),
  );

  return Array.from(
    new Uint8Array(result),
    (value) => value.toString(16).padStart(2, "0"),
  ).join("");
}

export async function identityDigest(
  secret: string,
  requestId: string,
  fullName: string,
  cin: string,
  code: string,
) {
  const identity = normalizeIdentity(fullName, cin, code);

  return fingerprint(secret, [
    "cardiocare.identity.v1",
    requestId.toLowerCase(),
    identity.fullName,
    identity.cin,
    identity.code,
  ]);
}

export function activationDigest(
  secret: string,
  requestId: string,
  token: string,
) {
  return fingerprint(secret, [
    "cardiocare.activation.v1",
    requestId.toLowerCase(),
    token,
  ]);
}

export function patientMailCodeDigest(secret: string, requestId: string, code: string) {
  return fingerprint(secret, [
    "cardiocare.patient-mail-code.v1",
    requestId.toLowerCase(),
    code.trim().toLowerCase(),
  ]);
}

export interface IdentityConfig {
  supabaseUrl: string;
  serviceKey: string;
  secret: string;
}

export function normalizePatientEmail(value: unknown): string | null {
  if (typeof value !== "string") return null;
  const email = value.trim().toLowerCase();
  return email.length <= 254 && /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)
    ? email
    : null;
}

async function identityRpc(
  config: IdentityConfig,
  transport: typeof fetch,
  name: string,
  parameters: Record<string, unknown>,
): Promise<unknown> {
  const response = await transport(
    config.supabaseUrl.replace(/\/$/, "") + "/rest/v1/rpc/" + name,
    {
      method: "POST",
      headers: {
        apikey: config.serviceKey,
        Authorization: "Bearer " + config.serviceKey,
        "Content-Type": "application/json",
      },
      body: JSON.stringify(parameters),
      redirect: "error",
      signal: AbortSignal.timeout(8000),
    },
  );
  if (!response.ok) throw new Error("Patient identity RPC failed");
  return await response.json();
}

export async function resolvePatientOnboarding(
  config: IdentityConfig,
  transport: typeof fetch,
  email: string,
  patientId: string | null,
): Promise<string | null> {
  const result = await identityRpc(
    config, transport, "cardio_resolve_patient_onboarding",
    { p_email: email, p_patient_id: patientId },
  );
  if (result === null) return null;
  if (typeof result !== "string" || !uuid.test(result)) {
    throw new Error("Unexpected patient identity RPC response");
  }
  return result.toLowerCase();
}

function normalizedIp(raw: string | null): string | null {
  const value = raw?.trim() ?? "";
  const version = isIP(value);
  if (version === 4) return value;
  if (version !== 6 || value.includes("%")) return null;
  return new URL("http://[" + value + "]").hostname;
}

function json(status: number, body: object): Response {
  return Response.json(body, {
    status,
    headers: {
      "Cache-Control": "no-store",
    },
  });
}

export async function verifyPatientIdentity(
  request: Request,
  config: IdentityConfig,
  transport: typeof fetch = fetch,
  trustedIp: string | null = null,
): Promise<Response> {
  if (request.method !== "POST") {
    return json(405, { error: "Method not allowed" });
  }

  let body: Record<string, unknown>;

  try {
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
        return json(413, { error: "Request too large" });
      }

      chunks.push(value);
    }

    const bytes = new Uint8Array(size);
    let offset = 0;

    for (const chunk of chunks) {
      bytes.set(chunk, offset);
      offset += chunk.byteLength;
    }

    body = JSON.parse(new TextDecoder().decode(bytes));

    if (
      !body || typeof body !== "object" ||
      Array.isArray(body)
    ) {
      throw new Error("Invalid body");
    }
  } catch {
    return json(400, { error: "Verification refusee" });
  }

  const {
    full_name,
    cin,
    code,
  } = body;
  const email = normalizePatientEmail(body.email);

  if (
    !email ||
    Object.keys(body).some((key) =>
      !["email", "full_name", "cin", "code"].includes(key)
    ) ||
    typeof full_name !== "string" ||
    full_name.length < 2 ||
    full_name.length > 160 ||
    typeof cin !== "string" ||
    !/^[a-zA-Z0-9]{3,20}$/.test(cin.trim()) ||
    typeof code !== "string" ||
    !/^[0-9a-f]{32}$/i.test(code.trim())
  ) {
    return json(400, { error: "Verification refusee" });
  }

  try {
    const ip = normalizedIp(trustedIp);
    if (!config.supabaseUrl || !config.serviceKey || !ip) {
      throw new Error("Missing server configuration");
    }

    const [emailIpBucket, ipBucket] = await Promise.all([
      fingerprint(config.secret, ["cardiocare.activation.rate.email-ip.v1", email, ip]),
      fingerprint(config.secret, ["cardiocare.activation.rate.ip.v1", ip]),
    ]);
    const allowed = await identityRpc(
      config, transport, "cardio_consume_patient_activation_attempt",
      { p_email_ip_bucket: emailIpBucket, p_ip_bucket: ipBucket },
    );
    if (allowed !== true) return json(400, { error: "Verification refusee" });

    const id = await resolvePatientOnboarding(config, transport, email, null);
    if (!id) return json(400, { error: "Verification refusee" });

    const identity = await identityDigest(
      config.secret,
      id,
      full_name,
      cin,
      code,
    );

    const token = randomHex();

    const proof = await activationDigest(
      config.secret,
      id,
      token,
    );

    const verified = await identityRpc(
      config, transport, "cardio_verify_patient_identity_for_email",
      {
        p_email: email,
        p_request_id: id,
        p_identity_reference_digest: await identityReferenceDigest(
          config.secret, id, full_name, cin,
        ),
        p_identity_digest: identity,
        p_activation_digest: proof,
        p_code_digest: await patientMailCodeDigest(config.secret, id, code),
      },
    );

    if (verified !== true) {
      return json(400, { error: "Verification refusee" });
    }

    return json(200, {
      status: "pending_approval",
      request_id: id,
      activation_token: token,
    });
  } catch {
    return json(503, { error: "Service indisponible" });
  }
}

/**
 * Immutable HMAC identity reference.
 */
export async function identityReferenceDigest(
  secret: string,
  requestId: string,
  fullName: string,
  cin: string,
): Promise<string> {
  const identity = normalizeIdentity(fullName, cin, "");

  return fingerprint(secret, [
    "identity-reference:v1",
    requestId.toLowerCase(),
    identity.fullName,
    identity.cin,
  ]);
}
