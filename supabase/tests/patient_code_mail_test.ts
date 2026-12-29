import { sendPatientCode } from "../functions/_shared/patient_code_mail.ts";

for (const [status, result] of [[201, "sent"], [429, "provider_failed"]] as const) {
  Deno.test("Brevo mock HTTP " + status, async () => {
    const mail: typeof fetch = async (url, options) => {
      const payload = JSON.parse(String(options?.body));
      if (String(url) !== "https://api.brevo.com/v3/smtp/email" ||
          payload.to[0].email !== "patient@example.invalid" ||
          payload.subject !== "Code CardioCare" ||
          !payload.textContent.includes("fake-request") ||
          !payload.textContent.includes("fake-code") ||
          !payload.textContent.includes("24 heures") ||
          new Headers(options?.headers).get("api-key") !== "fixture") {
        throw new Error("Fixture email invalid");
      }
      return new Response(null, { status });
    };
    const delivery = await sendPatientCode(
      { mailKey: "fixture", mailSender: "sender@example.invalid" },
      "patient@example.invalid", "fake-request", "fake-code", mail,
    );
    if (delivery !== result) throw new Error("Wrong delivery status");
  });
}
