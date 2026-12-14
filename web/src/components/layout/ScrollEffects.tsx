"use client";

import { useEffect, useRef } from "react";

/** The coral scroll-progress line in the top bar, and the bar's "scrolled" state. No React renders. */
export default function ScrollEffects() {
  const line = useRef<HTMLSpanElement>(null);
  useEffect(() => {
    const bar = document.getElementById("top");
    let raf = 0;
    const update = () => {
      raf = 0;
      const max = document.documentElement.scrollHeight - window.innerHeight;
      const p = max > 0 ? Math.min(1, Math.max(0, window.scrollY / max)) : 0;
      if (line.current) line.current.style.transform = `scaleX(${p})`;
      bar?.setAttribute("data-scrolled", String(window.scrollY > 16));
    };
    const onScroll = () => {
      if (!raf) raf = requestAnimationFrame(update);
    };
    update();
    window.addEventListener("scroll", onScroll, { passive: true });
    window.addEventListener("resize", onScroll);
    return () => {
      window.removeEventListener("scroll", onScroll);
      window.removeEventListener("resize", onScroll);
      if (raf) cancelAnimationFrame(raf);
    };
  }, []);
  return <span ref={line} className="bar-progress" aria-hidden />;
}
