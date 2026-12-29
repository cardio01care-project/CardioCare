import { createPatient } from "../functions/create-patient/handler.ts";

import {
  identityReferenceDigest,
} from "../functions/_shared/patient_identity.ts";

function check(value: boolean) {
  if (!value) throw new Error("Assertion failed");
}

const config = {
  supabaseUrl: "http://127.0.0.1:56321",
  anonKey: "fake-anon-key",
  serviceKey: "fake-service-key",
  secret: "ab".repeat(32),
  cinEncryptionKey: "bc".repeat(32),
  cinHmacKey: "cd".repeat(32),
};

const secretaryId = crypto.randomUUID();
const patientId = crypto.randomUUID();

const data = {
  full_name: "Patient Test",
  cin: "123",
  email: "patient@example.invalid",
};

function request(
  body: object = data,
  token: string | null = "test-token",
) {
  const headers = new Headers({
    "Content-Type": "application/json",
  });

  if (token) {
    headers.set("Authorization", `Bearer ${token}`);
  }

  return new Request("http://localhost/create", {
    method: "POST",
    headers,
    body: JSON.stringify(body),
  });
}

function mockServer(mode = "success") {
  let staged: Record<string, string> = {};
  let authPayload: Record<string, any> = {};
  let creations = 0;

  const mock: typeof fetch = async (url, options) => {
    const path = String(url);
    if (path === "https://api.brevo.com/v3/smtp/email") {
      throw new Error("Creation must not send mail");
    }

    if (path.endsWith("/auth/v1/user")) {
      if (mode === "invalid-token") {
        return Response.json({}, { status: 401 });
      }

      return Response.json({
        id: secretaryId,
        user_metadata: { role: "doctor" },
      });
    }

    if (path.includes("/rpc/cardio_stage_patient_otp_creation")) {
      if (mode === "duplicate-cin") {
        return Response.json({ code: "P4102" }, { status: 400 });
      }
      if (mode === "missing-signature" || mode === "staging-failure") {
        return Response.json({
          code: mode === "missing-signature" ? "PGRST202" : "XX000",
          message: "private upstream detail",
        }, { status: mode === "missing-signature" ? 404 : 500 });
      }
      if (mode === "denied") {
        return Response.json(
          { code: "42501" },
          { status: 403 },
        );
      }

      staged = JSON.parse(String(options?.body));

      return Response.json(staged.p_request_id);
    }

    if (path.endsWith("/auth/v1/admin/users")) {
      creations++;

      authPayload = JSON.parse(String(options?.body));

      if (mode === "duplicate") {
        return Response.json(
          { error_code: "email_exists" },
          { status: 422 },
        );
      }

      if (mode === "failure") {
        return Response.json({}, { status: 500 });
      }

      return Response.json({
        id: patientId,
        email: data.email,
        app_metadata: authPayload.app_metadata,
      });
    }

    if (path.includes("/rest/v1/account_roles?")) {
      if (mode === "role-read-failure") {
        return Response.json({ message: "private upstream detail" }, {
          status: 503,
        });
      }
      return Response.json([{
        user_id: patientId,
        role: "patient",
        is_active: mode === "unexpected-active",
      }]);
    }

    throw new Error("Unexpected request");
  };

  return {
    mock,
    staged: () => staged,
    authPayload: () => authPayload,
    creations: () => creations,
  };
}

Deno.test("Refus sans JWT", async () => {
  const server = mockServer();

  const response = await createPatient(
    request(data, null),
    config,
    server.mock,
  );

  check(response.status === 401);
  check(server.creations() === 0);
});

for (
  const [mode, phase, reason, upstreamStatus, creations, code] of [
    ["missing-signature", "staging", "rpc_signature_unavailable", 404, 0,
      "patient_creation_not_started"],
    ["staging-failure", "staging", "upstream_rejected", 500, 0,
      "patient_creation_not_started"],
    ["failure", "auth_create", "upstream_rejected", 500, 1,
      "patient_creation_unconfirmed"],
    ["role-read-failure", "role_confirmation", "upstream_rejected", 503, 1,
      "patient_creation_unconfirmed"],
  ] as const
) {
  Deno.test(`503 ${mode}: diagnostic minimal et nombre de tentatives Auth`, async () => {
    const server = mockServer(mode);
    const logs: string[] = [];
    const originalWarn = console.warn;
    console.warn = (line) => logs.push(String(line));
    let response: Response;
    try {
      response = await createPatient(request(), config, server.mock);
    } finally {
      console.warn = originalWarn;
    }

    check(response.status === 503);
    check(server.creations() === creations);
    const body = await response.json();
    check(JSON.stringify(body) === JSON.stringify({
      error: "Operation non confirmee",
      code,
    }));
    check(logs.length === 1);
    check(logs[0] === JSON.stringify({
      event: "create_patient_unavailable",
      phase,
      reason,
      upstream_status: upstreamStatus,
    }));
  });
}

Deno.test("Refus JWT invalide", async () => {
  const server = mockServer("invalid-token");

  const response = await createPatient(
    request(),
    config,
    server.mock,
  );

  check(response.status === 401);
  check(server.creations() === 0);
});

Deno.test("Refus sans droit officiel", async () => {
  const server = mockServer("denied");

  const response = await createPatient(
    request(),
    config,
    server.mock,
  );

  check(response.status === 403);
  check(server.creations() === 0);
});

Deno.test("Refus mot de passe fourni par assistant", async () => {
  const server = mockServer();

  const response = await createPatient(
    request({ ...data, password: "secret123" }),
    config,
    server.mock,
  );

  check(response.status === 400);
  check(server.creations() === 0);
});

Deno.test("Refus doctor_id fourni par client", async () => {
  const server = mockServer();

  const response = await createPatient(
    request({ ...data, doctor_id: crypto.randomUUID() }),
    config,
    server.mock,
  );

  check(response.status === 400);
  check(server.creations() === 0);
});

Deno.test("Creation avec role inactif et code protege", async () => {
  const server = mockServer();

  const response = await createPatient(
    request(),
    config,
    server.mock,
  );

  check(response.status === 201);
  check(response.headers.get("Cache-Control") === "no-store");

  const body = await response.json();
  const staged = server.staged();
  const auth = server.authPayload();

  check(body.status === "pending_identity");
  check(body.patient_id === patientId);
  check(body.delivery_status === "not_requested" && !("temporary_code" in body));
  check(/^v1:[0-9a-f]{24}:[0-9a-f]{38}$/.test(staged.p_cin_encrypted));
  check(/^[0-9a-f]{64}$/.test(staged.p_cin_hash));
  check(!JSON.stringify(staged).includes(JSON.stringify(data.cin)));
  check(staged.p_secretary_id === secretaryId);
  check(
    staged.p_identity_reference_digest === await identityReferenceDigest(
      config.secret,
      body.request_id,
      data.full_name,
      data.cin,
    ),
  );

  check(/^[0-9a-f]{64}$/.test(staged.p_identity_digest));

  check(auth.email_confirm === false);
  check(auth.app_metadata.cardiocare_patient_request === body.request_id);
  check(auth.app_metadata.cardio_patient_activation_flow === "email-otp-v1");
  check(!JSON.stringify(auth).includes(JSON.stringify(data.cin)));
  check(!JSON.stringify(body).includes(auth.password));
  check(!JSON.stringify(body).includes(config.serviceKey));
});

Deno.test("Refus email deja utilise", async () => {
  const server = mockServer("duplicate");

  const response = await createPatient(
    request(),
    config,
    server.mock,
  );

  check(response.status === 409);
  check(!(await response.json()).temporary_code);
});

Deno.test("CIN invalide ou déjà réservé : aucune création Auth", async () => {
  const server = mockServer("duplicate-cin");
  const invalid = await createPatient(request({ ...data, cin: " - " }), config, server.mock);
  check(invalid.status === 400);
  const duplicate = await createPatient(request(), config, server.mock);
  check(duplicate.status === 409);
  check((await duplicate.json()).code === "patient_cin_exists");
  check(server.creations() === 0);
});

Deno.test("Echec Auth sans divulgation du code", async () => {
  const server = mockServer("failure");

  const response = await createPatient(
    request(),
    config,
    server.mock,
  );

  check(response.status === 503);
  check(!(await response.json()).temporary_code);
});

Deno.test("Refus si patient active prematurement", async () => {
  const server = mockServer("unexpected-active");

  const response = await createPatient(
    request(),
    config,
    server.mock,
  );

  check(response.status === 503);
  check(!(await response.json()).temporary_code);
});

Deno.test("Refus configuration secrete invalide", async () => {
  const server = mockServer();

  const response = await createPatient(
    request(),
    { ...config, secret: "" },
    server.mock,
  );

  check(response.status === 503);
  check(server.creations() === 0);
});
