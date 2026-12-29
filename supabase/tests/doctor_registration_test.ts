import { registerDoctor } from "../functions/register-doctor/handler.ts";

const config = {
  url: "http://127.0.0.1:1",
  publicKey: "fixture-public",
  serviceKey: "fixture-server",
  rateSecret: "ab".repeat(32),
};
const email = "applicant@example.invalid";
const id = "12345678-1234-4234-8234-abcdef012345";
const ip = "192.0.2.40";
const apply = {
  action: "apply", email, name: "Médecin Test", specialty: "Cardiologie",
  order_number: "ORD-TEST-1",
};
const verify = {
  action: "verify_email", email, code: "123456", password: "Aa1!bc",
};

function check(condition: unknown, message = "Assertion failed"): asserts condition {
  if (!condition) throw new Error(message);
}

function request(body: object) {
  return new Request("http://localhost/register-doctor", {
    method: "POST", body: JSON.stringify(body),
  });
}

const sensitive = [
  email, verify.password, verify.code, config.rateSecret, config.serviceKey,
  config.publicKey, apply.order_number, ip, "fixture-session",
];
const unsafeDetail = sensitive.join(" ");
const limiter = "cardio_consume_doctor_registration_attempt";
const pending = "cardio_pending_doctor_application";
const stage = "cardio_stage_doctor_application";
const proof = "cardio_verify_doctor_application_email";

async function expectDiagnostic(
  code: string,
  options: {
    status?: number;
    upstreamStatus?: number;
    authErrorCode?: string;
    input?: object;
    configuration?: Partial<typeof config>;
    trustedIp?: string | null;
    deferFails?: boolean;
    transport?: typeof fetch;
  } = {},
) {
  const originalError = console.error;
  const entries: unknown[][] = [];
  const work: Promise<void>[] = [];
  console.error = (...entry: unknown[]) => entries.push(entry);
  try {
    const response = await registerDoctor(
      request(options.input ?? apply),
      { ...config, ...options.configuration },
      options.trustedIp === undefined ? ip : options.trustedIp,
      (task) => {
        work.push(task);
        if (options.deferFails) throw new Error(unsafeDetail);
      },
      options.transport ?? (() => Promise.reject(new Error("Unexpected HTTP call"))),
    );
    await Promise.all(work);
    const status = options.status ?? 503;
    check(response.status === status, "Unexpected response status");
    const publicResponse = await response.json();
    const expectedResponse = status === 503
      ? { error: "unavailable" }
      : status === 202 ? { status: "pending" }
      : { status: "pending_review", user_id: id };
    check(JSON.stringify(publicResponse) === JSON.stringify(expectedResponse));
    const expectedEntry = ["register_doctor", code];
    const expected: (string | number)[] = [...expectedEntry];
    if (options.upstreamStatus !== undefined) expected.push(options.upstreamStatus);
    if (options.authErrorCode !== undefined) expected.push(options.authErrorCode);
    check(JSON.stringify(entries) === JSON.stringify([expected]), "Unexpected diagnostic");
    check(sensitive.every((value) => !JSON.stringify(entries).includes(value)));
  } finally {
    console.error = originalError;
  }
}

for (const [code, configuration] of [
  ["missing_supabase_url", { url: "" }],
  ["invalid_supabase_url", { url: "invalid-url" }],
  ["missing_service_role_key", { serviceKey: " " }],
  ["missing_anon_key", { publicKey: "" }],
  ["missing_rate_secret", { rateSecret: "" }],
  ["invalid_rate_secret", { rateSecret: "not-hex" }],
] as const) {
  Deno.test(code, () => expectDiagnostic(code, { configuration }));
}

for (const [code, trustedIp] of [
  ["missing_ip_header", null],
  ["invalid_ip_header", "192.0.2.1, 192.0.2.2"],
  ["invalid_scoped_ipv6", "fe80::1%eth0"],
] as const) {
  Deno.test(code, () => expectDiagnostic(
    code === "invalid_scoped_ipv6" ? "invalid_ip_header" : code, { trustedIp },
  ));
}

function mockDoctorUpstream(overrides: Record<string, () => Response>) {
  let created = false;
  const mock: typeof fetch = async (input) => {
    const route = new URL(String(input)).pathname.split("/").pop()!;
    if (overrides[route]) return overrides[route]();
    switch (route) {
      case limiter:
      case proof:
        return Response.json(true);
      case pending:
        return Response.json(created ? id : null);
      case stage:
        return Response.json(id);
      case "users":
        created = true;
        return Response.json({ id });
      case "verify":
        return Response.json({
          user: { id, email, email_confirmed_at: "fixture" },
          access_token: "fixture-session",
        });
      case "user":
      case "otp":
      case "logout":
        return new Response(null, { status: 204 });
      default:
        throw new Error(unsafeDetail);
    }
  };
  return mock;
}

for (const name of [limiter, pending, stage, proof]) {
  const input = name === pending || name === proof ? verify : apply;
  const status = name === stage ? 202 : 503;
  const overrides: Record<string, () => Response> = name === proof
    ? { [pending]: () => Response.json(id) }
    : {};
  const httpStatus = name === limiter ? 404 : name === pending ? 403 : 500;
  for (const [failure, response, upstreamStatus] of [
    ["rpc_failed", () => new Response(unsafeDetail, { status: httpStatus }), httpStatus],
    ["rpc_transport_failed", () => { throw new Error(unsafeDetail); }, undefined],
    ["rpc_timeout", () => { throw new DOMException(unsafeDetail, "TimeoutError"); }, undefined],
    ["rpc_invalid_json", () => new Response(unsafeDetail), undefined],
    ["rpc_invalid_result", () => Response.json({ invalid: unsafeDetail }), undefined],
  ] as const) {
    const code = failure + ":" + name;
    Deno.test(code, () => expectDiagnostic(code, {
      status, upstreamStatus, input,
      transport: mockDoctorUpstream({ ...overrides, [name]: response }),
    }));
  }
}

for (const [route, operation, status] of [
  ["users", "create_user", 202],
  ["otp", "send_otp", 202],
  ["verify", "verify_otp", 503],
  ["user", "set_password", 503],
  ["logout", "logout", 200],
] as const) {
  const overrides: Record<string, () => Response> = status === 202
    ? {}
    : { [pending]: () => Response.json(id) };
  for (const [failure, response, upstreamStatus] of [
    ["auth_http_failed", () => new Response(unsafeDetail, { status: 502 }), 502],
    ["auth_transport_failed", () => { throw new Error(unsafeDetail); }, undefined],
    ["auth_timeout", () => { throw new DOMException(unsafeDetail, "TimeoutError"); }, undefined],
  ] as const) {
    const code = failure + ":" + operation;
    Deno.test(code, () => expectDiagnostic(code, {
      status, upstreamStatus, input: status === 202 ? apply : verify,
      transport: mockDoctorUpstream({ ...overrides, [route]: response }),
    }));
  }
}

const authCodeScenarios = [
  ["users", "create_user", "email_exists", "email_exists", 422],
  ["users", "create_user", "user_already_exists", "user_already_exists", 422],
  ["users", "create_user", "weak_password", "weak_password", 422],
  ["users", "create_user", "email_address_invalid", "email_address_invalid", 422],
  ["users", "create_user", unsafeDetail, undefined, 422],
  ["users", "create_user", "unrecognized_auth_error", undefined, 422],
  ["users", "create_user", undefined, undefined, 422],
  ["otp", "send_otp", "email_address_not_authorized", "email_address_not_authorized", 400],
] as const;
for (const [index, [route, operation, upstreamCode, loggedCode, upstreamStatus]]
    of authCodeScenarios.entries()) {
  Deno.test("Code Auth filtré : " + operation + " #" + (index + 1), async () => {
    const calls: string[] = [];
    const simulate = mockDoctorUpstream({
      [route]: () => Response.json(
        { error_code: upstreamCode, msg: unsafeDetail },
        { status: upstreamStatus },
      ),
    });
    const mock: typeof fetch = (input, options) => {
      calls.push(new URL(String(input)).pathname);
      return simulate(input, options);
    };
    await expectDiagnostic("auth_http_failed:" + operation, {
      status: 202, upstreamStatus, authErrorCode: loggedCode, transport: mock,
    });
    check(calls.includes("/auth/v1/otp") === (route === "otp"));
  });
}

Deno.test("Renvoi : uniquement pour un dossier candidat en attente, sans créer de compte", async () => {
  for (const stagedId of [id, null]) {
    const calls: string[] = [];
    const work: Promise<void>[] = [];
    const mock: typeof fetch = async (input, options) => {
      const path = new URL(String(input)).pathname;
      calls.push(path);
      const body = JSON.parse(String(options?.body));
      if (path.endsWith(limiter)) return Response.json(true);
      if (path.endsWith(pending)) {
        check(body.p_email === email);
        return Response.json(stagedId);
      }
      check(path === "/auth/v1/otp");
      check(body.email === email && body.create_user === false);
      return new Response(null, { status: 204 });
    };
    const result = await registerDoctor(
      request({ action: "resend", email }), config, ip, (task) => work.push(task), mock,
    );
    await Promise.all(work);
    check(result.status === 202);
    check(JSON.stringify(await result.json()) === '{"status":"pending"}');
    check(calls.length === (stagedId ? 3 : 2));
    check(calls.includes("/auth/v1/otp") === Boolean(stagedId));
  }
});

for (const [code, route, response] of [
  ["auth_invalid_json:verify_otp", "verify", () => new Response(unsafeDetail)],
  ["auth_invalid_result:verify_otp", "verify", () => Response.json(null)],
  ["email_proof_not_recorded", proof, () => Response.json(false)],
] as const) {
  Deno.test(code, () => expectDiagnostic(code, {
    input: verify,
    transport: mockDoctorUpstream({ [pending]: () => Response.json(id), [route]: response }),
  }));
}

Deno.test("rate_fingerprint_failed", async () => {
  Object.defineProperty(crypto.subtle, "sign", {
    configurable: true,
    value: () => Promise.reject(new Error(unsafeDetail)),
  });
  try {
    await expectDiagnostic("rate_fingerprint_failed");
  } finally {
    Reflect.deleteProperty(crypto.subtle, "sign");
  }
});

Deno.test("background_schedule_failed", () => expectDiagnostic(
  "background_schedule_failed",
  { deferFails: true, transport: mockDoctorUpstream({}) },
));

Deno.test("pending_application_missing_after_create", () => expectDiagnostic(
  "pending_application_missing_after_create",
  { status: 202, transport: mockDoctorUpstream({ [pending]: () => Response.json(null) }) },
));

Deno.test("unexpected_registration_failure", () => expectDiagnostic(
  "unexpected_registration_failure",
  {
    transport: mockDoctorUpstream({
      [limiter]: () => Object.defineProperty(Response.json(true), "ok", {
        get: () => { throw new Error(unsafeDetail); },
      }),
    }),
  },
));

Deno.test("Candidature : réponse identique, compte provisoire et renvoi sûr", async () => {
  let reference: string | undefined;
  for (const scenario of ["new", "duplicate", "pending", "limited"]) {
    const calls: string[] = [];
    const work: Promise<void>[] = [];
    const mock: typeof fetch = async (input, options) => {
      const path = new URL(String(input)).pathname.split("/").pop()!;
      calls.push(path);
      const body = JSON.parse(String(options?.body));
      switch (path) {
        case "cardio_consume_doctor_registration_attempt":
          check(!JSON.stringify(body).includes(email));
          check(!JSON.stringify(body).includes(ip));
          return Response.json(scenario !== "limited");
        case "cardio_pending_doctor_application":
          return Response.json(scenario === "pending" || calls.includes("users") ? id : null);
        case "cardio_stage_doctor_application":
          check(body.p_order_number === apply.order_number);
          return Response.json(id);
        case "users":
          check(body.email_confirm === false);
          check(body.password !== verify.password && body.password.length > 32);
          check(body.app_metadata.cardio_request === "pending_doctor");
          check(body.app_metadata.cardio_doctor_application === id);
          check(!JSON.stringify(body).includes(apply.order_number));
          return Response.json({}, { status: scenario === "duplicate" ? 422 : 200 });
        case "otp":
          check(body.email === email && body.create_user === false);
          return Response.json({});
        default:
          throw new Error("Unexpected route");
      }
    };
    const response = await registerDoctor(request(apply), config, ip, (task) => work.push(task), mock);
    check(response.status === 202);
    const body = await response.text();
    reference ??= body;
    check(body === reference);
    await Promise.all(work);
    check(calls.includes("users") === (scenario === "new" || scenario === "duplicate"));
    check(calls.includes("otp") === (scenario === "new" || scenario === "pending"));
    if (scenario === "limited") check(calls.length === 1);
  }
});

Deno.test("Aucun accès avec une IP non fiable ou un rôle envoyé par le client", async () => {
  let calls = 0;
  const mock: typeof fetch = async () => {
    calls++;
    return Response.json(false);
  };
  const defer = () => { throw new Error("Unexpected background task"); };
  check((await registerDoctor(request({ ...apply, role: "doctor" }), config, ip, defer, mock)).status === 400);
  check((await registerDoctor(request({ ...apply, is_active: true }), config, ip, defer, mock)).status === 400);
  check((await registerDoctor(request(apply), config, null, defer, mock)).status === 503);
  check(calls === 0);
});

Deno.test("OTP : cinq caractères sont refusés avant tout appel amont", async () => {
  let calls = 0;
  const mock: typeof fetch = () => {
    calls++;
    return Promise.resolve(Response.json(true));
  };
  const response = await registerDoctor(
    request({ ...verify, password: "Aa1!b" }), config, ip, () => {}, mock,
  );
  check(response.status === 400);
  check(calls === 0);
});

Deno.test("OTP : mot de passe de six caractères réservé au titulaire vérifié", async () => {
  for (const scenario of ["unknown", "wrong", "mismatch", "success"]) {
    const events: string[] = [];
    const mock: typeof fetch = async (input, options) => {
      const path = new URL(String(input)).pathname.split("/").pop()!;
      events.push(path);
      switch (path) {
        case "cardio_consume_doctor_registration_attempt":
          return Response.json(true);
        case "cardio_pending_doctor_application":
          return Response.json(scenario === "unknown" ? null : id);
        case "verify":
          return scenario === "wrong"
            ? Response.json({}, { status: 403 })
            : Response.json({
              user: { id: scenario === "mismatch" ? "wrong-id" : id, email, email_confirmed_at: "fixture" },
              access_token: "fixture-session",
            });
        case "user":
          check(options?.method === "PUT");
          check(new Headers(options?.headers).get("Authorization") === "Bearer fixture-session");
          check(JSON.parse(String(options?.body)).password === verify.password);
          return Response.json({ id });
        case "cardio_verify_doctor_application_email":
          check(JSON.parse(String(options?.body)).p_user_id === id);
          return Response.json(true);
        case "logout":
          check(new URL(String(input)).searchParams.get("scope") === "local");
          return new Response(null, { status: 204 });
        default:
          throw new Error("Unexpected route");
      }
    };
    const response = await registerDoctor(request(verify), config, ip, () => {}, mock);
    const body = await response.json();
    check(response.status === (scenario === "success" ? 200 : 400));
    check(events.includes("user") === (scenario === "success"));
    check(events.includes("cardio_verify_doctor_application_email") === (scenario === "success"));
    check(events.includes("logout") === (scenario === "success" || scenario === "mismatch"));
    if (scenario === "success") {
      check(Object.keys(body).sort().join() === "status,user_id");
      check(body.status === "pending_review");
    } else {
      check(JSON.stringify(body) === '{"error":"invalid_request"}');
    }
  }
});
