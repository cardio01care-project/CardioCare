import { createAutonomousPatient } from "../functions/create-autonomous-patient/handler.ts";
function assert(ok: unknown, label: string) {
  if (!ok) throw new Error(label);
}
Deno.test("Real local Auth creation, role inactive, duplicate preserves account", async () => {
  const base = "http://127.0.0.1:56321";
  const key = Deno.env.get("CC_TEST_ADMIN") ?? "";
  const anon = Deno.env.get("CC_TEST_ANON") ?? "";
  assert(key && anon, "Local keys unavailable");
  const email = `autonomous-${crypto.randomUUID()}@example.invalid`;
  const config = { supabaseUrl: base, serviceKey: key, enabled: true };
  const headers = { apikey: key, Authorization: `Bearer ${key}` };
  let id = "";
  const transport: typeof fetch = async (url, init) => {
    const res = await fetch(url, init);
    if (res.ok) {
      const data = await res.clone().json();
      if (typeof data.id === "string") id = data.id;
    }
    return res;
  };
  const request = () =>
    new Request("http://localhost/functions/v1/create-autonomous-patient", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ email, full_name: "Autonomous Test" }),
    });
  // Retain only this newly generated inactive fixture for later OTP/UI testing.
  // Print its public test email before creation so it can be identified on failure.
  console.log("LOCAL FIXTURE EMAIL:", email);
  const created = await createAutonomousPatient(request(), config, transport);
  assert(
    created.status === 202 && /^[0-9a-f-]{36}$/.test(id),
    "Real Auth create failed",
  );
  const userId = id;
  const adminUser = await fetch(`${base}/auth/v1/admin/users/${userId}`, {
    headers,
  });
  assert(adminUser.ok, "Admin user lookup failed");
  const user = await adminUser.json();
  assert(
    user.email === email && !user.email_confirmed_at &&
      user.app_metadata?.cardio_autonomous_flow === "email-v1",
    "Unexpected Auth state",
  );
  const roleResponse = await fetch(
    `${base}/rest/v1/account_roles?user_id=eq.${userId}&select=role,is_active`,
    { headers },
  );
  assert(roleResponse.ok, "Role lookup failed");
  const roles = await roleResponse.json();
  assert(
    roles.length === 1 && roles[0].role === "patient" &&
      roles[0].is_active === false,
    "Role was not inactive patient",
  );
  console.log("PASS: real Auth user and inactive official patient role");
  const duplicate = await createAutonomousPatient(request(), config, transport);
  assert(duplicate.status === 202 && id === userId, "Duplicate request failed");
  const again = await fetch(`${base}/auth/v1/admin/users/${userId}`, {
    headers,
  });
  assert(
    again.ok && (await again.json()).email === email,
    "Existing account changed",
  );
  console.log("PASS: duplicate request retains original account");
  const denied = await fetch(`${base}/rest/v1/rpc/cardio_activate_autonomous`, {
    method: "POST",
    headers: {
      apikey: anon,
      Authorization: `Bearer ${anon}`,
      "Content-Type": "application/json",
    },
    body: "{}",
  });
  assert(!denied.ok, "Anonymous activation unexpectedly accepted");
  console.log("PASS: anonymous activation denied");
});
