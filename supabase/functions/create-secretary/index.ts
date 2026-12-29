import { createClient } from "npm:@supabase/supabase-js@2";

const headers = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Cache-Control": "no-store",
};
const reply = (body: object, status = 200) =>
  Response.json(body, { status, headers });

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { headers });
  if (req.method !== "POST") return reply({}, 405);
  const token = /^Bearer ([^\s]+)$/i.exec(
    req.headers.get("Authorization") ?? "",
  )?.[1];
  const denied = { error: "Session invalide." };
  const unavailable = {
    error:
      "Création non confirmée. Faites vérifier la demande avant de réessayer.",
  };
  if (!token) return reply(denied, 401);
  try {
    const admin = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
      { auth: { persistSession: false, autoRefreshToken: false } },
    );
    const caller = await admin.auth.getUser(token);
    const id = caller.data.user?.id;
    if (caller.error || !id) return reply(denied, 401);
    const lookup = (uid: string) =>
      admin.from("account_roles")
        .select("role,is_active").eq("user_id", uid).maybeSingle();
    const role = await lookup(id);
    if (role.error) return reply(unavailable, 503);
    if (role.data?.role !== "doctor" || role.data.is_active !== true) {
      return reply({ error: "Action non autorisée." }, 403);
    }

    const body = await req.json().catch(() => null);
    const name = typeof body?.name === "string" ? body.name.trim() : "";
    const email = typeof body?.email === "string"
      ? body.email.trim().toLowerCase()
      : "";
    const password = Array.from(
      crypto.getRandomValues(new Uint8Array(32)),
      (b) => b.toString(16).padStart(2, "0"),
    ).join("") + "Aa9!";
    if (
      !body || typeof body !== "object" || Array.isArray(body) ||
      Object.keys(body).some((k) => !["name", "email"].includes(k)) ||
      name.length < 2 || name.length > 120 || email.length > 254 ||
      !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email) ||
      typeof password !== "string" || password.trim().length < 6 ||
      password.includes("\0") || new TextEncoder().encode(password).length > 72
    ) {
      return reply({ error: "Vérifiez les informations saisies." }, 400);
    }

    // Auth enforces email uniqueness. Never adopt or overwrite an existing user.
    const created = await admin.auth.admin.createUser({
      email,
      password,
      email_confirm: false,
      user_metadata: { name },
      app_metadata: {
        cardio_request: "pending_secretary",
        cardio_secretary_flow: "email-v1",
        requested_by: id,
      },
    });
    if (created.error || !created.data.user) {
      const duplicate = ["email_exists", "user_already_exists"].includes(
        created.error?.code ?? "",
      );
      return reply(unavailable, duplicate ? 409 : 503);
    }
    const staged = await lookup(created.data.user.id);
    if (
      staged.error || staged.data?.role !== "secretary" ||
      staged.data.is_active !== false
    ) {
      return reply(unavailable, 503);
    }
    // The account is kept if sending fails: the assistant can request a code.
    let delivery = "failed";
    try {
      const otp = await fetch(Deno.env.get("SUPABASE_URL")! + "/auth/v1/otp", {
        method: "POST",
        headers: {
          apikey: Deno.env.get("SUPABASE_ANON_KEY")!,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({ email, create_user: false }),
        redirect: "error",
        signal: AbortSignal.timeout(10000),
      });
      await otp.body?.cancel();
      if (otp.ok) delivery = "sent";
    } catch {
      // Delivery stays "failed".
    }
    return reply({ status: "pending_activation", delivery_status: delivery }, 201);
  } catch {
    return reply(unavailable, 503);
  }
});
