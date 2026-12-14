"use client";

import { createElement } from "react";
import { useInViewOnce } from "@/lib/useInView";
import { cn } from "@/lib/utils";

/** Fades and lifts its content in once, as it scrolls into view. CSS does the motion (.rv / .in). */
export default function Reveal({
  as = "div",
  className,
  delay = 0,
  y = 16,
  plain = false,
  children,
}: {
  as?: "div" | "li" | "p";
  className?: string;
  delay?: number;
  y?: number;
  /** Only toggles the `in` class; the element's own CSS supplies the motion. */
  plain?: boolean;
  children: React.ReactNode;
}) {
  const [ref, seen] = useInViewOnce<HTMLElement>({ threshold: 0.15 });
  return createElement(
    as,
    {
      ref,
      className: cn(!plain && "rv", className, seen && "in"),
      style: { "--rd": `${delay}ms`, "--ry": `${y}px` } as React.CSSProperties,
    },
    children,
  );
}
