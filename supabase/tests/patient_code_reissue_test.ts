import {
  reissuePatientCode,
} from "../functions/reissue-patient-code/handler.ts";

const actor = "11111111-1111-4111-8111-111111111111";
const patient = "22222222-2222-4222-8222-222222222222";
const requestId = "33333333-3333-4333-8333-333333333333";

const config = {
  supabaseUrl: "http://127.0.0.1:56321",
  anonKey: "test-anon-key",
  serviceKey: "test-service-key",
  secret: "a".repeat(64),
};

const validBody = {
  request_id: requestId,
};

function assert(
  condition: unknown,
  message: string,
): asserts condition {
  if (!condition) throw new Error(message);
}

function makeRequest(
  body: object = validBody,
  token = "Bearer test-token",
  method = "POST",
): Request {
  return new Request(
    "http://localhost/reissue-patient-code",
    {
      method,
      headers: {
        Authorization: token,
        "Content-Type": "application/json",
      },
      body: method === "POST" ? JSON.stringify(body) : undefined,
    },
  );
}

function mockServer(options: {
  authStatus?: number;
  allowed?: boolean;
  rotated?: boolean;
  missingEmail?: boolean;
  legacy?: boolean;
  providerStatus?: number;
} = {}) {
  const calls: string[] = [];

  const transport: typeof fetch = async (input, init) => {
    const url = input instanceof Request ? input.url : String(input);

    const path = new URL(url).pathname;
    calls.push(path);

    if (path === "/auth/v1/user") {
      const headers = new Headers(init?.headers);

      assert(
        headers.get("apikey") === config.anonKey,
        "Wrong auth API key",
      );

      assert(
        headers.get("Authorization") === "Bearer test-token",
        "Wrong user token",
      );

      return Response.json(
        {
          id: actor,
          email_confirmed_at: "2026-01-01T00:00:00Z",
        },
        { status: options.authStatus ?? 200 },
      );
    }

    if (path === "/rest/v1/rpc/cardio_secretary_patients") {
      const headers = new Headers(init?.headers);
      const query = new URL(url).searchParams;
      assert(headers.get("Authorization") === "Bearer test-token", "Wrong dossier lookup JWT");
      assert(headers.get("apikey") === config.anonKey, "Wrong dossier lookup API key");
      assert(query.get("select") === "patient_id", "Unexpected dossier fields");
      return Response.json(
        options.allowed === false || query.get("request_id") !== "eq." + requestId
          ? []
          : [{ patient_id: patient }],
      );
    }

    if (path === "/auth/v1/otp") {
      assert(new Headers(init?.headers).get("apikey") === config.anonKey, "Wrong Auth key");
      assert(String(init?.body) === JSON.stringify({
        email: "patient@example.invalid", create_user: false,
      }), "Unexpected Auth OTP payload");
      return new Response(null, { status: options.providerStatus ?? 200 });
    }
    if (path === "/auth/v1/admin/users/" + patient) {
      return Response.json({
        id: patient,
        email: options.missingEmail ? null : "patient@example.invalid",
        app_metadata: options.legacy ? {} : {
          cardio_patient_activation_flow: "email-otp-v1",
          cardiocare_patient_request: requestId,
        },
      });
    }
    const headers = new Headers(init?.headers);

    assert(
      headers.get("Authorization") ===
        `Bearer ${config.serviceKey}`,
      "Missing server authorization",
    );

    const body = JSON.parse(String(init?.body));

    assert(
      body.p_secretary_id === actor,
      "Wrong actor",
    );

    if (
      path.endsWith("/cardio_patient_code_context")
    ) {
      assert(
        body.p_patient_id === patient,
        "Wrong patient",
      );

      return Response.json(
        options.allowed === false || options.rotated === false ? null : requestId,
      );
    }

    throw new Error("Unexpected endpoint");
  };

  return {
    transport,
    calls,
  };
}

Deno.test("Dossier différent : aucune rotation et aucun code retourné", async () => {
  const server = mockServer();
  const response = await reissuePatientCode(
    makeRequest({ ...validBody, request_id: crypto.randomUUID() }),
    config,
    server.transport,
  );
  assert(response.status === 403, "Expected 403");
  const body = await response.json();
  assert(body.code === "reissue_not_eligible", "Expected dossier refusal");
  assert(!("temporary_code" in body), "Code returned on refusal");
  assert(server.calls.length === 2, "Rotation must not be attempted");
});

Deno.test("Ancien client sans identifiant de dossier : refus", async () => {
  const server = mockServer();
  const response = await reissuePatientCode(
    makeRequest({ patient_id: patient }),
    config,
    server.transport,
  );
  assert(response.status === 400, "Expected invalid request");
  assert(server.calls.length === 1, "No dossier lookup or rotation");
});

for (
  const [rpc, phase, expectedCode] of [
    ["cardio_patient_code_context", "context", "reissue_not_started"],
  ] as const
) {
  Deno.test(`503 ${phase}: diagnostic sans donnée sensible`, async () => {
    const server = mockServer();
    const calls: string[] = [];
    const transport: typeof fetch = (input, init) => {
      const path = new URL(String(input)).pathname;
      calls.push(path);
      if (path.endsWith("/" + rpc)) {
        return Promise.resolve(Response.json({
          code: "PGRST202",
          message: "private upstream detail",
        }, { status: 404 }));
      }
      return server.transport(input, init);
    };

    const warnings: unknown[] = [];
    const warn = console.warn;
    console.warn = (entry) => warnings.push(entry);
    let response: Response;
    try {
      response = await reissuePatientCode(makeRequest(), config, transport);
    } finally {
      console.warn = warn;
    }
    assert(response.status === 503, "Expected 503");
    const body = await response.json();
    assert(body.code === expectedCode, "Wrong recovery guidance");
    assert(!("temporary_code" in body), "Code exposed on failure");
    assert(
      !calls.includes("/auth/v1/otp"),
      "OTP must not be attempted",
    );
    assert(warnings.length === 1 && warnings[0] === JSON.stringify({
      event: "patient_code_reissue_unavailable",
      phase,
      reason: "rpc_signature_unavailable",
      upstream_status: 404,
    }), "Expected one sanitized warning");
  });
}

Deno.test("01 - Methode GET refusee", async () => {
  const mock = mockServer();

  const result = await reissuePatientCode(
    makeRequest(validBody, "", "GET"),
    config,
    mock.transport,
  );

  assert(result.status === 405, "Expected 405");
  assert(mock.calls.length === 0, "Unexpected call");
});

Deno.test("02 - Utilisateur anonyme refuse", async () => {
  const mock = mockServer();

  const result = await reissuePatientCode(
    makeRequest(validBody, ""),
    config,
    mock.transport,
  );

  assert(result.status === 401, "Expected 401");
  assert(mock.calls.length === 0, "Unexpected call");
});

Deno.test("03 - JWT invalide refuse", async () => {
  const mock = mockServer({ authStatus: 401 });

  const result = await reissuePatientCode(
    makeRequest(),
    config,
    mock.transport,
  );

  assert(result.status === 401, "Expected 401");
  assert(mock.calls.length === 1, "Unexpected RPC");
});

Deno.test("04 - CIN client inattendu refuse", async () => {
  const mock = mockServer();

  const result = await reissuePatientCode(
    makeRequest({ ...validBody, cin: "?" }),
    config,
    mock.transport,
  );

  assert(result.status === 400, "Expected 400");
  assert(mock.calls.length === 1, "Unexpected RPC");
});

Deno.test("05 - Confirmation identite client inattendue refusee", async () => {
  const mock = mockServer();

  const result = await reissuePatientCode(
    makeRequest({
      ...validBody,
      identity_rechecked: false,
    }),
    config,
    mock.transport,
  );

  assert(result.status === 400, "Expected 400");
  assert(mock.calls.length === 1, "Unexpected RPC");
});

Deno.test("06 - Dossier non autorise refuse", async () => {
  const mock = mockServer({ allowed: false });

  const result = await reissuePatientCode(
    makeRequest(),
    config,
    mock.transport,
  );

  assert(result.status === 403, "Expected 403");
  assert(mock.calls.length === 2, "Rotation forbidden");
});

Deno.test("07 - Contexte SQL refuse : aucun OTP", async () => {
  const mock = mockServer({ rotated: false });

  const result = await reissuePatientCode(
    makeRequest(),
    config,
    mock.transport,
  );

  assert(result.status === 403, "Expected 403");

  const data = await result.json();

  assert(
    !("temporary_code" in data),
    "Code exposed despite refusal",
  );
});

Deno.test("08 - OTP Auth envoyé au destinataire officiel", async () => {
  const mock = mockServer();

  const result = await reissuePatientCode(
    makeRequest(),
    config,
    mock.transport,
  );

  assert(result.status === 200, "Expected 200");

  assert(
    result.headers.get("Cache-Control") === "no-store",
    "Cache forbidden",
  );

  const data = await result.json();

  assert(data.status === "pending_identity", "Bad status");
  assert(data.patient_id === patient, "Bad patient");
  assert(data.request_id === requestId, "Bad request");

  assert(!("temporary_code" in data) && data.delivery_status === "sent", "Unexpected public response");
  assert(mock.calls.at(-1) === "/auth/v1/otp", "Auth OTP was not requested");
  assert(mock.calls.length === 5, "Unexpected calls");
});

Deno.test("09 - Limitation Auth : aucun succès affiché", async () => {
  const mock = mockServer({ providerStatus: 429 });
  const result = await reissuePatientCode(makeRequest(), config, mock.transport);
  assert(result.status === 429, "Expected rate limit");
  assert((await result.json()).code === "otp_rate_limited", "Wrong error code");
});

Deno.test("Pas d’adresse : ni rotation ni envoi", async () => {
  const mock = mockServer({ missingEmail: true });
  const result = await reissuePatientCode(makeRequest(), config, mock.transport);
  assert(result.status === 400, "Expected missing email");
  assert((await result.json()).code === "patient_email_missing", "Wrong reason");
  assert(!mock.calls.includes("/auth/v1/otp"), "No OTP may be sent");
});

Deno.test("Auth refuse : état d'échec sans code ni adresse complète", async () => {
  const mock = mockServer({ providerStatus: 503 });
  const result = await reissuePatientCode(makeRequest(), config, mock.transport);
  assert(result.status === 200, "Expected delivery outcome");
  const body = await result.json();
  assert(body.delivery_status === "provider_failed", "Wrong delivery status");
  assert(!("temporary_code" in body), "Code exposed");
  assert(!JSON.stringify(body).includes("patient@example.invalid"), "Email exposed");
});

Deno.test("Ancien dossier sans marqueur OTP : aucun e-mail", async () => {
  const mock = mockServer({ legacy: true });
  const result = await reissuePatientCode(makeRequest(), config, mock.transport);
  assert(result.status === 403, "Expected legacy refusal");
  const data = await result.json();
  assert(data.code === "reissue_not_eligible", "Wrong public error");
  assert(!mock.calls.includes("/auth/v1/otp"), "No OTP may be sent");
  assert(!JSON.stringify(data).includes("private fixture"), "SQL error exposed");
});
