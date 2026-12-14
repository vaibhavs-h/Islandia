import Image from "next/image";
import Band from "@/components/layout/Band";
import StageFrame from "@/components/layout/StageFrame";
import ScrollReveal from "@/components/motion/ScrollReveal";
import { chapters } from "@/content/copy";

type Chapter = (typeof chapters)[keyof typeof chapters];

function Pill({ name, alt, className }: { name: string; alt: string; className?: string }) {
  return (
    <Image
      src={`/assets/${name}.png`}
      alt={alt}
      width={1080}
      height={408}
      sizes="(min-width: 1024px) 540px, 90vw"
      className={className ?? "h-auto w-full max-w-[460px]"}
    />
  );
}

/** A mock notch and bezel line that the pill hangs from, so the pill reads as sitting on a Mac. */
function Bezel({ children, tall = true }: { children: React.ReactNode; tall?: boolean }) {
  return (
    <div className={`relative flex w-full flex-col items-center overflow-hidden ${tall ? "min-h-[280px] md:min-h-[384px]" : ""}`}>
      <div className="h-3 w-full border-b border-subtle" style={{ background: "#0b0b0d" }} aria-hidden />
      <div className="h-6 w-28 rounded-b-lg bg-black md:w-36" aria-hidden />
      <div className="flex w-full flex-1 items-start justify-center px-4 pb-8 pt-6 md:px-10 md:pt-8">{children}</div>
    </div>
  );
}

function Copy({ c, id }: { c: Chapter; id: string }) {
  return (
    <div>
      <h2 id={id} className="t-chapter mb-4 md:mb-6">
        {c.lines[0]}
        <br className="hidden md:inline" /> {c.lines[1]}
      </h2>
      <p className="t-body lead-rest max-w-[52ch]">
        <strong>{c.lead}</strong> {c.rest}
      </p>
    </div>
  );
}

export default function FeatureChapters() {
  const { media, tasks, calls, shelf } = chapters;
  return (
    <>
      {/* 03 — normal split, zoomed stage on the right */}
      <Band id="media" tag={media.tag} variant="b">
        <div className="grid items-center gap-6 md:gap-12 lg:grid-cols-12">
          <ScrollReveal className="lg:col-span-5">
            <Copy c={media} id="media-h" />
          </ScrollReveal>
          <ScrollReveal className="lg:col-span-7" delay={0.06}>
            <StageFrame caption={media.caption}>
              <Bezel>
                <Pill name="pill-now-playing" alt="Islandia Now Playing pill with album art, green waveform, progress bar, volume slider, and AirPods Pro output button" className="h-auto w-full max-w-[540px] scale-[1.08] origin-top" />
              </Bezel>
            </StageFrame>
          </ScrollReveal>
        </div>
      </Band>

      {/* 04 — flipped, wide stage left, anchored top-left */}
      <Band id="tasks" tag={tasks.tag} variant="a">
        <div className="grid items-center gap-6 md:gap-12 lg:grid-cols-12">
          <ScrollReveal className="lg:order-2 lg:col-span-5">
            <Copy c={tasks} id="tasks-h" />
          </ScrollReveal>
          <ScrollReveal className="lg:order-1 lg:col-span-7" delay={0.06}>
            <StageFrame caption={tasks.caption}>
              <div className="flex min-h-[200px] items-start justify-start p-6 md:min-h-[260px] md:p-10">
                <Pill name="pill-tasks" alt="Islandia tasks pill displaying a live file download with Show in Finder and a mirrored Clock timer with pause and cancel controls" className="h-auto w-full max-w-[520px]" />
              </div>
            </StageFrame>
          </ScrollReveal>
        </div>
      </Band>

      {/* 05 — full-width top stage, two real states side by side, text below */}
      <Band id="calls" tag={calls.tag} variant="b">
        <ScrollReveal>
          <StageFrame caption={calls.caption}>
            <div className="grid items-center gap-6 p-6 md:grid-cols-2 md:gap-10 md:p-12">
              <div className="flex justify-center">
                <Pill name="pill-call" alt="Islandia ongoing call pill showing Google Meet, live call duration, and an Open button" className="h-auto w-full max-w-[460px]" />
              </div>
              <div className="flex justify-center">
                <Pill name="pill-screenshot" alt="Islandia Screenshot pill showing a captured thumbnail, pixel dimensions, perimeter timer border, and Show in Finder button" className="h-auto w-full max-w-[460px]" />
              </div>
            </div>
          </StageFrame>
        </ScrollReveal>
        <div className="mt-8 grid gap-6 md:mt-12 md:gap-12 lg:grid-cols-12">
          <ScrollReveal className="lg:col-span-5">
            <h2 id="calls-h" className="t-chapter">
              {calls.lines[0]}
              <br className="hidden md:inline" /> {calls.lines[1]}
            </h2>
          </ScrollReveal>
          <ScrollReveal className="lg:col-span-7" delay={0.06}>
            <p className="t-body lead-rest max-w-[60ch]">
              <strong>{calls.lead}</strong> {calls.rest}
            </p>
          </ScrollReveal>
        </div>
      </Band>

      {/* 06 — asymmetric 50/50, text left, a split dual stage right */}
      <Band id="shelf" tag={shelf.tag} variant="a">
        <div className="grid items-center gap-6 md:gap-12 lg:grid-cols-2">
          <ScrollReveal>
            <Copy c={shelf} id="shelf-h" />
          </ScrollReveal>
          <ScrollReveal delay={0.06}>
            <StageFrame caption={shelf.caption}>
              <div className="flex flex-col">
                <div className="flex min-h-[150px] items-center justify-center border-b-2 border-hard p-5 md:min-h-[190px]">
                  <Pill name="pill-shelf" alt="Islandia Notch Shelf pill holding a staged file ready to drag back out" className="h-auto w-full max-w-[400px]" />
                </div>
                <div className="relative min-h-[200px] md:min-h-[260px]">
                  <Image
                    src="/assets/pill-lock-screen.png"
                    alt="Islandia floating Liquid Glass Now Playing card positioned on a dimmed macOS lock screen"
                    fill
                    sizes="(min-width: 1024px) 520px, 90vw"
                    className="object-cover"
                  />
                </div>
              </div>
            </StageFrame>
          </ScrollReveal>
        </div>
      </Band>
    </>
  );
}
