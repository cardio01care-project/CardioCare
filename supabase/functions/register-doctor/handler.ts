import { isIP } from "node:net";
import {
  fingerprint,
  normalizePatientEmail,
  randomHex,
} from "../_shared/patient_identity.ts";

export interface DoctorRegistrationConfig {
  url: string;
  publicKey: string;
  serviceKey: string;
  rateSecret: string;
}

const uuid = /^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/i;
const headers = { "Cache-Control": "no-store" };
// Codes below are defined by the handler. Never pass an upstream error or body.
class RegistrationFailure extends Error {
  constructor(
    readonly code: string,
    readonly upstreamStatus?: number,
    readonly authErrorCode?: string,
  ) {
    super(code);
  }
}

function reportFailure(error: unknown, fallback: string) {
  if (error instanceof RegistrationFailure) {
    if (error.upstreamStatus !== undefined) {
      const fields = ["register_doctor", error.code, error.upstreamStatus];
      if (error.authErrorCode !== undefined) fields.push(error.authErrorCode);
      console.error(...fields);
    } else {
      console.error("register_doctor", error.code);
    }
  } else {
    console.error("register_doctor", fallback);
  }
}

function unavailable(error: unknown) {
  reportFailure(error, "unexpected_registration_failure");
  return Response.json({ error: "unavailable" }, { status: 503, headers });
}

type RpcName =
  | "cardio_consume_doctor_registration_attempt"
  | "cardio_pending_doctor_application"
  | "cardio_stage_doctor_application"
  | "cardio_verify_doctor_application_email";

type AuthOperation = "create_user" | "send_otp" | "verify_otp" | "set_password" | "logout";
const safeAuthErrorCodes = new Set([
  "bad_jwt",
  "conflict",
  "email_address_invalid",
  "email_address_not_authorized",
  "email_exists",
  "email_provider_disabled",
  "no_authorization",
  "not_admin",
  "otp_disabled",
  "otp_expired",
  "over_email_send_rate_limit",
  "over_request_rate_limit",
  "reauthentication_needed",
  "request_timeout",
  "same_password",
  "signup_disabled",
  "unexpected_failure",
  "user_already_exists",
  "user_banned",
  "user_not_found",
  "validation_failed",
  "weak_password",
]);

async function authHttpFailure(operation: AuthOperation, response: Response) {
  const body = await response.json().catch(() => null);
  const code: unknown = body?.error_code;
  return new RegistrationFailure(
    "auth_http_failed:" + operation,
    response.status,
    typeof code === "string" && safeAuthErrorCodes.has(code) ? code : undefined,
  );
}

const refused = () =>
  Response.json({ error: "invalid_request" }, { status: 400, headers });

async function readBody(request: Request): Promise<Record<string, unknown>> {
  const reader = request.body?.getReader();
  if (!reader) throw new Error("Missing request");
  const decoder = new TextDecoder();
  let text = "";
  let size = 0;
  while (true) {
    const { done, value } = await reader.read();
    if (done) break;
    size += value.byteLength;
    if (size > 4096) {
      await reader.cancel();
      throw new Error("Invalid request");
    }
    text += decoder.decode(value, { stream: true });
  }
  const body = JSON.parse(text + decoder.decode());
  if (!body || typeof body !== "object" || Array.isArray(body)) {
    throw new Error("Invalid request");
  }
  return body;
}

export async function registerDoctor(
  request: Request,
  config: DoctorRegistrationConfig,
  trustedIp: string | null,
  defer: (work: Promise<void>) => void,
  transport: typeof fetch = fetch,
): Promise<Response> {
  if (request.method !== "POST") return new Response(null, { status: 405, headers });

  let body;
  try {
    body = await readBody(request);
  } catch {
    return refused();
  }
  const email = normalizePatientEmail(body.email);
  const action = body.action;
  if (!email || (action !== "apply" && action !== "resend" && action !== "verify_email")) {
    return refused();
  }

  const allowedFields = action === "apply"
    ? ["action", "email", "name", "specialty", "order_number"]
    : action === "resend" ? ["action", "email"] : ["action", "email", "code", "password"];
  if (Object.keys(body).some((key) => !allowedFields.includes(key))) return refused();

  const name = typeof body.name === "string" ? body.name.trim() : "";
  const specialty = typeof body.specialty === "string" ? body.specialty.trim() : "";
  const orderNumber = typeof body.order_number === "string"
    ? body.order_number.trim()
    : "";
  const password = typeof body.password === "string" ? body.password : "";
  const code = typeof body.code === "string" ? body.code.trim() : "";
  if (action === "apply") {
    if (
      name.length < 2 || name.length > 120 ||
      specialty.length < 1 || specialty.length > 120 ||
      orderNumber.length < 1 || orderNumber.length > 64 ||
      /[\x00-\x1f\x7f]/.test(name + specialty + orderNumber)
    ) return refused();
  } else if (
    action === "verify_email" &&
    (!/^\d{6,8}$/.test(code) || password.trim().length < 6 ||
      password.includes("\0") || new TextEncoder().encode(password).length > 72)
  ) {
    return refused();
  }

  const ip = trustedIp?.trim() ?? "";
  const ipVersion = isIP(ip);
  if (!ip) return unavailable(new RegistrationFailure("missing_ip_header"));
  if (ipVersion === 0 || ip.includes("%")) {
    return unavailable(new RegistrationFailure("invalid_ip_header"));
  }
  if (!config.url.trim()) {
    return unavailable(new RegistrationFailure("missing_supabase_url"));
  }
  try {
    const base = new URL(config.url);
    if (!["http:", "https:"].includes(base.protocol) || !base.hostname ||
        base.username || base.password || base.search || base.hash) {
      return unavailable(new RegistrationFailure("invalid_supabase_url"));
    }
  } catch {
    return unavailable(new RegistrationFailure("invalid_supabase_url"));
  }
  if (!config.serviceKey.trim()) {
    return unavailable(new RegistrationFailure("missing_service_role_key"));
  }
  if (!config.publicKey.trim()) {
    return unavailable(new RegistrationFailure("missing_anon_key"));
  }
  if (!config.rateSecret.trim()) {
    return unavailable(new RegistrationFailure("missing_rate_secret"));
  }
  if (!/^[0-9a-f]{64}$/i.test(config.rateSecret)) {
    return unavailable(new RegistrationFailure("invalid_rate_secret"));
  }

  function requestUpstream(
    path: string,
    payload: Record<string, unknown>,
    key: string,
    bearer?: string,
    method = "POST",
  ) {
    return transport(config.url.replace(/\/$/, "") + path, {
      method,
      headers: {
        apikey: key,
        "Content-Type": "application/json",
        ...(bearer ? { Authorization: "Bearer " + bearer } : {}),
      },
      body: JSON.stringify(payload),
      redirect: "error",
      signal: AbortSignal.timeout(5000),
    });
  }

  async function authRequest(
    operation: AuthOperation,
    path: string,
    payload: Record<string, unknown>,
    key: string,
    bearer?: string,
    method = "POST",
  ) {
    try {
      return await requestUpstream(path, payload, key, bearer, method);
    } catch (error) {
      const code = error instanceof DOMException && error.name === "TimeoutError"
        ? "auth_timeout"
        : "auth_transport_failed";
      throw new RegistrationFailure(code + ":" + operation);
    }
  }

  async function rpc(name: RpcName, parameters: Record<string, unknown>): Promise<unknown> {
    let result: Response;
    try {
      result = await requestUpstream(
        "/rest/v1/rpc/" + name, parameters, config.serviceKey, config.serviceKey,
      );
    } catch (error) {
      const code = error instanceof DOMException && error.name === "TimeoutError"
        ? "rpc_timeout"
        : "rpc_transport_failed";
      throw new RegistrationFailure(code + ":" + name);
    }
    if (!result.ok) throw new RegistrationFailure("rpc_failed:" + name, result.status);
    try {
      return await result.json();
    } catch {
      throw new RegistrationFailure("rpc_invalid_json:" + name);
    }
  }

  async function pendingId(): Promise<string | null> {
    const result = await rpc("cardio_pending_doctor_application", { p_email: email });
    if (result === null) return null;
    if (typeof result !== "string" || !uuid.test(result)) {
      throw new RegistrationFailure("rpc_invalid_result:cardio_pending_doctor_application");
    }
    return result;
  }

  try {
    let canonicalIp: string;
    try {
      canonicalIp = ipVersion === 6 ? new URL("http://[" + ip + "]").hostname : ip;
    } catch {
      return unavailable(new RegistrationFailure("invalid_ip_header"));
    }
    const bucketAction = action === "verify_email" ? "verify" : "apply";
    const [ipBucket, emailBucket] = await Promise.all([
      fingerprint(config.rateSecret, ["doctor-registration:ip:v1", bucketAction, canonicalIp]),
      fingerprint(config.rateSecret, ["doctor-registration:email:v1", bucketAction, email]),
    ]).catch(() => {
      throw new RegistrationFailure("rate_fingerprint_failed");
    });
    const allowed = await rpc("cardio_consume_doctor_registration_attempt", {
      p_ip_bucket: ipBucket,
      p_email_bucket: emailBucket,
    });
    if (typeof allowed !== "boolean") {
      throw new RegistrationFailure("rpc_invalid_result:cardio_consume_doctor_registration_attempt");
    }

    if (action !== "verify_email") {
      // Respond before any account lookup so existing addresses share the same response path.
      if (allowed) {
        const work = (async () => {
          let candidate = await pendingId();
          if (!candidate && action === "apply") {
            const stage = await rpc("cardio_stage_doctor_application", {
              p_email: email,
              p_full_name: name,
              p_specialty: specialty,
              p_order_number: orderNumber,
            });
            if (typeof stage !== "string" || !uuid.test(stage)) {
              throw new RegistrationFailure("rpc_invalid_result:cardio_stage_doctor_application");
            }
            const created = await authRequest("create_user", "/auth/v1/admin/users", {
              email,
              // The applicant's password is installed only after proof of mailbox ownership.
              password: randomHex() + "Aa9!",
              email_confirm: false,
              user_metadata: { name, specialty },
              app_metadata: {
                cardio_request: "pending_doctor",
                cardio_doctor_application: stage,
              },
            }, config.serviceKey, config.serviceKey);
            if (!created.ok) {
              throw await authHttpFailure("create_user", created);
            }
            candidate = await pendingId();
            if (!candidate) throw new RegistrationFailure("pending_application_missing_after_create");
          }
          if (candidate) {
            const sent = await authRequest(
              "send_otp", "/auth/v1/otp", { email, create_user: false }, config.publicKey,
            );
            if (!sent.ok) throw await authHttpFailure("send_otp", sent);
          }
        })().catch((error) => reportFailure(error, "unexpected_background_failure"));
        try {
          defer(work);
        } catch {
          throw new RegistrationFailure("background_schedule_failed");
        }
      }
      return Response.json({ status: "pending" }, { status: 202, headers });
    }

    if (!allowed) return refused();
    const candidate = await pendingId();
    if (!candidate) return refused();
    const result = await authRequest(
      "verify_otp", "/auth/v1/verify", { email, token: code, type: "email" }, config.publicKey,
    );
    if (!result.ok) {
      if (result.status >= 500) {
        throw await authHttpFailure("verify_otp", result);
      }
      return refused();
    }
    const proof = await result.json().catch(() => {
      throw new RegistrationFailure("auth_invalid_json:verify_otp");
    });
    if (proof === null) throw new RegistrationFailure("auth_invalid_result:verify_otp");
    if (typeof proof.access_token !== "string") return refused();

    try {
      if (proof.user?.id !== candidate ||
          normalizePatientEmail(proof.user.email) !== email ||
          !proof.user.email_confirmed_at) return refused();
      const updated = await authRequest(
        "set_password", "/auth/v1/user", { password }, config.publicKey, proof.access_token, "PUT",
      );
      if (!updated.ok) throw await authHttpFailure("set_password", updated);
      const verified = await rpc("cardio_verify_doctor_application_email", {
        p_user_id: candidate,
        p_email: email,
      });
      if (verified === false) throw new RegistrationFailure("email_proof_not_recorded");
      if (verified !== true) {
        throw new RegistrationFailure("rpc_invalid_result:cardio_verify_doctor_application_email");
      }
      return Response.json({ status: "pending_review", user_id: candidate }, { headers });
    } finally {
      try {
        const loggedOut = await authRequest(
          "logout", "/auth/v1/logout?scope=local", {}, config.publicKey, proof.access_token,
        );
        if (!loggedOut.ok) throw await authHttpFailure("logout", loggedOut);
      } catch (error) {
        reportFailure(error, "unexpected_logout_failure");
      }
    }
  } catch (error) {
    return unavailable(error);
  }
}
