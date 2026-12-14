export const GITHUB_URL = "https://github.com/vaibhavs-h/Islandia";

export const hero = {
  eyebrow: "MACOS 12+ · DIRECT DOWNLOAD · COMING SOON",
  lead: "One calm black pill around your MacBook notch.",
  rest: "Hover to control music, track downloads, watch timers, or drop files on the shelf.",
};

export const facts = [
  { title: "macOS 12+", body: "Works on any Mac, notch or not. Active calls require macOS 14.2." },
  { title: "Direct download", body: "Not released yet. Ships straight from this site with no App Store." },
  { title: "Native engine", body: "Built in Swift and Flutter for smooth, fluid motion." },
  { title: "Local signals", body: "Reads macOS status on your Mac. Nothing is uploaded." },
];

export const chapters = {
  media: {
    tag: "02 / MEDIA & AUDIO",
    lines: ["EVERY SONG, PODCAST,", "AND SPEAKER."],
    lead: "Control Spotify, Apple Music, and browser tabs straight from the notch.",
    rest: "Scrub with a live time-left tooltip, tune inline volume, switch to AirPods in one click, or skip 15 seconds and change speed in podcast apps.",
    caption: "STATE: NOW PLAYING · SCRUBBING + VOLUME + AIRPODS PRO PICKER",
  },
  tasks: {
    tag: "03 / TASKS & CLOCK",
    lines: ["DOWNLOADS, COPIES,", "AND TIMERS."],
    lead: "Watch background work finish without switching windows.",
    rest: "See live download and file-copy progress with real names and Show in Finder, alongside mirrored Clock timers, stopwatches, and alarms you can pause or cancel.",
    caption: "STATE: ACTIVE DOWNLOAD + MIRRORED CLOCK TIMER",
  },
  calls: {
    tag: "04 / CALLS & CAPTURE",
    lines: ["LIVE CALLS AND", "INSTANT SCREENSHOTS."],
    lead: "Know what is running and move captures without hunting through folders.",
    rest: "An ongoing call stays visible as a calm tile with an Open button, while new screenshots land on the pill ready to drag straight into any app.",
    caption: "STATE: ONGOING CALL (OPEN) · CAPTURED SCREENSHOT READY TO DRAG",
  },
  shelf: {
    tag: "05 / SHELF & LOCK SCREEN",
    lines: ["A NOTCH SHELF AND", "LOCK SCREEN CARD."],
    lead: "Keep temporary files within reach, and keep playback calm when locked.",
    rest: "Drop any file, folder, or text snippet onto the notch to pull back out later. When your Mac locks, Islandia floats a native Liquid Glass Now Playing card low on the screen.",
    caption: "STATE: NOTCH SHELF STAGING · LOCK SCREEN LIQUID GLASS CARD",
  },
};

export const faq = {
  tag: "06 / FAQ",
  headline: "COMMON QUESTIONS.",
  items: [
    { q: "Is it free?", a: "Islandia is in active development and has not released yet. The first release will include a time-limited trial, followed by a paid licence. Pricing will be shared before launch." },
    { q: "Does it need a MacBook with a notch?", a: "No. Islandia anchors cleanly to the top center of any Mac display, including external monitors and notch-free MacBooks." },
    { q: "Does it read my personal data?", a: "No. Islandia reads local macOS system signals on your machine to show media, battery, timers, downloads, and privacy indicators. Nothing is uploaded." },
    { q: "How do I open an unsigned app?", a: "The first direct download will be unsigned. Right-click Islandia in Applications, click Open, and confirm once in macOS Gatekeeper. Signing and notarization are planned as releases mature." },
    { q: "Which macOS versions are supported?", a: "Islandia requires macOS 12 Monterey or later. Active call detection requires macOS 14.2 or later." },
    { q: "Where is Islandia going next?", a: "Current work is focused on stability, polish, and preparing the first public build. Follow commits on GitHub or leave your email below for one message when the download goes live." },
  ],
};

export const cta = {
  tag: "07 / RELEASE",
  headline: "FIRST RELEASE COMING SOON.",
  lead: "Not released yet.",
  rest: "Leave your email for one message when the direct download ships. No newsletter, no spam.",
  placeholder: "you@domain.com",
  button: "Get notified",
  error: "Enter a valid email address.",
  success: "You are on the list. One email when the direct download ships.",
  github: "Or follow progress on GitHub",
};
