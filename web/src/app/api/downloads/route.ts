import { timingSafeEqual } from "node:crypto";
import { readDownloadStats } from "@/lib/downloadStats";

export const dynamic = "force-dynamic";

function matches(given: string, secret: string) {
  const a = Buffer.from(given);
  const b = Buffer.from(secret);
  return a.length === b.length && timingSafeEqual(a, b);
}

/**
 * The download numbers, behind a password: send it in the x-stats-key header (it is checked against
 * STATS_SECRET). The console command `islandia.downloads("<password>")` calls this.
 */
export async function GET(request: Request) {
  const secret = process.env.STATS_SECRET;
  const given = request.headers.get("x-stats-key") ?? "";
  if (!secret || !given || !matches(given, secret)) {
    await new Promise((r) => setTimeout(r, 500)); // slows down guessing
    return Response.json({ error: "Unauthorized" }, { status: 401, headers: { "Cache-Control": "no-store" } });
  }
  try {
    const stats = await readDownloadStats();
    if (!stats) return Response.json({ error: "The database is not configured." }, { status: 503 });
    return Response.json(stats, { headers: { "Cache-Control": "no-store" } });
  } catch (err) {
    console.error("[downloads] could not read the counts:", err);
    return Response.json({ error: "Could not read the counts." }, { status: 502 });
  }
}
