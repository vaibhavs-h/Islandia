import { Analytics } from "@vercel/analytics/next";
import { SpeedInsights } from "@vercel/speed-insights/next";
import type { Metadata, Viewport } from "next";
import { Inter, JetBrains_Mono } from "next/font/google";
import ConsoleCommand from "@/components/interactive/ConsoleCommand";
import "./globals.css";

const mono = JetBrains_Mono({
  variable: "--font-jetbrains-mono",
  subsets: ["latin"],
  weight: ["500", "700", "800"],
  display: "swap",
});
const sans = Inter({
  variable: "--font-inter",
  subsets: ["latin"],
  weight: ["400", "500", "600"],
  display: "swap",
});

export const metadata: Metadata = {
  // Set NEXT_PUBLIC_SITE_URL to the real address so social-card image links resolve correctly.
  metadataBase: new URL(process.env.NEXT_PUBLIC_SITE_URL ?? "http://localhost:3000"),
  title: "Islandia — The Dynamic Island for your Mac",
  description:
    "One calm black pill around your MacBook notch. Control music, track downloads, watch timers, drag screenshots out and drop files on the shelf. macOS 12+, free direct download.",
  openGraph: {
    title: "Islandia — The Dynamic Island for your Mac",
    description: "macOS 12+, free direct download.",
    type: "website",
  },
};

export const viewport: Viewport = { themeColor: "#18181a" };

// Runs before first paint so the page never flashes the wrong theme. Dark is the default.
const themeScript = `(function(){try{var t=localStorage.getItem('islandia-theme');document.documentElement.setAttribute('data-theme',t==='light'?'light':'dark')}catch(e){document.documentElement.setAttribute('data-theme','dark')}document.documentElement.classList.add('js')})()`;

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="en" data-theme="dark" className={`${mono.variable} ${sans.variable}`} suppressHydrationWarning>
      <head>
        <script dangerouslySetInnerHTML={{ __html: themeScript }} />
      </head>
      <body className="min-h-screen font-sans">
        <a
          href="#main"
          className="sr-only focus:not-sr-only focus:fixed focus:left-4 focus:top-4 focus:z-50 t-label border-2 border-hard bg-accent px-3 py-2 text-accent-ink"
        >
          Skip to content
        </a>
        {children}
        <ConsoleCommand />
        <Analytics />
        <SpeedInsights />
      </body>
    </html>
  );
}
