import { Download } from "lucide-react";
import Reveal from "@/components/motion/Reveal";
import { DOWNLOAD, SUPPORT_EMAIL, cta } from "@/content/copy";

const LINK =
  "font-medium text-ink underline decoration-accent-text decoration-2 underline-offset-4 transition-colors hover:text-accent-text";

/**
 * The download card: a headline and the download key on top, a recessed spec strip, and a split
 * footer for the first-launch note and the support address. The card sits on a coral backing
 * plate (the `release keyed` styles) and arrives by sliding off it once.
 */
export default function DownloadCard() {
  return (
    <Reveal plain className="release keyed mx-auto w-full max-w-[896px]">
      <div className="overflow-hidden rounded-[6px]">
        {/* Headline and the primary action */}
        <div className="flex flex-col gap-6 p-6 md:flex-row md:items-center md:justify-between md:gap-8 md:p-8">
          <div className="space-y-2">
            <h2 className="font-mono text-[26px] font-extrabold uppercase leading-[1.08] tracking-[-0.03em] text-ink md:text-[32px]">
              {cta.headline}
            </h2>
            <p className="lead-rest text-[15px] leading-[1.6] md:text-[16px]">
              <strong>{cta.lead}</strong> {cta.rest}
            </p>
          </div>
          <div className="shrink-0 self-start md:self-center">
            <a href={DOWNLOAD.url} download className="btn btn-primary !h-[46px] w-full !px-6 md:w-auto">
              <Download size={16} strokeWidth={2.25} aria-hidden />
              <span>{cta.button}</span>
            </a>
          </div>
        </div>

        {/* Recessed spec strip */}
        <dl className="grid grid-cols-1 divide-y-2 divide-hard border-y-2 border-hard bg-stage font-mono text-[12px] font-medium uppercase tracking-[0.08em] text-ink sm:grid-cols-3 sm:divide-x-2 sm:divide-y-0">
          <div className="px-6 py-3 sm:text-center">
            <dt className="sr-only">Version</dt>
            <dd>Version {DOWNLOAD.version}</dd>
          </div>
          <div className="px-6 py-3 sm:text-center">
            <dt className="sr-only">File size</dt>
            <dd>{DOWNLOAD.size}</dd>
          </div>
          <div className="px-6 py-3 sm:text-center">
            <dt className="sr-only">System requirement</dt>
            <dd>macOS 12 or later</dd>
          </div>
        </dl>

        {/* First-launch note and support, side by side */}
        <div className="grid grid-cols-1 divide-y-2 divide-hard md:grid-cols-12 md:divide-x-2 md:divide-y-0">
          <p className="p-6 text-[14px] leading-[1.6] text-ink-secondary md:col-span-7 md:px-8">
            {cta.note}{" "}
            <a href="#faq" className={LINK}>
              {cta.noteLink}
            </a>
            .
          </p>
          <p className="flex flex-col justify-center p-6 text-[14px] leading-[1.6] text-ink-secondary md:col-span-5 md:px-8">
            <span>{cta.support}</span>
            <a href={`mailto:${SUPPORT_EMAIL}`} className={`${LINK} w-fit`}>
              {SUPPORT_EMAIL}
            </a>
          </p>
        </div>
      </div>
    </Reveal>
  );
}
