"use client";

import { REPO_URL, RELEASES_URL } from "@/lib/content";
import { useAppStore } from "@/store/useAppStore";
import DictationDemo from "./DictationDemo";

export default function Hero() {
  const appVersion = useAppStore((s) => s.appVersion);

  return (
    <section id="hero" aria-labelledby="headline">
      <DictationDemo>
        <div className="poster-content">
          <h1 id="headline">
            <span>Говори со своим</span>{" "}
            <em>
              MacBook
              <span className="caret" aria-hidden="true" />
            </em>
          </h1>
          <div className="poster-copy">
            <p className="eyebrow">
              <span className="signal-dot" /> Диктовка для macOS
            </p>
            <p>
              WhisperHot превращает речь в текст и вставляет его у курсора. Всё работает на твоём Mac, даже
              без интернета.
            </p>
          </div>
          <div className="poster-download">
            <div className="flex items-center gap-6">
              <a href={RELEASES_URL} className="btn btn-primary">
                <svg
                  width="19"
                  height="19"
                  viewBox="0 0 24 24"
                  fill="none"
                  stroke="currentColor"
                  strokeWidth="2"
                  strokeLinecap="round"
                  strokeLinejoin="round"
                  aria-hidden="true"
                >
                  <path d="M12 3v12m-5-5 5 5 5-5M4 16v3a1 1 0 0 0 1 1h14a1 1 0 0 0 1-1v-3" />
                </svg>
                Скачать для macOS
              </a>
              <a href={REPO_URL} target="_blank" rel="noopener noreferrer" className="external">
                GitHub <span aria-hidden="true">↗</span>
              </a>
            </div>
            <p className="mt-4 font-mono text-xs text-fg-mute">
              v{appVersion} &nbsp;·&nbsp; macOS 13+ &nbsp;·&nbsp; Apple Silicon
            </p>
          </div>
        </div>
      </DictationDemo>
    </section>
  );
}
