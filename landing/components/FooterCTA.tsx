"use client";

import { useAppStore } from "@/store/useAppStore";
import { REPO_URL, RELEASES_URL } from "@/lib/content";

export default function FooterCTA() {
  const appVersion = useAppStore((s) => s.appVersion);

  return (
    <footer id="download" className="section bg-bg-elev">
      <div className="container-wh">
        <div className="flex flex-col items-start justify-between gap-8 md:flex-row md:items-center">
          <div>
            <h2>
              Начни <em>говорить</em>
              <span className="caret" aria-hidden="true" />
            </h2>
            <p className="mt-4 max-w-lg text-fg-dim">
              Перетащи WhisperHot в «Программы» и установи модель распознавания. Приложение подписано и
              прошло нотаризацию Apple.
            </p>
          </div>
          <div>
            <a href={RELEASES_URL} className="btn btn-primary">
              Скачать для macOS <span aria-hidden="true">↓</span>
            </a>
            <p className="mt-3 font-mono text-xs text-fg-mute">macOS 13+ · Apple Silicon</p>
          </div>
        </div>
        <div className="mt-16 flex flex-wrap items-center justify-between gap-4 border-t border-line-strong pt-6 text-sm text-fg-mute">
          <p>WhisperHot v{appVersion} · Apache-2.0</p>
          <div className="flex gap-6">
            <a href={REPO_URL} className="hover:text-fg">
              GitHub ↗
            </a>
            <a href={RELEASES_URL} className="hover:text-fg">
              Releases ↗
            </a>
          </div>
        </div>
      </div>
    </footer>
  );
}
