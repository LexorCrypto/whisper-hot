import { memo, type RefObject } from "react";

export const DURATION = 4000;
const STRANDS = 64;

// The sound travels diagonally through the two lines of the headline.
// Each curve uses a slightly different phase of the same four-second phrase.
export function strand(index: number, time: number) {
  const t = index / (STRANDS - 1);
  const phase = t * Math.PI;
  const energy = Math.sin(Math.PI * time / DURATION);
  const beat = time * 0.003;
  const a = Math.cos(phase + 0.45 * energy * Math.sin(beat));
  const b = Math.cos(phase + 1.22 + 0.52 * energy * Math.sin(beat + 1.8));
  const c = Math.cos(phase + 2.45 + 0.5 * energy * Math.sin(beat + 3.2));
  const shift = 34 * energy * Math.sin(beat * 0.7 + phase);

  return [
    "M0 315",
    "C80 315", 108, 316 + 93 * a, 195, 316 + 35 * b,
    "C290", 314 + 40 * c, 319 + shift, 304 - 148 * a, 410, 302 - 42 * b,
    "C520", 297 + 145 * a, 568 + shift, 299 + 250 * b, 682, 280 + 148 * c,
    "C815", 260 - 280 * a, 860 + shift, 252 - 226 * b, 965, 252 - 38 * c,
    "C1060", 252 + 135 * a, 1082 + shift, 244 + 78 * b, 1196, 244 + 12 * c,
    "C1280", 238 - 113 * a, 1360, 238 - 32 * b, 1440, 238,
  ].map((v) => typeof v === "number" ? Math.round(v * 10) / 10 : v).join(" ");
}

export const VoiceWave = memo(function VoiceWave({ waveRef }: { waveRef: RefObject<SVGGElement | null> }) {
  return (
    <svg viewBox="0 0 1440 560" preserveAspectRatio="none" fill="none" className="voice-wave" aria-hidden="true">
      <defs>
        <linearGradient id="voice-ink" gradientUnits="userSpaceOnUse" x1="0" x2="1440" y1="0" y2="0">
          <stop stopColor="var(--blue)" />
          <stop offset=".38" stopColor="var(--signal)" />
          <stop offset=".66" stopColor="var(--lilac)" />
          <stop offset="1" stopColor="var(--signal)" />
        </linearGradient>
      </defs>
      <g ref={waveRef} stroke="url(#voice-ink)" strokeWidth="1.75">
        {Array.from({ length: STRANDS }, (_, i) => (
          <path key={i} d={strand(i, 0)} opacity={0.57 + 0.4 * Math.abs(2 * i / (STRANDS - 1) - 1)} />
        ))}
      </g>
    </svg>
  );
});
