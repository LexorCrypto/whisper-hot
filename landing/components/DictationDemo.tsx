"use client";

import { useEffect, useRef, useState, type ReactNode } from "react";
import { DURATION, strand, VoiceWave } from "./VoiceWave";

const PHRASE = "Встретимся завтра в десять.";

function caption(ms: number) {
  if (ms < 3000) return "Запись фразы…";
  if (ms < DURATION) return "Распознавание на Mac…";
  return PHRASE;
}

export default function DictationDemo({ children }: { children: ReactNode }) {
  const scene = useRef<HTMLDivElement>(null);
  const wave = useRef<SVGGElement>(null);
  const progress = useRef<HTMLSpanElement>(null);
  const elapsed = useRef(DURATION);
  const [seconds, setSeconds] = useState(DURATION / 1000);
  const [playing, setPlaying] = useState(false);
  const [visible, setVisible] = useState(false);
  const [reduced, setReduced] = useState(false);

  useEffect(() => {
    const motion = window.matchMedia("(prefers-reduced-motion: reduce)");
    const sync = () => setReduced(motion.matches);
    sync();
    motion.addEventListener("change", sync);

    // Keep the finished example in static HTML. Play once when first seen.
    let firstView = true;
    if (typeof IntersectionObserver === "undefined") {
      setVisible(true);
      return () => motion.removeEventListener("change", sync);
    }
    const observer = new IntersectionObserver(([entry]) => {
      const inView = entry.isIntersecting;
      setVisible(inView);
      if (inView && firstView) {
        firstView = false;
        if (!motion.matches) {
          elapsed.current = 0;
          setSeconds(0);
          setPlaying(true);
        }
      }
    });
    observer.observe(scene.current!);
    return () => {
      observer.disconnect();
      motion.removeEventListener("change", sync);
    };
  }, []);

  useEffect(() => {
    const paths = wave.current!.querySelectorAll("path");
    if (reduced) paths.forEach((path, i) => path.setAttribute("d", strand(i, 0)));
    if (!playing || !visible) return;

    let previous: number | undefined;
    let frame: number;
    const tick = (now: number) => {
      // Ignore long gaps when the browser suspends the tab.
      const ms = Math.min(DURATION, elapsed.current + Math.min(now - (previous ?? now), 100));
      previous = now;
      if (Math.floor(ms / 1000) !== Math.floor(elapsed.current / 1000)) {
        setSeconds(Math.floor(ms / 1000));
      }
      elapsed.current = ms;
      if (!reduced) {
        paths.forEach((path, i) => path.setAttribute("d", strand(i, ms)));
        progress.current!.style.clipPath = `inset(0 ${100 * (1 - ms / DURATION)}% 0 0)`;
      }
      if (ms < DURATION) frame = requestAnimationFrame(tick);
      else setPlaying(false);
    };
    frame = requestAnimationFrame(tick);
    return () => cancelAnimationFrame(frame);
  }, [playing, reduced, visible]);

  const finished = seconds === DURATION / 1000;
  const label = playing ? "Приостановить демо" : finished ? "Повторить демо" : "Продолжить демо";

  return (
    <div ref={scene}>
      <div className="poster">
        {children}
        <VoiceWave waveRef={wave} />
      </div>
      <div className="container-wh">
        <button
          type="button"
          className="demo-player"
          aria-label={label}
          aria-describedby="demo-caption"
          title={label}
          onClick={() => {
            if (finished) {
              elapsed.current = 0;
              setSeconds(0);
            }
            setPlaying(!playing);
          }}
        >
          <span className="demo-control" aria-hidden="true">
            <svg width="20" height="20" viewBox="0 0 24 24" fill="currentColor">
              {playing ? (
                <path d="M6 5h4v14H6zm8 0h4v14h-4z" />
              ) : finished ? (
                <path
                  d="M4.5 10a8 8 0 1 1 .6 6M4 4v6h6"
                  fill="none"
                  stroke="currentColor"
                  strokeWidth="2"
                  strokeLinecap="round"
                  strokeLinejoin="round"
                />
              ) : (
                <path d="M7 4v16l13-8z" />
              )}
            </svg>
          </span>
          <span className="player-title">Демо диктовки</span>
          <span className="player-time" aria-hidden="true">
            00:{String(seconds).padStart(2, "0")}
          </span>
          <span className="demo-progress" aria-hidden="true">
            <span ref={progress} />
          </span>
          <span className="demo-caption" id="demo-caption">
            {!playing && !finished ? "На паузе" : caption(seconds * 1000)}
            {finished && <span className="caret" aria-hidden="true" />}
          </span>
        </button>
      </div>
    </div>
  );
}
