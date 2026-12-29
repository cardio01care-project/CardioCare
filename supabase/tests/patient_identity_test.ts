import {
  activationDigest,
  identityDigest,
  identityReferenceDigest,
  randomHex,
  verifyPatientIdentity,
} from "../functions/_shared/patient_identity.ts";
import { activatePatient } from "../functions/activate-patient/handler.ts";

function check(condition: boolean) {
  if (!condition) throw new Error("Assertion failed");
}

const config = {
  supabaseUrl: "http://127.0.0.1:56321",
  serviceKey: "test-key-not-real",
  secret: "ab".repeat(32),
};

const identity = {
  request_id: "12345678-1234-1234-1234-123456789abc",
  full_name: "Patient Test",
  cin: "TEST12345",
  code: "ab".repeat(16),
};

const email = "patient@example.invalid";
const testIp = "192.0.2.24";
const { request_id: requestId, ...fields } = identity;
const activationFields = { ...fields, email };

function request(data: object = activationFields) {
  return new Request("http://localhost/verify", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(data),
  });
}

Deno.test("HMAC stable apres normalisation", async () => {
  const first = await identityDigest(
    config.secret,
    identity.request_id,
    identity.full_name,
    identity.cin,
    identity.code,
  );

  const second = await identityDigest(
    config.secret,
    identity.request_id,
    " patient   test ",
    "test12345",
    identity.code.toUpperCase(),
  );

  check(first === second);
  check(/^[0-9a-f]{64}$/.test(first));
});

Deno.test("HMAC different pour mauvais CIN", async () => {
  const first = await identityDigest(
    config.secret,
    identity.request_id,
    identity.full_name,
    identity.cin,
    identity.code,
  );

  const second = await identityDigest(
    config.secret,
    identity.request_id,
    identity.full_name,
    "TEST99999",
    identity.code,
  );

  check(first !== second);
});

Deno.test("Tokens aleatoires", () => {
  const tokens = new Set(
    Array.from({ length: 100 }, () => randomHex()),
  );

  check(tokens.size === 100);
  check([...tokens].every((t) => /^[0-9a-f]{64}$/.test(t)));
});

Deno.test("Verification positive avec empreintes", async () => {
  let payload: Record<string, string> = {};

  const mock: typeof fetch = async (input, options) => {
    payload = JSON.parse(String(options?.body));

    if (String(input).endsWith("cardio_consume_patient_activation_attempt")) {
      check(Object.keys(payload).length === 2);
      check(!JSON.stringify(payload).includes(email));
      check(!JSON.stringify(payload).includes(testIp));
      return Response.json(true);
    }
    if (String(input).endsWith("cardio_resolve_patient_onboarding")) {
      check(payload.p_email === email);
      check(payload.p_patient_id === null);
      return Response.json(requestId);
    }
    check(String(input).endsWith("cardio_verify_patient_identity_for_email"));
    return Response.json(true);
  };

  const response = await verifyPatientIdentity(
    request({ ...activationFields, email: " PATIENT@EXAMPLE.INVALID " }),
    config,
    mock,
    testIp,
  );

  check(response.status === 200);
  check(response.headers.get("Cache-Control") === "no-store");

  const body = await response.json();

  check(body.status === "pending_approval");
  check(body.request_id === requestId);
  check(payload.p_request_id === requestId);
  check(payload.p_email === email);
  check(payload.p_identity_reference_digest === await identityReferenceDigest(
    config.secret, requestId, fields.full_name, fields.cin,
  ));

  check(
    payload.p_activation_digest === await activationDigest(
      config.secret,
      identity.request_id,
      body.activation_token,
    ),
  );

  check(
    payload.p_identity_digest === await identityDigest(
      config.secret,
      identity.request_id,
      identity.full_name,
      identity.cin,
      identity.code,
    ),
  );

  check(!JSON.stringify(payload).includes(identity.cin));
  check(!JSON.stringify(payload).includes(body.activation_token));
});

Deno.test("Refus identique pour dossier absent, preuve incorrecte ou limite atteinte", async () => {
  for (const failure of ["limit", "lookup", "proof"]) {
    const calls: string[] = [];
    const mock: typeof fetch = async (input) => {
      const url = String(input);
      calls.push(url);
      if (url.endsWith("cardio_consume_patient_activation_attempt")) {
        return Response.json(failure !== "limit");
      }
      if (url.endsWith("cardio_resolve_patient_onboarding")) {
        return Response.json(failure === "lookup" ? null : requestId);
      }
      return Response.json(false);
    };
    const response = await verifyPatientIdentity(request(), config, mock, testIp);
    check(response.status === 400);
    check(JSON.stringify(await response.json()) ===
      JSON.stringify({ error: "Verification refusee" }));
    check(calls.length === (failure === "limit" ? 1 : failure === "lookup" ? 2 : 3));
  }
});

Deno.test("Ancien identifiant refuse et IP fiable obligatoire", async () => {
  let calls = 0;
  const mock: typeof fetch = async () => {
    calls++;
    throw new Error("Unexpected RPC");
  };
  const legacy = await verifyPatientIdentity(request(identity), config, mock, testIp);
  check(legacy.status === 400);
  for (const ip of [null, "192.0.2.1, 192.0.2.2"]) {
    const response = await verifyPatientIdentity(request(), config, mock, ip);
    check(response.status === 503);
  }
  check(calls === 0);
});

Deno.test("Une autre IP ne partage pas le compteur de la meme adresse", async () => {
  const buckets: Array<Record<string, string>> = [];
  const mock: typeof fetch = async (input, options) => {
    check(String(input).endsWith("cardio_consume_patient_activation_attempt"));
    buckets.push(JSON.parse(String(options?.body)));
    return Response.json(false);
  };
  for (const [address, ip] of [
    [email, testIp],
    [email, "192.0.2.25"],
    ["other@example.invalid", testIp],
  ]) {
    await verifyPatientIdentity(
      request({ ...activationFields, email: address }),
      config,
      mock,
      ip,
    );
  }
  check(buckets.length === 3);
  check(buckets[0].p_email_ip_bucket !== buckets[1].p_email_ip_bucket);
  check(buckets[0].p_email_ip_bucket !== buckets[2].p_email_ip_bucket);
  check(buckets[0].p_ip_bucket === buckets[2].p_ip_bucket);
});

Deno.test("Refus format invalide avant RPC", async () => {
  const mock: typeof fetch = async () => {
    throw new Error("RPC must not be called");
  };

  const response = await verifyPatientIdentity(
    request({ ...activationFields, code: "123" }),
    config,
    mock,
    testIp,
  );

  check(response.status === 400);
});

Deno.test("Panne serveur sans token", async () => {
  const mock: typeof fetch = async () => {
    throw new Error("Network unavailable");
  };

  const response = await verifyPatientIdentity(
    request(),
    config,
    mock,
    testIp,
  );

  check(response.status === 503);
  check(!(await response.json()).activation_token);
});

Deno.test("Secret serveur invalide", async () => {
  const mock: typeof fetch = async () => Response.json(true);

  const response = await verifyPatientIdentity(
    request(),
    { ...config, secret: "" },
    mock,
    testIp,
  );

  check(response.status === 503);
});

Deno.test("Refus methode GET", async () => {
  const response = await verifyPatientIdentity(
    new Request("http://localhost/verify"),
    config,
  );

  check(response.status === 405);
});

Deno.test("Refus requete trop grande", async () => {
  const response = await verifyPatientIdentity(
    request({ ...activationFields, full_name: "X".repeat(5000) }),
    config,
  );

  check(response.status === 413);
});

Deno.test("Activation finale : lookup lie a l'identite Auth confirmee", async () => {
  const token = "cd".repeat(32);
  const patientId = "12345678-1234-1234-1234-123456789def";
  for (const ownsDossier of [true, false]) {
    let finalCalls = 0;
    const mock: typeof fetch = async (input, options) => {
      const url = String(input);
      if (url.endsWith("/auth/v1/user")) {
        return Response.json({ id: patientId, email, email_confirmed_at: "2026-12-15" });
      }
      const body = JSON.parse(String(options?.body));
      if (url.endsWith("cardio_resolve_patient_onboarding")) {
        check(body.p_email === email && body.p_patient_id === patientId);
        return Response.json(ownsDossier ? requestId : null);
      }
      check(url.endsWith("cardio_complete_patient_activation"));
      check(body.p_request_id === requestId && body.p_patient_id === patientId);
      check(body.p_activation_digest === await activationDigest(config.secret, requestId, token));
      finalCalls++;
      return Response.json(true);
    };
    const response = await activatePatient(
      new Request("http://localhost/activate", {
        method: "POST",
        headers: { Authorization: "Bearer fixture" },
        body: JSON.stringify({ activation_token: token }),
      }),
      { ...config, anonKey: "fixture" },
      mock,
    );
    check(response.status === (ownsDossier ? 200 : 403));
    check(finalCalls === (ownsDossier ? 1 : 0));
  }
});
