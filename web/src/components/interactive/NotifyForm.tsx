"use client";

import { Check } from "lucide-react";
import { useState } from "react";
import { cta } from "@/content/copy";

const EMAIL = /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/;

export default function NotifyForm() {
  const [email, setEmail] = useState("");
  const [state, setState] = useState<"idle" | "error" | "sending" | "done" | "failed">("idle");

  async function submit(e: React.FormEvent) {
    e.preventDefault();
    if (!EMAIL.test(email.trim())) {
      setState("error");
      return;
    }
    setState("sending");
    try {
      const res = await fetch("/api/notify", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ email: email.trim() }),
      });
      setState(res.ok ? "done" : res.status === 400 ? "error" : "failed");
    } catch {
      setState("failed");
    }
  }

  if (state === "done") {
    return (
      <p
        role="status"
        className="flex min-h-11 items-center gap-3 border-2 border-hard bg-stage px-4 py-2 text-[14px]"
        style={{ borderRadius: 6 }}
      >
        <Check size={16} className="shrink-0 text-accent-text" aria-hidden />
        {cta.success}
      </p>
    );
  }

  const invalid = state === "error";
  return (
    <form onSubmit={submit} noValidate>
      <div className="flex flex-col gap-3 sm:flex-row">
        <div className="flex-1">
          <label htmlFor="notify-email" className="sr-only">
            Email address
          </label>
          <input
            id="notify-email"
            name="email"
            type="email"
            autoComplete="email"
            inputMode="email"
            placeholder={cta.placeholder}
            value={email}
            onChange={(e) => {
              setEmail(e.target.value);
              if (state === "error" || state === "failed") setState("idle");
            }}
            aria-invalid={invalid}
            aria-describedby={invalid || state === "failed" ? "notify-msg" : undefined}
            className="h-11 w-full border-2 bg-stage px-4 text-[15px] text-ink placeholder:text-ink-muted"
            style={{ borderRadius: 6, borderColor: invalid ? "var(--accent-text)" : "var(--border)" }}
          />
        </div>
        <button type="submit" className="btn btn-primary" disabled={state === "sending"}>
          {cta.button}
        </button>
      </div>
      <p id="notify-msg" role="alert" className="t-caption mt-2 min-h-[16px] !normal-case" style={{ color: "var(--accent-text)" }}>
        {invalid ? cta.error : state === "failed" ? "Something went wrong. Please try again in a moment." : ""}
      </p>
    </form>
  );
}
