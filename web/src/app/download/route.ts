import { after } from "next/server";
import { recordDownload } from "@/lib/downloadStats";

// Never cached: every request has to reach this code so it can be counted.
export const dynamic = "force-dynamic";

const FILE = "/downloads/Islandia.dmg";
const NOT_A_PERSON = /bot|crawl|spider|slurp|preview|facebookexternalhit|embed|headless/i;

/**
 * The target of every Download button: counts the download, then sends the browser on to the file.
 * The file is too big to stream through a function, so this only redirects to it. The count is
 * written after the response, so a slow or broken database can never hold up (or break) a download.
 */
export function GET(request: Request) {
  const agent = request.headers.get("user-agent") ?? "";
  // Link checkers and crawlers (and HEAD requests, which fetch no file) are not downloads.
  if (request.method === "GET" && agent && !NOT_A_PERSON.test(agent)) after(recordDownload);
  return new Response(null, {
    status: 302,
    headers: { Location: FILE, "Cache-Control": "no-store" },
  });
}
