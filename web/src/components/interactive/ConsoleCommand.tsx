"use client";

import { useEffect } from "react";

declare global {
  interface Window {
    islandia?: { downloads: (key?: string) => Promise<unknown> };
  }
}

/**
 * A command for the browser console: `islandia.downloads("<password>")` prints how many times the
 * DMG has been downloaded. The numbers come from /api/downloads, which refuses anyone without the
 * password, so the command itself reveals nothing.
 */
export default function ConsoleCommand() {
  useEffect(() => {
    window.islandia = {
      async downloads(key) {
        if (!key) {
          console.warn('Pass your password: islandia.downloads("...")');
          return undefined;
        }
        const res = await fetch("/api/downloads", { headers: { "x-stats-key": key }, cache: "no-store" });
        if (!res.ok) {
          console.error(res.status === 401 ? "Wrong password." : `Could not read the counts (${res.status}).`);
          return undefined;
        }
        const stats = (await res.json()) as {
          total: number;
          today: number;
          last7Days: number;
          days: { day: string; count: number }[];
        };
        console.table({ Total: stats.total, "Today (UTC)": stats.today, "Last 7 days": stats.last7Days });
        console.table(stats.days);
        return stats;
      },
    };
    return () => {
      delete window.islandia;
    };
  }, []);
  return null;
}
