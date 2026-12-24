import BandRule from "./BandRule";
import { cn } from "@/lib/utils";

export default function Band({
  id,
  tag,
  variant,
  compact = false,
  children,
}: {
  id?: string;
  tag?: string;
  variant: "a" | "b";
  compact?: boolean;
  children: React.ReactNode;
}) {
  return (
    <section
      id={id}
      className={cn(variant === "a" ? "band-a" : "band-b", "relative scroll-mt-16")}
      style={{ ["--tag-bg" as string]: variant === "a" ? "var(--bg-band-a)" : "var(--bg-band-b)" }}
    >
      {tag ? <BandRule tag={tag} /> : null}
      <div className={cn("mx-auto max-w-[1120px] px-4 md:px-8", compact ? "py-12 md:py-12" : "py-14 md:py-[72px] xl:py-[88px]")}>{children}</div>
    </section>
  );
}
