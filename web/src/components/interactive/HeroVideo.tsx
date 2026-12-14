"use client";

import { Pause, Play } from "lucide-react";
import Image from "next/image";
import { useEffect, useRef, useState } from "react";
import { useMedia } from "@/lib/useMedia";

/**
 * The hero: the teaser film in the stage frame. It loops by itself while it is on screen and
 * pauses while the pointer is over it. With Reduce Motion it waits for a tap.
 */
export default function HeroVideo() {
  const stage = useRef<HTMLDivElement>(null);
  const video = useRef<HTMLVideoElement>(null);
  const reduced = useMedia("(prefers-reduced-motion: reduce)");
  const [visible, setVisible] = useState(true);
  const [hovering, setHovering] = useState(false);
  // What the visitor asked for with the button or a tap; cleared when the pointer leaves.
  const [manual, setManual] = useState<"play" | "pause" | null>(null);
  const [failed, setFailed] = useState(false);

  const shouldPlay = manual ? manual === "play" : visible && !hovering && !reduced;
  const paused = !shouldPlay;

  useEffect(() => {
    const el = stage.current;
    if (!el) return;
    const io = new IntersectionObserver(([e]) => setVisible(e.intersectionRatio >= 0.25), { threshold: [0, 0.25, 0.5] });
    io.observe(el);
    return () => io.disconnect();
  }, []);

  useEffect(() => {
    const v = video.current;
    if (!v) return;
    if (shouldPlay) v.play().catch(() => {});
    else v.pause();
  }, [shouldPlay]);

  return (
    <div
      ref={stage}
      className="stage marks relative mx-auto w-full"
      onPointerEnter={(e) => {
        if (e.pointerType === "mouse") setHovering(true);
      }}
      onPointerLeave={() => {
        setHovering(false);
        setManual(null);
      }}
    >
      <i /><i /><i /><i />
      {paused && !reduced ? (
        <span className="t-label absolute right-6 top-5 z-[3] hidden border-2 border-hard bg-surface px-2 py-1 md:block" style={{ fontSize: 10 }} aria-hidden>
          PAUSED
        </span>
      ) : null}

      <div className="p-5 md:p-10">
        <div className="relative mx-auto aspect-video w-full max-w-[1000px] overflow-hidden rounded-[10px] bg-black">
          {failed ? (
            <>
              <Image src="/assets/hero-still.png" alt="Islandia hanging flush beneath a MacBook Pro notch on macOS" fill priority sizes="1000px" className="object-cover" />
              <p className="t-caption absolute inset-x-0 bottom-0 border-t-2 border-hard bg-surface px-4 py-2">
                Video unavailable in this browser.
              </p>
            </>
          ) : (
            <video
              ref={video}
              className="absolute inset-0 size-full object-cover"
              muted
              loop
              playsInline
              preload="metadata"
              poster="/assets/hero-still.png"
              aria-label="Silent 38-second teaser: Islandia expanding from a MacBook notch across music, tasks, calls, screenshots and the lock screen"
              onError={() => setFailed(true)}
            >
              <source src="/assets/teaser-film.mp4" type="video/mp4" />
            </video>
          )}
          {!failed ? (
            <button
              type="button"
              onClick={() => setManual(paused ? "play" : "pause")}
              aria-label={paused ? "Play teaser" : "Pause teaser"}
              className={`btn btn-compact absolute bottom-4 right-4 z-[3] transition-opacity focus-visible:opacity-100 ${reduced && paused ? "opacity-100" : "opacity-0 [@media(hover:none)]:opacity-100"} hover:opacity-100`}
            >
              {paused ? <Play size={14} aria-hidden /> : <Pause size={14} aria-hidden />}
              <span className="hidden sm:inline">{paused ? "Play" : "Pause"}</span>
            </button>
          ) : null}
        </div>
      </div>
    </div>
  );
}
