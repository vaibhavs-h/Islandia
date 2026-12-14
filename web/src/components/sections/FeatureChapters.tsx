import Image from "next/image";
import Band from "@/components/layout/Band";
import Bezel from "@/components/layout/Bezel";
import StageFrame from "@/components/layout/StageFrame";
import PillLoop from "@/components/interactive/PillLoop";
import Reveal from "@/components/motion/Reveal";
import RevealLines from "@/components/motion/RevealLines";
import { chapters } from "@/content/copy";

type Chapter = (typeof chapters)[keyof typeof chapters];

const ALT = {
  nowPlaying: "Islandia Now Playing pill with album art, green waveform, progress bar, volume slider, and AirPods Pro output button",
  tasks: "Islandia tasks pill displaying a live file download with Show in Finder and a mirrored Clock timer with pause and cancel controls",
  call: "Islandia ongoing call pill showing Google Meet, live call duration, and an Open button",
  screenshot: "Islandia Screenshot pill showing a captured thumbnail, pixel dimensions, and a Show in Finder button",
  shelf: "Islandia Notch Shelf pill holding a staged file ready to drag back out",
};

function Copy({ c, id }: { c: Chapter; id: string }) {
  return (
    <div>
      <RevealLines id={id} lines={c.lines} className="t-chapter mb-4 md:mb-6" />
      <Reveal delay={180} y={10}>
        <p className="t-body lead-rest max-w-[52ch]">
          <strong>{c.lead}</strong> {c.rest}
        </p>
      </Reveal>
    </div>
  );
}

export default function FeatureChapters() {
  const { media, tasks, calls, shelf } = chapters;
  return (
    <>
      {/* 02 — normal split, stage on the right */}
      <Band id="media" tag={media.tag} variant="b">
        <div className="grid items-center gap-6 md:gap-12 lg:grid-cols-12">
          <div className="lg:col-span-5">
            <Copy c={media} id="media-h" />
          </div>
          <Reveal className="lg:col-span-7" delay={60}>
            <StageFrame caption={media.caption}>
              <Bezel className="flex justify-center">
                <PillLoop name="now-playing" alt={ALT.nowPlaying} className="w-full max-w-[460px]" />
              </Bezel>
            </StageFrame>
          </Reveal>
        </div>
      </Band>

      {/* 03 — flipped, stage on the left */}
      <Band id="tasks" tag={tasks.tag} variant="a">
        <div className="grid items-center gap-6 md:gap-12 lg:grid-cols-12">
          <div className="lg:order-2 lg:col-span-5">
            <Copy c={tasks} id="tasks-h" />
          </div>
          <Reveal className="lg:order-1 lg:col-span-7" delay={60}>
            <StageFrame caption={tasks.caption}>
              <Bezel className="flex justify-center">
                <PillLoop name="tasks" alt={ALT.tasks} className="w-full max-w-[460px]" />
              </Bezel>
            </StageFrame>
          </Reveal>
        </div>
      </Band>

      {/* 04 — wide bezel, two states side by side, text below */}
      <Band id="calls" tag={calls.tag} variant="b">
        <Reveal>
          <StageFrame caption={calls.caption}>
            <Bezel wide className="grid gap-6 md:grid-cols-2 md:gap-10">
              <div className="flex justify-center">
                <PillLoop name="call" alt={ALT.call} className="w-full max-w-[440px]" />
              </div>
              <div className="flex justify-center">
                <PillLoop name="screenshot" alt={ALT.screenshot} className="w-full max-w-[440px]" />
              </div>
            </Bezel>
          </StageFrame>
        </Reveal>
        <div className="mt-8 grid gap-6 md:mt-12 md:gap-12 lg:grid-cols-12">
          <div className="lg:col-span-5">
            <RevealLines id="calls-h" lines={calls.lines} className="t-chapter" />
          </div>
          <Reveal className="lg:col-span-7" delay={180} y={10}>
            <p className="t-body lead-rest max-w-[60ch]">
              <strong>{calls.lead}</strong> {calls.rest}
            </p>
          </Reveal>
        </div>
      </Band>

      {/* 05 — split dual stage: the shelf under the bezel, the lock card below */}
      <Band id="shelf" tag={shelf.tag} variant="a">
        <div className="grid items-center gap-6 md:gap-12 lg:grid-cols-2">
          <div>
            <Copy c={shelf} id="shelf-h" />
          </div>
          <Reveal delay={60}>
            <StageFrame caption={shelf.caption}>
              <div className="flex flex-col">
                <Bezel className="flex justify-center !pb-6">
                  <PillLoop name="shelf" alt={ALT.shelf} className="w-full max-w-[400px]" />
                </Bezel>
                <div className="relative min-h-[200px] border-t-2 border-hard md:min-h-[260px]">
                  <Image
                    src="/assets/pill-lock-screen.png"
                    alt="Islandia floating Liquid Glass Now Playing card on the macOS lock screen"
                    fill
                    sizes="(min-width: 1024px) 520px, 90vw"
                    className="object-cover"
                  />
                </div>
              </div>
            </StageFrame>
          </Reveal>
        </div>
      </Band>
    </>
  );
}
