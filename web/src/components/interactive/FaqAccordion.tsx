"use client";

import { Plus } from "lucide-react";
import { useRef, useState } from "react";
import type { FaqItem } from "@/content/copy";

export default function FaqAccordion({ items }: { items: FaqItem[] }) {
  const [open, setOpen] = useState<number | null>(0);
  const refs = useRef<(HTMLButtonElement | null)[]>([]);

  function onKey(e: React.KeyboardEvent, i: number) {
    let n = i;
    if (e.key === "ArrowDown") n = (i + 1) % items.length;
    else if (e.key === "ArrowUp") n = (i - 1 + items.length) % items.length;
    else if (e.key === "Home") n = 0;
    else if (e.key === "End") n = items.length - 1;
    else return;
    e.preventDefault();
    refs.current[n]?.focus();
  }

  return (
    <div className="card overflow-hidden">
      {items.map((it, i) => {
        const isOpen = open === i;
        return (
          <div key={it.q} className={i > 0 ? "border-t-2 border-hard" : ""}>
            <h3 className="m-0">
              <button
                ref={(el) => {
                  refs.current[i] = el;
                }}
                type="button"
                id={`faq-q-${i}`}
                aria-expanded={isOpen}
                aria-controls={`faq-a-${i}`}
                onClick={() => setOpen(isOpen ? null : i)}
                onKeyDown={(e) => onKey(e, i)}
                className="faq-btn flex w-full items-center justify-between gap-4 px-4 py-4 text-left text-[15px] font-semibold md:px-6 md:py-5 md:text-base"
                style={{ outlineOffset: -4 }}
              >
                <span>{it.q}</span>
                <span className="faq-plus shrink-0">
                  <Plus size={16} aria-hidden />
                </span>
              </button>
            </h3>
            <div
              id={`faq-a-${i}`}
              role="region"
              aria-labelledby={`faq-q-${i}`}
              className="faq-panel"
              data-open={isOpen}
              {...(!isOpen ? { inert: true } : {})}
            >
              <div>
                <div className="faq-body max-w-[68ch] px-4 pb-4 md:px-6 md:pb-6">
                  <p className="t-body text-ink-secondary">{it.a}</p>
                  {it.list ? (
                    <ul className="t-body mt-4 space-y-3 text-ink-secondary">
                      {it.list.map((row) => (
                        <li key={row.term} className="border-l-2 border-hard pl-4">
                          <strong className="t-label mb-1 block !text-ink">{row.term}</strong>
                          {row.why}
                        </li>
                      ))}
                    </ul>
                  ) : null}
                  {it.listAfter ? <p className="t-body mt-4 text-ink-secondary">{it.listAfter}</p> : null}
                </div>
              </div>
            </div>
          </div>
        );
      })}
    </div>
  );
}
