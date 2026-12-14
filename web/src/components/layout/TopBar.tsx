import GitHubIcon from "@/components/ui/GitHubIcon";
import ThemeToggle from "@/components/interactive/ThemeToggle";
import { GITHUB_URL } from "@/content/copy";

export default function TopBar() {
  return (
    <header
      id="top"
      className="sticky top-0 z-40 border-b-2 border-hard bg-band-a"
    >
      <div className="mx-auto flex h-14 max-w-[1120px] items-center justify-between px-4 md:h-16 md:px-8">
        <a href="#top" className="t-label !text-[18px] !tracking-[0.14em] md:!text-[20px]" style={{ fontWeight: 800 }}>
          ISLANDIA
        </a>
        <nav aria-label="Primary" className="flex items-center gap-2 md:gap-3">
          <a href={GITHUB_URL} className="btn btn-compact" aria-label="Islandia on GitHub" target="_blank" rel="noreferrer">
            <GitHubIcon size={16} />
            <span className="hidden md:inline">GitHub</span>
          </a>
          <ThemeToggle />
          <a href="#notify" className="btn btn-compact btn-primary">
            <span className="md:hidden">Notify</span>
            <span className="hidden md:inline">Get notified</span>
          </a>
        </nav>
      </div>
    </header>
  );
}
