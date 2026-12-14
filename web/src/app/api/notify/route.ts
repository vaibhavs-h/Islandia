const EMAIL = /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/;

/**
 * Release-notification sign-ups. Validates the address, then forwards it to NOTIFY_WEBHOOK_URL
 * if one is configured (a form service, a Slack/Discord webhook, an automation). With no webhook
 * set it only logs, so sign-ups are NOT kept anywhere: set the variable before launch.
 */
export async function POST(request: Request) {
  let email = "";
  try {
    const body = (await request.json()) as { email?: unknown };
    email = typeof body.email === "string" ? body.email.trim().toLowerCase() : "";
  } catch {
    return Response.json({ ok: false, error: "Invalid request." }, { status: 400 });
  }
  if (email.length > 254 || !EMAIL.test(email)) {
    return Response.json({ ok: false, error: "Enter a valid email address." }, { status: 400 });
  }

  const hook = process.env.NOTIFY_WEBHOOK_URL;
  if (!hook) {
    console.log(`[notify] sign-up (no NOTIFY_WEBHOOK_URL set, not stored): ${email}`);
    return Response.json({ ok: true });
  }
  try {
    const res = await fetch(hook, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ email, source: "islandia-site", at: new Date().toISOString() }),
    });
    if (!res.ok) throw new Error(`webhook ${res.status}`);
    return Response.json({ ok: true });
  } catch (err) {
    console.error("[notify] webhook failed", err);
    return Response.json({ ok: false, error: "Could not save your email." }, { status: 502 });
  }
}
