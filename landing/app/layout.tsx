import type { Metadata, Viewport } from "next";
import "./globals.css";
import ThemeSync from "@/components/ThemeSync";
import VersionSync from "@/components/VersionSync";

export const metadata: Metadata = {
  title: "WhisperHot — голос в текст под курсором для macOS",
  description:
    "Диктовка для macOS на Apple Silicon. WhisperHot распознаёт речь на Mac, при желании правит текст локальной моделью и вставляет его у курсора.",
  keywords: [
    "WhisperHot",
    "speech to text",
    "macOS",
    "транскрибация",
    "офлайн-распознавание",
    "whisper.cpp",
    "диктовка",
  ],
  authors: [{ name: "LexorCrypto" }],
  openGraph: {
    title: "WhisperHot — голос в текст под курсором для macOS",
    description:
      "Нажми ⌥⌘5 и надиктуй фразу. Локальный Whisper распознает голос на твоём Mac и вставит текст у курсора.",
    type: "website",
  },
};

export const viewport: Viewport = {
  themeColor: "#09090c",
  width: "device-width",
  initialScale: 1,
};

const themeBoot = `(function(){try{var t=localStorage.getItem('wh-theme');if(t!=='light'&&t!=='dark'){t=window.matchMedia('(prefers-color-scheme: light)').matches?'light':'dark';}document.documentElement.dataset.theme=t;}catch(e){document.documentElement.dataset.theme='dark';}})();`;

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="ru" data-theme="dark" suppressHydrationWarning>
      <body className="min-h-screen antialiased">
        <script dangerouslySetInnerHTML={{ __html: themeBoot }} />
        <ThemeSync />
        <VersionSync />
        {children}
      </body>
    </html>
  );
}
