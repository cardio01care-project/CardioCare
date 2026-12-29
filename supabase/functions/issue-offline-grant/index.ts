function json(data: unknown, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: {
      "Content-Type": "application/json",
      "Cache-Control": "no-store",
    },
  });
}

function base64url(bytes: Uint8Array): string {
  return btoa(String.fromCharCode(...bytes))
    .replace(/=/g, "")
    .replace(/\+/g, "-")
    .replace(/\//g, "_");
}

function encode(data: unknown): string {
  return base64url(
    new TextEncoder().encode(JSON.stringify(data)),
  );
}

Deno.serve(async (req) => {
  if (req.method !== "POST") {
    return json({ error: "Method not allowed" }, 405);
  }

  const authorization = req.headers.get("Authorization");

  if (!authorization || !/^Bearer\s+\S+$/i.test(authorization)) {
    return json({ error: "Unauthorized" }, 401);
  }

  try {
    const url = Deno.env.get("SUPABASE_URL")
      ?.replace(/\/+$/, "");
    const anon = Deno.env.get("SUPABASE_ANON_KEY");
    const privateKey = Deno.env.get("OFFLINE_PRIVATE_KEY");
    const issuer = Deno.env.get("OFFLINE_ISSUER");

    if (!url || !anon || !privateKey || !issuer) {
      return json({ error: "Service unavailable" }, 503);
    }

    const headers = {
      apikey: anon,
      Authorization: authorization,
    };

    const identityResponse = await fetch(
      `${url}/auth/v1/user`,
      { headers },
    );

    if (!identityResponse.ok) {
      const status = identityResponse.status;
      return json(
        { error: "Identity verification failed" },
        status === 401 || status === 403 ? 401 : 503,
      );
    }

    const identity = await identityResponse.json();

    if (typeof identity.id !== "string" || !identity.id) {
      return json({ error: "Unauthorized" }, 401);
    }

    const roleUrl = new URL(`${url}/rest/v1/account_roles`);

    roleUrl.searchParams.set(
      "select",
      "user_id,role,is_active,permissions_version",
    );

    roleUrl.searchParams.set(
      "user_id",
      `eq.${identity.id}`,
    );

    const roleResponse = await fetch(roleUrl, { headers });

    if (!roleResponse.ok) {
      return json({ error: "Authorization failed" }, 503);
    }

    const rows = await roleResponse.json();

    if (!Array.isArray(rows) || rows.length !== 1) {
      return json({ error: "Access denied" }, 403);
    }

    const row = rows[0];

    if (
      row.user_id !== identity.id ||
      row.is_active !== true ||
      !Number.isSafeInteger(row.permissions_version) ||
      row.permissions_version < 1 ||
      !["patient", "doctor", "secretary"].includes(row.role)
    ) {
      return json({ error: "Access denied" }, 403);
    }

    const ttl = Number(
      Deno.env.get(`OFFLINE_TTL_${row.role.toUpperCase()}`)
    );

    const maxTTL = row.role === "patient"
      ? 604800
      : 86400;

    if (
      !Number.isSafeInteger(ttl) ||
      ttl <= 0 ||
      ttl > maxTTL
    ) {
      return json({ error: "Invalid server configuration" }, 503);
    }

    const pem = privateKey
      .replace("-----BEGIN PRIVATE KEY-----", "")
      .replace("-----END PRIVATE KEY-----", "")
      .replace(/\s/g, "");

    const key = await crypto.subtle.importKey(
      "pkcs8",
      Uint8Array.from(atob(pem), c => c.charCodeAt(0)),
      {
        name: "RSASSA-PKCS1-v1_5",
        hash: "SHA-256",
      },
      false,
      ["sign"],
    );

    if ((key.algorithm as RsaHashedKeyAlgorithm).modulusLength < 2048) {
      return json({ error: "Invalid signing key" }, 503);
    }

    const now = Math.floor(Date.now() / 1000);

    const payload = {
      sub: identity.id,
      role: row.role,
      permissions_version: row.permissions_version,
      is_active: true,
      iss: issuer,
      aud: "cardiocare-offline",
      iat: now,
      exp: now + ttl,
    };

    const unsigned = [
      encode({ alg: "RS256", typ: "JWT" }),
      encode(payload),
    ].join(".");

    const signature = await crypto.subtle.sign(
      "RSASSA-PKCS1-v1_5",
      key,
      new TextEncoder().encode(unsigned),
    );

    return json({
      grant: `${unsigned}.${base64url(new Uint8Array(signature))}`,
      expires_at: payload.exp,
    });

  } catch {
    return json({ error: "Service unavailable" }, 503);
  }
});