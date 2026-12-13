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
  themeColor: "#f7f7fc",
  width: "device-width",
  initialScale: 1,
};

const themeBoot = `(function(){try{var t=localStorage.getItem('wh-theme');if(t!=='light'&&t!=='dark'){t=window.matchMedia('(prefers-color-scheme: dark)').matches?'dark':'light';}document.documentElement.dataset.theme=t;}catch(e){document.documentElement.dataset.theme='light';}})();`;

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="ru" data-theme="light" suppressHydrationWarning>
      <body className="min-h-screen antialiased">
        <script dangerouslySetInnerHTML={{ __html: themeBoot }} />
        <ThemeSync />
        <VersionSync />
        {children}
      </body>
    </html>
  );
}
