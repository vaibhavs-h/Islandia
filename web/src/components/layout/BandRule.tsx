/** The 2 px rule on the seam between two bands, with tick marks and a boxed mono tag. */
export default function BandRule({ tag }: { tag: string }) {
  return (
    <div className="relative h-0" aria-hidden={false}>
      <div className="absolute inset-x-0 top-0 h-[2px] bg-hard" />
      <div className="pointer-events-none absolute inset-x-0 top-0 mx-auto hidden h-0 max-w-[1120px] px-8 md:block">
        <div className="relative h-0">
          {[12.5, 25, 37.5, 62.5, 75, 87.5].map((p) => (
            <i
              key={p}
              className={`absolute top-[-4px] block h-[10px] w-[1.5px] bg-hard ${p === 12.5 || p === 87.5 ? "max-[1023px]:hidden" : ""}`}
              style={{ left: `${p}%` }}
            />
          ))}
        </div>
      </div>
      <div className="absolute inset-x-0 top-0 mx-auto flex max-w-[1120px] -translate-y-1/2 justify-start px-4 md:justify-center md:px-8">
        <span
          className="t-label inline-flex h-7 items-center border-2 border-hard px-3"
          style={{ background: "var(--tag-bg)", boxShadow: "2px 2px 0 0 var(--shadow-color)", color: "var(--ink-primary)" }}
        >
          {tag}
        </span>
      </div>
    </div>
  );
}
