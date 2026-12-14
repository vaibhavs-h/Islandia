import GitHubIcon from "@/components/ui/GitHubIcon";
import Band from "@/components/layout/Band";
import Footer from "@/components/layout/Footer";
import TopBar from "@/components/layout/TopBar";
import FaqAccordion from "@/components/interactive/FaqAccordion";
import HeroVideo from "@/components/interactive/HeroVideo";
import NotifyForm from "@/components/interactive/NotifyForm";
import ScrollReveal from "@/components/motion/ScrollReveal";
import FeatureChapters from "@/components/sections/FeatureChapters";
import GoodToKnowBand from "@/components/sections/GoodToKnowBand";
import { GITHUB_URL, cta, faq, hero } from "@/content/copy";

export default function Home() {
  return (
    <>
      <TopBar />
      <main id="main">
        {/* Hero */}
        <section className="band-a">
          <div className="mx-auto max-w-[1120px] px-4 pb-12 pt-10 md:px-8 md:pb-16 md:pt-14 xl:pt-[72px] xl:pb-20">
            <div className="mx-auto flex max-w-[860px] flex-col items-center text-center">
              <p className="t-label mb-4 border-2 border-hard px-3 py-2 md:mb-6">[ {hero.eyebrow} ]</p>
              <h1 className="t-hero mb-4 md:mb-6">
                THE DYNAMIC ISLAND <br className="hidden md:inline" />
                FOR YOUR MAC.
              </h1>
              <p className="t-lead lead-rest mb-6 max-w-[640px] md:mb-8">
                <strong>{hero.lead}</strong> {hero.rest}
              </p>
              <div className="flex w-full flex-col items-stretch gap-3 sm:w-auto sm:flex-row sm:gap-4">
                <a href="#notify" className="btn btn-primary">Get notified</a>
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
          <ScrollReveal>
            <h2 className="t-section mb-6 md:mb-8">{faq.headline}</h2>
            <FaqAccordion items={faq.items} />
          </ScrollReveal>
        </Band>

        {/* Notify */}
        <Band id="notify" tag={cta.tag} variant="a">
          <ScrollReveal>
            <div className="card-raised mx-auto max-w-[720px] p-6 md:p-12" style={{ boxShadow: "6px 6px 0 0 var(--accent)" }}>
              <h2 className="t-section mb-4">{cta.headline}</h2>
              <p className="t-body lead-rest mb-6">
                <strong>{cta.lead}</strong> {cta.rest}
              </p>
              <NotifyForm />
              <p className="t-body mt-4">
                <a href={GITHUB_URL} className="underline decoration-2 underline-offset-4 decoration-accent-text hover:text-accent-text" target="_blank" rel="noreferrer">
                  {cta.github}
                </a>
              </p>
            </div>
          </ScrollReveal>
        </Band>
      </main>
      <Footer />
    </>
  );
}
