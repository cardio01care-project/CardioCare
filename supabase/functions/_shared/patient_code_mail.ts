export type PatientMailStatus = "sent" | "provider_failed" | "timeout";

export async function sendPatientCode(
  config: { mailKey?: string; mailSender?: string },
  email: string,
  requestId: string,
  code: string,
  transport: typeof fetch,
): Promise<PatientMailStatus> {
  if (!config.mailKey || !config.mailSender) return "provider_failed";
  try {
    const response = await transport("https://api.brevo.com/v3/smtp/email", {
      method: "POST",
      headers: { "api-key": config.mailKey, "Content-Type": "application/json" },
      body: JSON.stringify({
        sender: { email: config.mailSender },
        to: [{ email }],
        subject: "Code CardioCare",
        textContent: [
          "Identifiant de la demande : " + requestId,
          "Code temporaire : " + code,
          "Validité : 24 heures.",
          "Dans CardioCare, ouvrez « Activer mon compte » et saisissez votre e-mail, votre identité et le code.",
        ].join("\n"),
      }),
      redirect: "error",
      signal: AbortSignal.timeout(8000),
    });
    await response.body?.cancel();
    return response.status === 201 ? "sent" : "provider_failed";
  } catch (error) {
    return error instanceof DOMException && error.name === "TimeoutError"
      ? "timeout"
      : "provider_failed";
  }
}

export function maskPatientEmail(email: string): string {
  return email[0] + "***@" + email.split("@")[1];
}
