import Band from "@/components/layout/Band";
import ScrollReveal from "@/components/motion/ScrollReveal";
import { facts } from "@/content/copy";

export default function GoodToKnowBand() {
  return (
    <Band id="facts" tag="01 / GOOD TO KNOW" variant="b" compact>
      <ScrollReveal>
        <ul className="grid grid-cols-1 border-2 border-hard bg-band-b sm:grid-cols-2 lg:grid-cols-4">
          {facts.map((f, i) => (
            <li
              key={f.title}
              className={`p-4 md:p-6 ${i > 0 ? "border-t-2 border-hard" : ""} ${i === 1 ? "sm:border-t-0 sm:border-l-2" : ""} ${i === 2 ? "sm:border-l-0 lg:border-l-2 lg:border-t-0" : ""} ${i === 3 ? "sm:border-l-2 lg:border-t-0" : ""} ${i >= 2 ? "sm:border-t-2" : ""}`}
            >
              <h3 className="t-label mb-2" style={{ color: i === 0 ? "var(--accent-text)" : "var(--ink-primary)" }}>
                {f.title}
              </h3>
              <p className="t-small text-ink-secondary">{f.body}</p>
            </li>
          ))}
        </ul>
      </ScrollReveal>
    </Band>
  );
}
