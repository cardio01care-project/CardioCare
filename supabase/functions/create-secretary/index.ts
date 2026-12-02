// Création du compte « Assistant médical » par un médecin.
// À déployer : supabase functions deploy create-secretary
// (le client ne peut pas utiliser signUp : cela déconnecterait le médecin,
// et la clé service_role ne doit jamais être dans l'application).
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
  const admin = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    { auth: { persistSession: false, autoRefreshToken: false } });

  // 1. Qui appelle ? Il faut un médecin connecté.
  const token = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
  const { data: caller, error: authError } = await admin.auth.getUser(token);
  if (authError || !caller.user) return reply({ error: "Session invalide. Reconnectez-vous." }, 401);
  // À DURCIR : ce rôle vient de user_metadata (modifiable par l'utilisateur).
  // Le remplacer par app_metadata ou une table `profiles` côté serveur.
  const role = caller.user.app_metadata?.role ?? caller.user.user_metadata?.role;
  if (role !== "doctor") return reply({ error: "Seul un médecin peut créer un compte assistant." }, 403);

  // 2. Données
  const body = await req.json().catch(() => null);
  const name = typeof body?.name === "string" ? body.name.trim() : "";
  const email = typeof body?.email === "string" ? body.email.trim().toLowerCase() : "";
  const password = body?.password;
  if (name.length < 2 || name.length > 120 || !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email) ||
      typeof password !== "string" || password.length < 8 || new TextEncoder().encode(password).length > 72) {
    return reply({ error: "Vérifiez le nom, l'e-mail et le mot de passe (8 caractères minimum)." }, 400);
  }

  // 3. Création : e-mail déjà confirmé, rôle et médecin rattaché
  const { data, error } = await admin.auth.admin.createUser({
    email, password, email_confirm: true,
    user_metadata: { name, role: "secretary" },
    app_metadata: { role: "secretary", doctor_id: caller.user.id },
  });
  if (error || !data.user) {
    const exists = /already|registered|exists/i.test(error?.message ?? "");
    return reply({ error: exists ? "Cette adresse e-mail est déjà utilisée." : "Création impossible. Réessayez." }, exists ? 409 : 400);
  }
  return reply({ id: data.user.id, email });
});
