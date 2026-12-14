import { cn } from "@/lib/utils";

/** A recessed Level 3 stage: 2 px border, hard shadow, inner hairline, optional corner marks. */
export default function StageFrame({
  children,
  className,
  marks = false,
  caption,
}: {
  children: React.ReactNode;
  className?: string;
  marks?: boolean;
  caption?: string;
}) {
  return (
    <figure className="m-0">
      <div className={cn("stage", marks && "marks", className)}>
        {marks ? (
          <>
            <i />
            <i />
            <i />
            <i />
          </>
        ) : null}
        {children}
      </div>
      {caption ? <figcaption className="t-caption mt-3">{caption}</figcaption> : null}
    </figure>
  );
}
