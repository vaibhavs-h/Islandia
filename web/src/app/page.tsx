import GitHubIcon from "@/components/ui/GitHubIcon";
import Band from "@/components/layout/Band";
import Footer from "@/components/layout/Footer";
import TopBar from "@/components/layout/TopBar";
import FaqAccordion from "@/components/interactive/FaqAccordion";
import HeroVideo from "@/components/interactive/HeroVideo";
import Reveal from "@/components/motion/Reveal";
import RevealLines from "@/components/motion/RevealLines";
import DownloadCard from "@/components/sections/DownloadCard";
import FeatureChapters from "@/components/sections/FeatureChapters";
import GoodToKnowBand from "@/components/sections/GoodToKnowBand";
import { DOWNLOAD, GITHUB_URL, cta, faq, hero } from "@/content/copy";
import { Download } from "lucide-react";

export default function Home() {
  return (
    <>
      <TopBar />
      <main id="main">
        {/* Hero */}
        <section className="band-a">
          <div className="mx-auto max-w-[1120px] px-4 pb-12 pt-6 md:px-8 md:pb-16 md:pt-8 xl:pt-9 xl:pb-20">
            <div className="mx-auto flex max-w-[860px] flex-col items-center text-center">
              <h1 className="t-hero mb-4 md:mb-6">
                <span className="ld-line" style={{ "--ld": "40ms" } as React.CSSProperties}>
                  <span>THE DYNAMIC ISLAND</span>
                </span>
                <span className="ld-line" style={{ "--ld": "110ms" } as React.CSSProperties}>
                  <span>FOR YOUR MAC.</span>
                </span>
              </h1>
              <p className="t-lead lead-rest ld mb-6 max-w-[640px] md:mb-8" style={{ "--ld": "220ms", "--ld-y": "10px" } as React.CSSProperties}>
                <strong>{hero.lead}</strong> {hero.rest}
              </p>
              <div className="ld flex w-full flex-col items-stretch gap-3 sm:w-auto sm:flex-row sm:gap-4" style={{ "--ld": "320ms" } as React.CSSProperties}>
                <a href={DOWNLOAD.url} download className="btn btn-primary">
                  <Download size={16} aria-hidden /> {cta.button}
                </a>
                <a href={GITHUB_URL} className="btn" target="_blank" rel="noreferrer">
                  <GitHubIcon size={16} /> View on GitHub
                </a>
              </div>
            </div>
            <div className="mt-8 md:mt-12">
              <HeroVideo />
            </div>
          </div>
        </section>

        <GoodToKnowBand />

        <FeatureChapters />

        {/* FAQ */}
        <Band id="faq" tag={faq.tag} variant="b">
          <RevealLines lines={[faq.headline]} className="t-section mb-6 md:mb-8" />
          <Reveal delay={120}>
            <FaqAccordion items={faq.items} />
          </Reveal>
        </Band>

        {/* Download */}
        <Band id="download" tag={cta.tag} variant="a">
          <DownloadCard />
        </Band>
      </main>
      <Footer />
    </>
  );
}
