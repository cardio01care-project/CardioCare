const encoder = new TextEncoder();

export function normalizeCin(value: string): string | null {
  const normalized = value.replace(/[\s-]/g, "").toUpperCase();
  if (!normalized || encoder.encode(normalized).length > 64 ||
      [...normalized].some((char) => char.charCodeAt(0) < 32 || char.charCodeAt(0) === 127)) {
    return null;
  }
  return normalized;
}

function parseKey(value: string): Uint8Array<ArrayBuffer> {
  if (!/^[0-9a-f]{64}$/i.test(value)) throw new Error("invalid_cin_key");
  return Uint8Array.from(value.match(/../g)!, (byte) => parseInt(byte, 16));
}

function hex(bytes: Uint8Array): string {
  return Array.from(bytes, (byte) => byte.toString(16).padStart(2, "0")).join("");
}

export async function revealPatientCin(
  encrypted: string,
  requestId: string,
  encryptionKey: string,
): Promise<string> {
  if (!/^v1:[0-9a-f]{24}:([0-9a-f]{2}){17,80}$/.test(encrypted)) {
    throw new Error("invalid_cin_ciphertext");
  }
  const [, nonce, ciphertext] = encrypted.split(":");
  const decode = (value: string) =>
    Uint8Array.from(value.match(/../g)!, (byte) => parseInt(byte, 16));
  const key = await crypto.subtle.importKey(
    "raw", parseKey(encryptionKey), "AES-GCM", false, ["decrypt"],
  );
  const bytes = await crypto.subtle.decrypt({
    name: "AES-GCM", iv: decode(nonce), additionalData: encoder.encode(requestId),
  }, key, decode(ciphertext));
  return new TextDecoder().decode(bytes);
}

export async function protectPatientCin(
  cin: string,
  requestId: string,
  encryptionKey: string,
  hmacKey: string,
): Promise<{ encrypted: string; hash: string }> {
  const encryption = parseKey(encryptionKey);
  const signing = parseKey(hmacKey);
  if (encryptionKey.toLowerCase() === hmacKey.toLowerCase()) {
    throw new Error("invalid_cin_key");
  }
  const aes = await crypto.subtle.importKey("raw", encryption, "AES-GCM", false, ["encrypt"]);
  const hmac = await crypto.subtle.importKey(
    "raw",
    signing,
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const nonce = crypto.getRandomValues(new Uint8Array(12));
  const ciphertext = await crypto.subtle.encrypt(
    { name: "AES-GCM", iv: nonce, additionalData: encoder.encode(requestId) },
    aes,
    encoder.encode(cin),
  );
  const hash = await crypto.subtle.sign("HMAC", hmac, encoder.encode("cardiocare:cin:v1:" + cin));
  return {
    encrypted: "v1:" + hex(nonce) + ":" + hex(new Uint8Array(ciphertext)),
    hash: hex(new Uint8Array(hash)),
  };
}
