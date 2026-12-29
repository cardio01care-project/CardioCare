import {
  fingerprint,
  identityReferenceDigest,
  normalizeIdentity,
} from "../functions/_shared/patient_identity.ts";

const secret = "a".repeat(64);
const requestId = "33333333-3333-4333-8333-333333333333";

function assert(
  condition: unknown,
  message: string,
): asserts condition {
  if (!condition) throw new Error(message);
}

Deno.test("01 - Normalisation identique", async () => {
  const first = await identityReferenceDigest(
    secret, requestId, "  José\u00A0  Álvarez ", " ab123 ",
  );

  const second = await identityReferenceDigest(
    secret, requestId, "JOSE\u0301 ÁLVAREZ", "AB123",
  );

  assert(first === second, "Normalization differs");
});

Deno.test("02 - Accents significatifs", async () => {
  const a = await identityReferenceDigest(
    secret, requestId, "Élodie Martin", "AB123",
  );

  const b = await identityReferenceDigest(
    secret, requestId, "Elodie Martin", "AB123",
  );

  assert(a !== b, "Accents incorrectly removed");
});

Deno.test("03 - CIN différent", async () => {
  const a = await identityReferenceDigest(
    secret, requestId, "Ahmed Test", "AB123",
  );

  const b = await identityReferenceDigest(
    secret, requestId, "Ahmed Test", "AB999",
  );

  assert(a !== b, "Different CIN accepted");
});

Deno.test("04 - Request ID différent", async () => {
  const a = await identityReferenceDigest(
    secret, requestId, "Ahmed Test", "AB123",
  );

  const b = await identityReferenceDigest(
    secret,
    "44444444-4444-4444-8444-444444444444",
    "Ahmed Test",
    "AB123",
  );

  assert(a !== b, "Request IDs not isolated");
});

Deno.test("05 - HMAC domain prefix", async () => {
  const identity = normalizeIdentity("Ahmed Test", "AB123", "");

  const expected = await fingerprint(secret, [
    "identity-reference:v1",
    requestId,
    identity.fullName,
    identity.cin,
  ]);

  const actual = await identityReferenceDigest(
    secret, requestId, "Ahmed Test", "AB123",
  );

  assert(actual === expected, "Incorrect domain prefix");
  assert(/^[0-9a-f]{64}$/.test(actual), "Invalid HMAC");
});

Deno.test("06 - Secret invalide", async () => {
  let rejected = false;

  try {
    await identityReferenceDigest(
      "invalid-secret", requestId, "Ahmed Test", "AB123",
    );
  } catch {
    rejected = true;
  }

  assert(rejected, "Invalid secret accepted");
});