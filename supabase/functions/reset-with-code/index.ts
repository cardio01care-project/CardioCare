import { createClient } from "npm:@supabase/supabase-js@2";

const headers = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Cache-Control": "no-store",
};
const reply = (body: object, status = 200) => Response.json(body, { status, headers });

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { headers });
  if (req.method !== "POST") return reply({}, 405);
  const body = await req.json().catch(() => null);
  const login = typeof body?.login === "string" ? body.login.trim() : "";
  const password = body?.new_password;
  const key = typeof body?.code === "string" ? body.code.replace(/[-\s]/g, "").toUpperCase() : "";
  if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(login) || login.length > 320 || !/^[0-9A-F]{24}$/.test(key) ||
      typeof password !== "string" || password.includes("\0") || password.trim().length < 6 || new TextEncoder().encode(password).length > 72) {
    return reply({ error: "Vérifiez vos informations (mot de passe de 6 caractères minimum, 72 octets maximum)." }, 400);
  }
  try {
    const admin = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
      { auth: { persistSession: false, autoRefreshToken: false } });
    const replacement = Array.from(crypto.getRandomValues(new Uint8Array(12)),
      byte => byte.toString(16).padStart(2, "0")).join("").toUpperCase();
    const { data: uid, error } = await admin.rpc("claim_recovery_key", { login, supplied: key, replacement });
    if (error) return reply({ error: "Récupération indisponible. Réessayez plus tard." }, 503);
    if (!uid) return reply({ error: "Identifiant ou code incorrect, ou trop de tentatives. Après cinq erreurs, patientez une heure." }, 400);
    const updated = await admin.auth.admin.updateUserById(uid, { password });
    if (updated.error) {
      // Never restore a consumed key when Auth may have committed despite
      // a lost response. Only compensate explicit password rejection.
      if (!["weak_password", "same_password", "validation_failed"].includes(updated.error.code ?? ""))
        return reply({ error: "Résultat incertain. Utilisez la récupération par e-mail." }, 503);
      const rollback = await admin.rpc("restore_recovery_key", { uid, reserved: replacement, original: key });
      if (rollback.error) return reply({ error: "Récupération interrompue. Contactez l’assistance." }, 503);
      return reply({ error: "Le changement a échoué. Vérifiez votre nouveau mot de passe et réessayez." }, 400);
    }
    return reply({ new_code: replacement.match(/.{4}/g)!.join("-") });
  } catch {
    return reply({ error: "Récupération indisponible. Utilisez la récupération par e-mail." }, 503);
  }
});
