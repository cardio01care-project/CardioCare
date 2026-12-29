import { createAutonomousPatient } from "../functions/create-autonomous-patient/handler.ts";

const config = {
  supabaseUrl: "http://127.0.0.1:56321",
  serviceKey: "fixture-only",
  enabled: true,
};
function assert(ok: unknown, label: string) {
  if (!ok) throw new Error(label);
}
function request(body: unknown, method = "POST") {
  return new Request(
    "http://localhost/functions/v1/create-autonomous-patient",
    {
      method,
      headers: { "Content-Type": "application/json" },
      ...(method === "GET" ? {} : { body: JSON.stringify(body) }),
    },
  );
}
const valid = { email: " PATIENT@example.invalid ", full_name: "Patient Test" };
const blocked: typeof fetch = async () => {
  throw new Error("Unexpected network");
};
Deno.test("Local-only guard and method", async () => {
  assert(
    (await createAutonomousPatient(request(valid), {
      ...config,
      enabled: false,
    }, blocked)).status === 503,
    "Flag guard",
  );
  assert(
    (await createAutonomousPatient(request(valid), {
      ...config,
      supabaseUrl: "https://example.invalid",
    }, blocked)).status === 503,
    "URL guard",
  );
  assert(
    (await createAutonomousPatient(request(valid, "GET"), config, blocked))
      .status === 405,
    "Method guard",
  );
});
Deno.test("Reject untrusted fields, malformed email and oversized body", async () => {
  let calls = 0;
  const transport: typeof fetch = async () => {
    calls++;
    return new Response("{}");
  };
  for (
    const body of [
      { ...valid, role: "doctor" },
      { ...valid, password: "secret" },
      { ...valid, app_metadata: {} },
      { ...valid, email_confirm: true },
      { ...valid, doctor_id: "x" },
      { ...valid, email: "invalid" },
      { ...valid, full_name: "x".repeat(3000) },
      null,
      [],
    ]
  ) {
    assert(
      (await createAutonomousPatient(request(body), config, transport))
        .status === 400,
      "Invalid body accepted",
    );
  }
  assert(calls === 0, "Unexpected network request");
});
Deno.test("Trusted marker, no password returned, normalized email", async () => {
  const transport: typeof fetch = async (url, init) => {
    const body = JSON.parse(String(init?.body));
    assert(
      String(url) === config.supabaseUrl + "/auth/v1/admin/users",
      "Admin endpoint",
    );
    assert(
      init?.method === "POST" && init.redirect === "error",
      "Transport guard",
    );
    assert(
      body.email === "patient@example.invalid" && body.email_confirm === false,
      "Email",
    );
    assert(
      body.app_metadata.cardio_autonomous_flow === "email-v1" &&
        Object.keys(body.app_metadata).length === 1,
      "Trusted marker",
    );
    assert(/^[0-9a-f]{64}Aa9!$/.test(body.password), "Random initial password");
    assert(body.user_metadata.name === "Patient Test", "Profile");
    return new Response(
      JSON.stringify({ id: "fixture", private: "never returned" }),
      { status: 200 },
    );
  };
  const result = await createAutonomousPatient(
    request(valid),
    config,
    transport,
  );
  assert(
    result.status === 202 &&
      JSON.stringify(await result.json()) === '{"status":"pending_email"}',
    "Response leakage",
  );
});
Deno.test("Duplicate does not adopt existing user; unknown error fails closed", async () => {
  let calls = 0;
  const duplicate: typeof fetch = async (_url, init) => {
    calls++;
    assert(init?.method === "POST", "Unexpected update");
    return new Response('{"error_code":"email_exists"}', { status: 422 });
  };
  const result = await createAutonomousPatient(
    request(valid),
    config,
    duplicate,
  );
  assert(
    result.status === 202 && (await result.json()).status === "pending_email" &&
      calls === 1,
    "Duplicate behavior",
  );
  assert(
    (await createAutonomousPatient(
      request(valid),
      config,
      async () => new Response("{}", { status: 500 }),
    )).status === 503,
    "Error handling",
  );
});
