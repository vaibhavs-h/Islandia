import Link from "next/link";
import Footer from "@/components/layout/Footer";
import TopBar from "@/components/layout/TopBar";

export default function NotFound() {
  return (
    <>
      <TopBar />
      <main id="main" className="band-a">
        <div className="mx-auto flex max-w-[1120px] justify-center px-4 py-16 md:px-8 md:py-24">
          <div className="card w-full max-w-[520px] p-6 text-center md:p-10">
            <div className="mx-auto mb-6 w-44">
              <div className="mx-auto h-5 w-24 rounded-b-md bg-black" style={{ border: "1px solid var(--border-subtle)", borderTop: 0 }} aria-hidden />
              <div className="mx-auto mt-2 h-[41px] w-[253px] max-w-full rounded-b-[20px] border-2 border-dashed border-hard" aria-hidden />
            </div>
            <p className="t-label mb-3 text-accent-text">404 / NOTHING AT THIS NOTCH</p>
            <h1 className="t-section mb-4">THIS PAGE DOES NOT EXIST.</h1>
            <p className="t-body lead-rest mb-6">
              <strong>The link you followed is missing or moved.</strong> Head back to the main page to see Islandia.
            </p>
            <Link href="/" className="btn btn-primary">Back to Islandia</Link>
          </div>
        </div>
      </main>
      <Footer />
    </>
  );
}
