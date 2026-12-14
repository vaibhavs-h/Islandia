/**
 * The Download buttons go to /download, which counts the download and redirects to the file in
 * web/public/downloads/Islandia.dmg. Update version and size with each release.
 */
export const DOWNLOAD = { url: "/download", version: "1.0.0", size: "21 MB" };

export const SUPPORT_EMAIL = "support.islandia@google.com";

export const GITHUB_URL = "https://github.com/vaibhavs-h/Islandia";

export const hero = {
  lead: "One calm black pill around your MacBook notch.",
  rest: "Hover to control music, track downloads, watch timers, or drop files on the shelf.",
};

export const facts = [
  { title: "macOS 12+", body: "Works on any Mac, notch or not. Active calls require macOS 14.2." },
  { title: "Free download", body: "Straight from this site, with no App Store and no account." },
  { title: "Native engine", body: "Built in Swift and Flutter for smooth, fluid motion." },
  { title: "Local signals", body: "Reads macOS status on your Mac. Nothing personal is uploaded." },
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
    { q: "Is it free?", a: "Yes. Islandia is free, with no trial, no subscription and no account. Download it from this site." },
    { q: "Does it read my personal data?", a: "No. Islandia reads local macOS system signals on your machine to show media, battery, timers, downloads, and privacy indicators. The only things that go online are the weather and disaster-alert lookups." },
    {
      q: "Why does it ask for permissions?",
      a: "Each permission switches on one feature, and Islandia works without any of them: that feature simply stays off. You can allow or revoke each one in System Settings > Privacy & Security. These are all the permissions it can ask for, and why:",
      list: [
        { term: "Accessibility", why: "To press the buttons for you: pause, cancel and snooze on Clock timers and ringing banners, bringing the app you are listening to back to the front, and reading a call window's title." },
        { term: "Automation", why: "To control Spotify or Music when you press play, pause or skip, and to read your browser's tab titles so a Google Meet or Zoom call is found and Open can take you back to it." },
        { term: "Bluetooth", why: "To show the battery of your mouse, keyboard and headphones, and to tell you when they connect or disconnect." },
        { term: "Location", why: "For the weather and nearby disaster alerts. macOS also requires it before an app may read the Wi-Fi network's name, which is how the Wi-Fi connect and disconnect alerts work." },
        { term: "Files and folders", why: "Downloads, to show live download progress; Desktop or your screenshot folder, to find a new screenshot. macOS may also ask about other apps' data, used to show a browser download's real file name." },
      ],
      listAfter: "Islandia does not ask for the microphone, the camera or screen recording. The privacy dots come from signals macOS already provides.",
    },
    { q: "How do I open it the first time?", a: "Islandia is not signed with an Apple Developer certificate yet, so macOS asks you to confirm once. Open the DMG and drag Islandia to Applications. On macOS 15 or later, open it once, then go to System Settings > Privacy & Security and click Open Anyway next to Islandia. On earlier versions, right-click the app, choose Open, and confirm. Signing and notarization are planned." },
  ] as FaqItem[],
};

export type FaqItem = {
  q: string;
  a: string;
  list?: { term: string; why: string }[];
  listAfter?: string;
};

export const cta = {
  tag: "07 / DOWNLOAD",
  headline: "DOWNLOAD ISLANDIA.",
  lead: "Free for macOS 12 or later.",
  rest: "Open the disk image and drag Islandia to Applications.",
  button: "Download for Mac",
  note: "Islandia is not signed with an Apple Developer certificate yet, so macOS asks you to confirm once on first launch.",
  noteLink: "How to open it",
  support: "For any queries or support, mail",
};
