"use client";

import { useEffect, useRef, useState } from "react";
import { cn } from "@/lib/utils";

const TICKS: [number, number][] = [
  [12.5, 2],
  [25, 1],
  [37.5, 0],
  [62.5, 0],
  [75, 1],
  [87.5, 2],
];

/**
 * The 2 px rule on the seam between two bands. It draws out from the centre, the ticks stamp in
 * outwards, the boxed tag seats onto its backing plate, and the tag's plate turns coral while
 * its band is the one in the middle of the screen.
 */
export default function BandRule({ tag }: { tag: string }) {
  const ref = useRef<HTMLDivElement>(null);
  const [drawn, setDrawn] = useState(false);
  const [active, setActive] = useState(false);

  useEffect(() => {
    const el = ref.current;
    if (!el) return;
    const draw = new IntersectionObserver(
      ([e]) => {
        if (e.isIntersecting) {
          setDrawn(true);
          draw.disconnect();
        }
      },
      { rootMargin: "0px 0px -20% 0px" },
    );
    draw.observe(el);
    const section = el.parentElement;
    let act: IntersectionObserver | undefined;
    if (section) {
      act = new IntersectionObserver(([e]) => setActive(e.isIntersecting), { rootMargin: "-45% 0px -45% 0px" });
      act.observe(section);
    }
    return () => {
      draw.disconnect();
      act?.disconnect();
    };
  }, []);

  return (
    <div ref={ref} className={cn("rule-wrap relative h-0", drawn && "in")}>
      <div className="rule-line absolute inset-x-0 top-0 h-[2px] bg-hard" />
      <div className="pointer-events-none absolute inset-x-0 top-0 mx-auto hidden h-0 max-w-[1120px] px-8 md:block" aria-hidden>
        <div className="relative h-0">
          {TICKS.map(([p, ti]) => (
            <i
              key={p}
              className={cn("tick absolute top-[-4px] block h-[10px] w-[2px] -translate-x-px bg-hard", ti === 2 && "max-[1023px]:hidden")}
              style={{ left: `${p}%`, "--ti": ti } as React.CSSProperties}
            />
          ))}
        </div>
      </div>
      <div className="absolute inset-x-0 top-0 mx-auto flex max-w-[1120px] -translate-y-1/2 justify-start px-4 md:justify-center md:px-8">
        <span className="tagbox keyed t-label" data-active={active}>
          {tag}
        </span>
      </div>
    </div>
  );
}
