import "server-only";

/**
 * The download counter, kept in Supabase (see web/supabase/schema.sql). It talks to Supabase's
 * REST API with the service role key, which only ever lives on the server.
 *
 * Environment: SUPABASE_URL (or NEXT_PUBLIC_SUPABASE_URL) and SUPABASE_SECRET_KEY (a key that starts
 * with sb_secret_; the older SUPABASE_SERVICE_ROLE_KEY also works).
 */

function config() {
  const url = (process.env.SUPABASE_URL ?? process.env.NEXT_PUBLIC_SUPABASE_URL)?.replace(/\/+$/, "");
  const key = process.env.SUPABASE_SECRET_KEY ?? process.env.SUPABASE_SERVICE_ROLE_KEY;
  return url && key ? { url, key } : null;
}

function headers(key: string) {
  // The new sb_secret_ keys go in the apikey header only; the older JWT service role keys also
  // want to be sent as a bearer token.
  const base = { apikey: key, "Content-Type": "application/json" };
  return key.startsWith("sb_") ? base : { ...base, Authorization: `Bearer ${key}` };
}

/** Adds one download to today's count. Never throws: counting must not get in the way of a download. */
export async function recordDownload(): Promise<void> {
  const c = config();
  if (!c) return;
  try {
    const res = await fetch(`${c.url}/rest/v1/rpc/increment_download`, {
      method: "POST",
      headers: headers(c.key),
      body: "{}",
      signal: AbortSignal.timeout(5000),
    });
    if (!res.ok) console.error("[downloads] could not record a download:", res.status);
  } catch (err) {
    console.error("[downloads] could not record a download:", err);
  }
}

export type DownloadStats = {
  total: number;
  today: number;
  last7Days: number;
  /** Newest first, UTC days. */
  days: { day: string; count: number }[];
};

export async function readDownloadStats(): Promise<DownloadStats | null> {
  const c = config();
  if (!c) return null;
  const res = await fetch(`${c.url}/rest/v1/download_counts?select=day,count&order=day.desc`, {
    headers: headers(c.key),
    cache: "no-store",
    signal: AbortSignal.timeout(8000),
  });
  if (!res.ok) throw new Error(`Supabase answered ${res.status}`);
  const rows = ((await res.json()) as { day: string; count: number | string }[]).map((r) => ({
    day: r.day,
    count: Number(r.count),
  }));
  const todayUtc = new Date().toISOString().slice(0, 10);
  const weekAgo = new Date(Date.now() - 6 * 86_400_000).toISOString().slice(0, 10); // today + the 6 days before
  return {
    total: rows.reduce((sum, r) => sum + r.count, 0),
    today: rows.find((r) => r.day === todayUtc)?.count ?? 0,
    last7Days: rows.filter((r) => r.day >= weekAgo).reduce((sum, r) => sum + r.count, 0),
    days: rows.slice(0, 14),
  };
}
