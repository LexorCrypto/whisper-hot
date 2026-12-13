"use client";

import { useEffect, useRef, useState } from "react";
import { useAppStore } from "@/store/useAppStore";
import { NAV_LINKS, RELEASES_URL } from "@/lib/content";

function LogoMark() {
  return (
    <svg width="32" height="32" viewBox="0 0 32 32" fill="none" aria-hidden="true">
      <defs>
        <linearGradient id="brand-ink" x2="1" y2="0.35">
          <stop stopColor="var(--blue)" />
          <stop offset="1" stopColor="var(--lilac)" />
        </linearGradient>
      </defs>
      <path d="M3 11v10M9.5 6v20M16 1v30M22.5 6v20M29 11v10" stroke="url(#brand-ink)" strokeWidth="4" />
    </svg>
  );
}

function SunIcon() {
  return (
    <svg width="17" height="17" viewBox="0 0 24 24" fill="none" aria-hidden="true">
      <circle cx="12" cy="12" r="4.5" stroke="currentColor" strokeWidth="1.8" />
      <path
        d="M12 2.5v2.4M12 19.1v2.4M21.5 12h-2.4M4.9 12H2.5M18.4 5.6l-1.7 1.7M7.3 16.7l-1.7 1.7M18.4 18.4l-1.7-1.7M7.3 7.3 5.6 5.6"
        stroke="currentColor"
        strokeWidth="1.8"
        strokeLinecap="round"
      />
    </svg>
  );
}

function MoonIcon() {
  return (
    <svg width="17" height="17" viewBox="0 0 24 24" fill="none" aria-hidden="true">
      <path
        d="M20.2 14.5A8.7 8.7 0 1 1 9.5 3.8a7 7 0 0 0 10.7 10.7Z"
        stroke="currentColor"
        strokeWidth="1.8"
        strokeLinejoin="round"
      />
    </svg>
  );
}

function MenuIcon({ open }: { open: boolean }) {
  return (
    <svg
      width="20"
      height="20"
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth="1.8"
      strokeLinecap="round"
      aria-hidden="true"
    >
      <path d={open ? "M5 5l14 14M19 5 5 19" : "M3 6h18M3 12h18M3 18h18"} />
    </svg>
  );
}

export default function SiteNav() {
  const theme = useAppStore((s) => s.theme);
  const toggleTheme = useAppStore((s) => s.toggleTheme);
  const activeSection = useAppStore((s) => s.activeSection);
  const setActiveSection = useAppStore((s) => s.setActiveSection);
  const header = useRef<HTMLElement>(null);
  const menuButton = useRef<HTMLButtonElement>(null);
  const [menuOpen, setMenuOpen] = useState(false);

  // Scroll-spy: highlight the nav link for the section currently crossing
  // a thin band near the vertical center of the viewport.
  useEffect(() => {
    const sections = ["hero", ...NAV_LINKS.map((link) => link.id), "download"]
      .map((id) => document.getElementById(id))
      .filter((el): el is HTMLElement => el !== null);
    if (!sections.length || typeof IntersectionObserver === "undefined") return;

    const observer = new IntersectionObserver(
      (entries) => {
        for (const entry of entries) {
          if (entry.isIntersecting) {
            setActiveSection(entry.target.id);
          }
        }
      },
      { rootMargin: "-45% 0px -50% 0px", threshold: 0 },
    );
    for (const section of sections) observer.observe(section);
    return () => observer.disconnect();
  }, [setActiveSection]);

  useEffect(() => {
    if (!menuOpen) return;
    const closeOnEscape = (event: KeyboardEvent) => {
      if (event.key === "Escape") {
        setMenuOpen(false);
        menuButton.current?.focus();
      }
    };
    const closeOutsideHeader = (event: Event) => {
      if (event.target instanceof Node && !header.current?.contains(event.target)) {
        setMenuOpen(false);
      }
    };
    const desktop = window.matchMedia("(min-width: 64rem)");
    const close = () => setMenuOpen(false);
    desktop.addEventListener("change", close);
    document.addEventListener("keydown", closeOnEscape);
    document.addEventListener("pointerdown", closeOutsideHeader);
    document.addEventListener("focusin", closeOutsideHeader);
    return () => {
      desktop.removeEventListener("change", close);
      document.removeEventListener("keydown", closeOnEscape);
      document.removeEventListener("pointerdown", closeOutsideHeader);
      document.removeEventListener("focusin", closeOutsideHeader);
    };
  }, [menuOpen]);

  const closeMenu = () => setMenuOpen(false);

  return (
    <header ref={header} className="sticky top-0 z-50 glass border-b border-line">
      <div className="container-wh flex h-[68px] items-center justify-between gap-2 sm:gap-4">
        <a
          href="#"
          onClick={closeMenu}
          className="flex shrink-0 items-center gap-2.5"
          aria-label="WhisperHot — наверх"
        >
          <LogoMark />
          <span className="text-[21px] font-bold tracking-[-.045em] text-fg">WhisperHot</span>
        </a>

        <nav className="hidden items-center gap-1 lg:flex" aria-label="Секции страницы">
          {NAV_LINKS.map((link) => {
            const active = activeSection === link.id;
            return (
              <a
                key={link.id}
                href={`#${link.id}`}
                aria-current={active ? "true" : undefined}
                className={`px-2.5 py-2 text-sm xl:px-4 font-medium transition-colors ${
                  active ? "text-accent" : "text-fg-dim hover:text-fg"
                }`}
              >
                {link.label}
              </a>
            );
          })}
        </nav>

        <div className="flex shrink-0 items-center gap-1.5 sm:gap-2">
          <button
            type="button"
            onClick={toggleTheme}
            aria-label={theme === "dark" ? "Включить светлую тему" : "Включить тёмную тему"}
            className="flex size-10 items-center justify-center rounded-lg text-fg-dim transition-colors hover:bg-surface-strong hover:text-fg"
          >
            {theme === "dark" ? <SunIcon /> : <MoonIcon />}
          </button>

          <a
            href={RELEASES_URL}
            target="_blank"
            rel="noopener noreferrer"
            className="header-download external"
          >
            Скачать <span aria-hidden="true">↓</span>
          </a>

          <button
            type="button"
            ref={menuButton}
            onClick={() => setMenuOpen((v) => !v)}
            aria-label={menuOpen ? "Закрыть меню" : "Открыть меню"}
            aria-expanded={menuOpen}
            aria-controls={menuOpen ? "mobile-navigation" : undefined}
            className="flex size-10 items-center justify-center rounded-lg text-fg-dim transition-colors hover:bg-surface-strong hover:text-fg lg:hidden"
          >
            <MenuIcon open={menuOpen} />
          </button>
        </div>
      </div>

      {menuOpen && (
        <div
          id="mobile-navigation"
          className="absolute inset-x-0 top-full max-h-[calc(100dvh-69px)] overflow-auto border-y border-line bg-bg shadow-lg lg:hidden"
        >
          <nav className="container-wh flex flex-col py-2" aria-label="Мобильная навигация">
            {NAV_LINKS.map((link) => {
              const active = activeSection === link.id;
              return (
                <a
                  key={link.id}
                  href={`#${link.id}`}
                  onClick={closeMenu}
                  aria-current={active ? "true" : undefined}
                  className={`rounded-lg px-3 py-3 text-[15px] font-medium transition-colors ${
                    active ? "text-accent" : "text-fg-dim hover:text-fg"
                  }`}
                >
                  {link.label}
                </a>
              );
            })}
          </nav>
        </div>
      )}
    </header>
  );
}
