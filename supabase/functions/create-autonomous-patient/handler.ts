export type AutonomousConfig = {
  supabaseUrl: string;
  serviceKey: string;
  enabled: boolean;
};

function json(status: number, body: Record<string, string>): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      "Content-Type": "application/json",
      "Cache-Control": "no-store",
    },
  });
}

async function smallBody(req: Request): Promise<unknown> {
  const reader = req.body?.getReader();
  if (!reader) throw new Error("Missing body");
  const decoder = new TextDecoder("utf-8", { fatal: true });
  let size = 0;
  let text = "";
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      size += value.byteLength;
      if (size > 2048) {
        await reader.cancel();
        throw new Error("Body too large");
      }
      text += decoder.decode(value, { stream: true });
    }
    return JSON.parse(text + decoder.decode());
  } finally {
    reader.releaseLock();
  }
}

function randomPassword(): string {
  return Array.from(
    crypto.getRandomValues(new Uint8Array(32)),
    (v) => v.toString(16).padStart(2, "0"),
  ).join("") + "Aa9!";
}

// Deliberately local-only. Production needs abuse controls and verified SMTP.
export async function createAutonomousPatient(
  req: Request,
  config: AutonomousConfig,
  transport: typeof fetch = fetch,
): Promise<Response> {
  if (
    !config.enabled || config.supabaseUrl !== "http://127.0.0.1:56321" ||
    !config.serviceKey
  ) {
    return json(503, { error: "Service unavailable" });
  }
  if (req.method !== "POST") return json(405, { error: "Method not allowed" });
  if (
    req.headers.get("content-type")?.split(";")[0].trim().toLowerCase() !==
      "application/json"
  ) {
    return json(400, { error: "Invalid request" });
  }
  let body: unknown;
  try {
    body = await smallBody(req);
  } catch {
    return json(400, { error: "Invalid request" });
  }
  if (!body || typeof body !== "object" || Array.isArray(body)) {
    return json(400, { error: "Invalid request" });
  }
  const input = body as Record<string, unknown>;
  if (
    Object.keys(input).some((k) => k !== "email" && k !== "full_name") ||
    typeof input.email !== "string" || typeof input.full_name !== "string"
  ) {
    return json(400, { error: "Invalid request" });
  }
  const email = input.email.trim().toLowerCase();
  const name = input.full_name.normalize("NFKC").trim().replace(/\s+/g, " ");
  if (
    email.length > 254 ||
    !/^[a-z0-9.!#$%&'*+\/=?^_`{|}~-]+@[a-z0-9-]+(?:\.[a-z0-9-]+)+$/.test(
      email,
    ) ||
    name.length < 2 || name.length > 160 || /[\u0000-\u001f\u007f]/.test(name)
  ) {
    return json(400, { error: "Invalid request" });
  }
  try {
    const upstream = await transport(
      config.supabaseUrl + "/auth/v1/admin/users",
      {
        method: "POST",
        headers: {
          apikey: config.serviceKey,
          Authorization: `Bearer ${config.serviceKey}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({
          email,
          password: randomPassword(),
          email_confirm: false,
          app_metadata: { cardio_autonomous_flow: "email-v1" },
          user_metadata: { name },
        }),
        redirect: "error",
        signal: AbortSignal.timeout(15000),
      },
    );
    if (!upstream.ok) {
      const failure = await upstream.json().catch(() => ({}));
      // Never adopt, update, or reset an existing account. Same public response.
      const code = failure?.error_code ?? failure?.code;
      if (
        !["email_exists", "user_already_exists"].includes(code) ||
        ![400, 409, 422].includes(upstream.status)
      ) {
        return json(503, { error: "Service unavailable" });
      }
    }
    return json(202, { status: "pending_email" });
  } catch {
    return json(503, { error: "Service unavailable" });
  }
}
