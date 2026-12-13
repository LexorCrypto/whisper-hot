import Reveal from "@/components/Reveal";
import { STEPS } from "@/lib/content";

function Diagram({ step }: { step: string }) {
  if (step === "01") {
    return (
      <div className="keys">
        <kbd>⌥</kbd>
        <kbd>⌘</kbd>
        <kbd>5</kbd>
      </div>
    );
  }
  if (step === "02") {
    return (
      <div className="meter">
        {[8, 15, 23, 12, 27, 38, 21, 14, 26, 17, 9, 15, 30, 23, 11, 6].map((h, i) => (
          <span key={i} style={{ height: h, animationDelay: `${i * 38}ms` }} />
        ))}
      </div>
    );
  }
  return (
    <div className="typed">
      Текст
      <span className="caret" />
    </div>
  );
}

export default function HowItWorks() {
  return (
    <section id="how" className="section">
      <div className="container-wh">
        <h2>
          Как это <em>работает</em>
        </h2>
        <ol className="steps mt-10 grid md:grid-cols-3">
          {STEPS.map((step, i) => (
            <li key={step.n}>
              <Reveal delay={i * 80}>
                <div className="flex items-center justify-between" aria-hidden="true">
                  <Diagram step={step.n} />
                  <span className="font-mono text-sm text-fg-mute">{step.n}</span>
                </div>
                <h3 className="mt-5 text-xl font-semibold tracking-tight">{step.title}</h3>
                <p className="mt-2 text-fg-dim">{step.text}</p>
              </Reveal>
            </li>
          ))}
        </ol>
      </div>
    </section>
  );
}
