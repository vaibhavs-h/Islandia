"use client";

import { useEffect, useRef, useState } from "react";
import { useMedia } from "@/lib/useMedia";
import { cn } from "@/lib/utils";

const MAX_CYCLES = 3;

/**
 * One of the app's pills as a short silent loop recorded from the app itself. It grows down out
 * of the notch when it scrolls into view, plays three cycles, then rests on its last frame. It
 * pauses while the pointer is over it and whenever it is off screen. With Reduce Motion it stays
 * on its still frame.
 */
export default function PillLoop({
  name,
  alt,
  className,
}: {
  /** now-playing | tasks | call | screenshot | shelf: names both the still (pill-*.png) and the loop (loop-*.mp4). */
  name: "now-playing" | "tasks" | "call" | "screenshot" | "shelf";
  alt: string;
  className?: string;
}) {
  const wrap = useRef<HTMLDivElement>(null);
  const video = useRef<HTMLVideoElement>(null);
  const cycles = useRef(0);
  const reduced = useMedia("(prefers-reduced-motion: reduce)");
  const [entered, setEntered] = useState(false);
  const [visible, setVisible] = useState(false);
  const [hover, setHover] = useState(false);

  useEffect(() => {
    const el = wrap.current;
    if (!el) return;
    const io = new IntersectionObserver(
      ([e]) => {
        setVisible(e.isIntersecting);
        if (e.isIntersecting) {
          setEntered(true);
          // Coming back into view starts a fresh run.
          cycles.current = 0;
          const v = video.current;
          if (v && v.ended) v.currentTime = 0;
        }
      },
      { threshold: 0.2 },
    );
    io.observe(el);
    return () => io.disconnect();
  }, []);

  const play = entered && visible && !hover && !reduced;
  useEffect(() => {
    const v = video.current;
    if (!v) return;
    if (!play) {
      v.pause();
      return;
    }
    if (cycles.current >= MAX_CYCLES) return;
    // Let the pill finish growing out of the notch first.
    const t = setTimeout(() => v.play().catch(() => {}), v.currentTime === 0 ? 340 : 0);
    return () => clearTimeout(t);
  }, [play]);

  function onEnded() {
    cycles.current += 1;
    const v = video.current;
    if (!v) return;
    if (cycles.current < MAX_CYCLES && play) {
      v.currentTime = 0;
      v.play().catch(() => {});
    }
  }

  return (
    <div
      ref={wrap}
      className={cn("pillwrap relative", className)}
      onPointerEnter={(e) => {
        if (e.pointerType === "mouse") setHover(true);
      }}
      onPointerLeave={() => setHover(false)}
    >
      <div className={cn("pillobj", entered && "in")}>
        <video
          ref={video}
          muted
          playsInline
          preload="metadata"
          poster={`/assets/pill-${name}.png`}
          aria-label={alt}
          onEnded={onEnded}
        >
          <source src={`/assets/loop-${name}.mp4`} type="video/mp4" />
        </video>
      </div>
      {hover && !reduced ? (
        <span className="t-label absolute right-2 top-2 z-[2] hidden border-2 border-hard bg-surface px-2 py-1 md:block" style={{ fontSize: 10, boxShadow: "2px 2px 0 0 var(--shadow-color)" }} aria-hidden>
          PAUSED
        </span>
      ) : null}
    </div>
  );
}
