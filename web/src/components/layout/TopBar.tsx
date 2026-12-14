import Image from "next/image";
import ThemeToggle from "@/components/interactive/ThemeToggle";
import GitHubIcon from "@/components/ui/GitHubIcon";
import { DOWNLOAD, GITHUB_URL } from "@/content/copy";
import { Download } from "lucide-react";
import ScrollEffects from "./ScrollEffects";

export default function TopBar() {
  return (
    <header id="top" className="bar sticky top-0 z-40 bg-band-a" data-scrolled="false">
      <div className="mx-auto flex h-14 max-w-[1120px] items-center justify-between px-4 md:h-16 md:px-8">
        <a href="#top" className="flex items-center gap-2.5 md:gap-3" aria-label="Islandia, back to the top">
          <Image src="/assets/logo.svg" alt="" width={32} height={32} unoptimized priority className="size-7 md:size-8" style={{ borderRadius: "22.3%", outline: "2px solid var(--border)", outlineOffset: 1 }} />
          <span className="t-label !text-[18px] !tracking-[0.14em] md:!text-[20px]" style={{ fontWeight: 800 }}>
            ISLANDIA
          </span>
        </a>
        <nav aria-label="Primary" className="flex items-center gap-2 md:gap-3">
          <a href={GITHUB_URL} className="btn btn-compact" aria-label="Islandia on GitHub" target="_blank" rel="noreferrer">
            <GitHubIcon size={16} />
            <span className="hidden md:inline">GitHub</span>
          </a>
          <ThemeToggle />
          <a href={DOWNLOAD.url} download className="btn btn-compact btn-primary">
            <Download size={14} aria-hidden />
            <span className="md:hidden">Get</span>
            <span className="hidden md:inline">Download</span>
          </a>
        </nav>
      </div>
      <span className="bar-rule ld-rule" aria-hidden />
      <ScrollEffects />
    </header>
  );
}
