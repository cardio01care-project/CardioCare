Deno.test("Offline Grant RS256", async () => {

  function check(condition, label) {
    if (!condition) throw new Error("FAIL: " + label);
    console.log("PASS: " + label);
  }

  const keys = await crypto.subtle.generateKey(
    {
      name: "RSASSA-PKCS1-v1_5",
      modulusLength: 2048,
      publicExponent: new Uint8Array([1, 0, 1]),
      hash: "SHA-256"
    },
    true,
    ["sign", "verify"]
  );

  const privateBytes = new Uint8Array(
    await crypto.subtle.exportKey("pkcs8", keys.privateKey)
  );

  Deno.env.set(
    "OFFLINE_PRIVATE_KEY",
    btoa(String.fromCharCode(...privateBytes))
  );

  Deno.env.set("SUPABASE_URL", "http://127.0.0.1:1");
  Deno.env.set("SUPABASE_ANON_KEY", "fixture");
  Deno.env.set("OFFLINE_ISSUER", "cardiocare-local-test");

  const durations = {
    patient: 60,
    doctor: 120,
    secretary: 180
  };

  for (const [role, ttl] of Object.entries(durations)) {
    Deno.env.set(
      "OFFLINE_TTL_" + role.toUpperCase(),
      String(ttl)
    );
  }

  const identity = "test-user";

  const validRow = {
    user_id: identity,
    role: "patient",
    is_active: true,
    permissions_version: 2
  };

  let row = { ...validRow };
  let authStatus = 200;
  let handler;

  const originalServe = Deno.serve;
  const originalFetch = globalThis.fetch;

  Deno.serve = (callback) => {
    handler = callback;
    return {};
  };

  globalThis.fetch = async (input, options) => {
    const url = new URL(input);

    if (url.origin !== "http://127.0.0.1:1") {
      throw new Error("External request forbidden");
    }

    const headers = new Headers(options.headers);

    if (
      authStatus !== 200 ||
      headers.get("Authorization") !== "Bearer fixture"
    ) {
      return Response.json({}, { status: 401 });
    }

    if (url.pathname === "/auth/v1/user") {
      return Response.json({
        id: identity,
        user_metadata: { role: "doctor" }
      });
    }

    if (url.pathname === "/rest/v1/account_roles") {
      return Response.json(row ? [row] : []);
    }

    throw new Error("Unexpected endpoint");
  };

  function decode(value) {
    return Uint8Array.from(
      atob(value.replace(/-/g, "+").replace(/_/g, "/")),
      c => c.charCodeAt(0)
    );
  }

  async function call(token = "fixture") {
    return handler(new Request("http://localhost", {
      method: "POST",
      headers: token
        ? { Authorization: "Bearer " + token }
        : {}
    }));
  }

  try {
    await import("../functions/issue-offline-grant/index.ts");

    check(typeof handler === "function", "Handler loaded");

    check((await call(null)).status === 401, "Anonymous denied");

    check((await call("invalid")).status === 401, "Invalid token");

    for (const role of Object.keys(durations)) {

      row = { ...validRow, role };

      const response = await call();

      check(response.status === 200, role + " authorized");

      const result = await response.json();
      const [header, payload, signature] = result.grant.split(".");

      const claims = JSON.parse(
        new TextDecoder().decode(decode(payload))
      );

      const jwtHeader = JSON.parse(
        new TextDecoder().decode(decode(header))
      );

      const verified = await crypto.subtle.verify(
        "RSASSA-PKCS1-v1_5",
        keys.publicKey,
        decode(signature),
        new TextEncoder().encode(header + "." + payload)
      );

      check(jwtHeader.alg === "RS256", role + " algorithm");
      check(verified, role + " valid signature");
      check(claims.sub === identity, role + " identity");
      check(claims.role === role, role + " official role");
      check(claims.permissions_version === 2, role + " version");
      check(claims.is_active === true, role + " active");
      check(claims.aud === "cardiocare-offline", role + " audience");
      check(claims.iss === "cardiocare-local-test", role + " issuer");

      check(
        claims.exp - claims.iat === durations[role] &&
        claims.exp > Math.floor(Date.now() / 1000),
        role + " expiration claims"
      );

      const tampered = await crypto.subtle.verify(
        "RSASSA-PKCS1-v1_5",
        keys.publicKey,
        decode(signature),
        new TextEncoder().encode(header + "." + payload + "x")
      );

      check(!tampered, role + " tampering rejected");
    }

    row = null;
    check((await call()).status === 403, "Missing role denied");

    row = { ...validRow, is_active: false };
    check((await call()).status === 403, "Suspended denied");

    row = { ...validRow, user_id: "other-user" };
    check((await call()).status === 403, "Wrong identity denied");

    row = { ...validRow, role: "admin" };
    check((await call()).status === 403, "Unknown role denied");

    row = { ...validRow, permissions_version: 0 };
    check((await call()).status === 403, "Invalid version denied");

    row = { ...validRow };
    Deno.env.set("OFFLINE_TTL_PATIENT", "604801");

    check((await call()).status === 503, "Excessive TTL denied");

    Deno.env.set("OFFLINE_TTL_PATIENT", "60");

    authStatus = 401;
    check((await call()).status === 401, "Revoked auth denied");

    authStatus = 200;
    Deno.env.delete("OFFLINE_PRIVATE_KEY");

    check((await call()).status === 503, "Missing private key denied");

  } finally {
    Deno.serve = originalServe;
    globalThis.fetch = originalFetch;
    Deno.env.delete("OFFLINE_PRIVATE_KEY");
  }
});