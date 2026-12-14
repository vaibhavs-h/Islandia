import { GITHUB_URL } from "@/content/copy";

export default function Footer() {
  return (
    <footer className="band-b border-t-2 border-hard">
      <div className="mx-auto flex max-w-[1120px] flex-col gap-3 px-4 py-6 md:flex-row md:items-center md:justify-between md:px-8 md:py-8">
        <p className="t-caption !text-ink flex items-center gap-3">
          <span className="t-label" style={{ fontWeight: 800 }}>ISLANDIA</span>
          <span className="text-ink-muted">© 2026</span>
        </p>
        <p className="t-caption flex flex-wrap items-center gap-x-6 gap-y-2">
          <a href={GITHUB_URL} className="!text-ink underline decoration-2 underline-offset-4 decoration-accent-text hover:!text-accent-text" target="_blank" rel="noreferrer">
            GitHub
          </a>
          <span>Islandia is not affiliated with Apple.</span>
        </p>
      </div>
    </footer>
  );
}
