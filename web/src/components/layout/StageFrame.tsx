/** A recessed Level 3 stage: 2 px border, hard shadow and an inner hairline, with a caption. */
export default function StageFrame({ children, caption }: { children: React.ReactNode; caption?: string }) {
  return (
    <figure className="m-0">
      <div className="stage">{children}</div>
      {caption ? <figcaption className="t-caption mt-3">{caption}</figcaption> : null}
    </figure>
  );
}
