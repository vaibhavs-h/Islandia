import { cn } from "@/lib/utils";

/**
 * The shared hardware header for every chapter stage: a black bezel bar with a notch the pill
 * hangs under, so all four chapters read as the same MacBook. `wide` has two notches (and a
 * hairline between them) for the calls chapter.
 */
export default function Bezel({
  children,
  wide = false,
  className,
}: {
  children: React.ReactNode;
  wide?: boolean;
  className?: string;
}) {
  return (
    <div className="bezel">
      <div className="bezel-bar" aria-hidden>
        {wide ? (
          <>
            <i className="notch" style={{ left: "25%" }} />
            <i className="notch" style={{ left: "75%" }} />
          </>
        ) : (
          <i className="notch" style={{ left: "50%" }} />
        )}
      </div>
      <div className={cn("relative px-4 pb-8 pt-5 md:px-10 md:pt-6", className)}>
        {wide ? <i className="absolute inset-y-0 left-1/2 hidden w-px md:block" style={{ background: "var(--hairline-stage)" }} aria-hidden /> : null}
        {children}
      </div>
    </div>
  );
}
