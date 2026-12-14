"use client";

import { createElement } from "react";
import { useInViewOnce } from "@/lib/useInView";
import { cn } from "@/lib/utils";

/** A headline whose lines slide up out of a mask, one after another (70 ms apart). */
export default function RevealLines({
  lines,
  as = "h2",
  className,
  id,
}: {
  lines: string[];
  as?: "h1" | "h2";
  className?: string;
  id?: string;
}) {
  const [ref, seen] = useInViewOnce<HTMLElement>({ threshold: 0.4 });
  return createElement(
    as,
    { ref, id, className },
    lines.map((line, i) => (
      <span key={line} className={cn("rl", seen && "in")} style={{ "--i": i } as React.CSSProperties}>
        <span className="rl-in">{line}</span>
      </span>
    )),
  );
}
