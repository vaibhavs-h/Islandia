"use client";

import { Pause, Play } from "lucide-react";
import Image from "next/image";
import { useEffect, useRef, useState } from "react";
import { useMedia } from "@/lib/useMedia";

/**
 * The hero: the teaser film on a laptop display inside the stage. It loops by itself while it
 * is on screen and pauses while the pointer is over it. The stage's backing plate drifts a few
 * pixels against the pointer. With Reduce Motion the film waits for a tap.
 */
export default function HeroVideo() {
  const wrap = useRef<HTMLDivElement>(null);
  const video = useRef<HTMLVideoElement>(null);
  const raf = useRef(0);
  const reduced = useMedia("(prefers-reduced-motion: reduce)");
  const [visible, setVisible] = useState(true);
  const [hovering, setHovering] = useState(false);
  // What the visitor asked for with the button; cleared when the pointer leaves.
  const [manual, setManual] = useState<"play" | "pause" | null>(null);
  const [failed, setFailed] = useState(false);

  const shouldPlay = manual ? manual === "play" : visible && !hovering && !reduced;
  const paused = !shouldPlay;

  useEffect(() => {
    const el = wrap.current;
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

  function shift(e: React.PointerEvent) {
    if (e.pointerType !== "mouse" || reduced) return;
    const el = wrap.current;
    if (!el) return;
    const r = el.getBoundingClientRect();
    const nx = ((e.clientX - r.left) / r.width - 0.5) * 2;
    const ny = ((e.clientY - r.top) / r.height - 0.5) * 2;
    cancelAnimationFrame(raf.current);
    raf.current = requestAnimationFrame(() => {
      el.style.setProperty("--sx", `${(-nx * 4).toFixed(2)}px`);
      el.style.setProperty("--sy", `${(-ny * 4).toFixed(2)}px`);
    });
  }

  function reset() {
    cancelAnimationFrame(raf.current);
    wrap.current?.style.setProperty("--sx", "0px");
    wrap.current?.style.setProperty("--sy", "0px");
  }

  return (
    <div
      ref={wrap}
      className="ld relative mx-auto w-full"
      style={{ "--ld": "440ms", "--ld-y": "14px" } as React.CSSProperties}
      onPointerEnter={(e) => {
        if (e.pointerType === "mouse") setHovering(true);
      }}
      onPointerMove={shift}
      onPointerLeave={() => {
        setHovering(false);
        setManual(null);
        reset();
      }}
    >
      <div className="hero-plate" aria-hidden />
      <div className="stage stage-flat marks relative z-[1]">
        <i /><i /><i /><i />
        {paused && !reduced ? (
          <span className="t-label absolute right-6 top-5 z-[3] hidden border-2 border-hard bg-surface px-2 py-1 md:block" style={{ fontSize: 10, boxShadow: "2px 2px 0 0 var(--shadow-color)" }} aria-hidden>
            PAUSED
          </span>
        ) : null}

        <div className="px-5 pb-0 pt-5 md:px-10 md:pt-10">
          <div className="mx-auto max-w-[1000px]">
            <div className="lid">
              <span className="lid-catch" aria-hidden />
              <div className="relative aspect-video w-full overflow-hidden rounded-t-[6px] bg-black">
                {failed ? (
                  <>
                    <Image src="/assets/hero-still.png" alt="Islandia hanging flush beneath a MacBook Pro notch on macOS" fill priority sizes="1000px" className="object-cover" />
                    <p className="t-caption absolute inset-x-0 bottom-0 border-t-2 border-hard bg-surface px-4 py-2">Video unavailable in this browser.</p>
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
                    className={`btn btn-compact absolute bottom-4 right-4 z-[3] ${reduced && paused ? "" : "opacity-0 focus-visible:opacity-100 hover:opacity-100 [@media(hover:none)]:opacity-100"}`}
                  >
                    {paused ? <Play size={14} aria-hidden /> : <Pause size={14} aria-hidden />}
                    <span className="hidden sm:inline">{paused ? "Play" : "Pause"}</span>
                  </button>
                ) : null}
              </div>
            </div>
            <div className="hinge" aria-hidden />
          </div>
        </div>
        <div className="h-8 md:h-12" />
      </div>
    </div>
  );
}
