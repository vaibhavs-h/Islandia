"use client";

import { Moon, Sun } from "lucide-react";
import { useRef, useSyncExternalStore } from "react";

function subscribe(notify: () => void) {
  // The blocking script in <head> sets data-theme before paint; follow any later change.
  const obs = new MutationObserver(notify);
  obs.observe(document.documentElement, { attributes: true, attributeFilter: ["data-theme"] });
  return () => obs.disconnect();
}
const read = () => (document.documentElement.getAttribute("data-theme") === "light" ? "light" : "dark");

type ViewDoc = Document & { startViewTransition?: (cb: () => void) => { ready: Promise<void> } };

export default function ThemeToggle() {
  const theme = useSyncExternalStore(subscribe, read, () => "dark");
  const btn = useRef<HTMLButtonElement>(null);

  function toggle() {
    const next = theme === "dark" ? "light" : "dark";
    const apply = () => {
      document.documentElement.setAttribute("data-theme", next);
      try {
        localStorage.setItem("islandia-theme", next);
      } catch {}
    };
    const doc = document as ViewDoc;
    const reduce = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
    if (!doc.startViewTransition || reduce || !btn.current) {
      apply();
      return;
    }
    // A hard-edged circular wipe that grows out of the toggle.
    const r = btn.current.getBoundingClientRect();
    const cx = r.left + r.width / 2;
    const cy = r.top + r.height / 2;
    const maxR = Math.hypot(Math.max(cx, window.innerWidth - cx), Math.max(cy, window.innerHeight - cy));
    const t = doc.startViewTransition(apply);
    t.ready
      .then(() => {
        document.documentElement.animate(
          { clipPath: [`circle(0px at ${cx}px ${cy}px)`, `circle(${maxR}px at ${cx}px ${cy}px)`] },
          { duration: 420, easing: "cubic-bezier(0.16, 1, 0.3, 1)", pseudoElement: "::view-transition-new(root)" },
        );
      })
      .catch(() => {});
  }

  return (
    <button
      ref={btn}
      type="button"
      onClick={toggle}
      className="btn btn-compact btn-square"
      aria-label={theme === "dark" ? "Switch to light mode" : "Switch to dark mode"}
    >
      {theme === "dark" ? <Sun size={16} aria-hidden /> : <Moon size={16} aria-hidden />}
    </button>
  );
}
