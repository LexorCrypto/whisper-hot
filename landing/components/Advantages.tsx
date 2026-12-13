import Reveal from "@/components/Reveal";
import { ADVANTAGES } from "@/lib/content";

export default function Advantages() {
  return (
    <section id="advantages" className="section">
      <div className="container-wh">
        <h2>WhisperHot <em>в деталях</em></h2>
        <div className="mt-10 grid gap-7 sm:grid-cols-2 lg:grid-cols-4">
          {ADVANTAGES.map((item, i) => (
            <Reveal key={item.label} delay={i * 55}>
              <article className="border-t border-line-strong pt-5">
                <p className="text-[clamp(34px,3.2vw,52px)] leading-tight font-medium tracking-[-.045em] text-accent">
                  {item.metric}
                </p>
                <h3 className="mt-4 font-semibold">{item.label}</h3>
                <p className="mt-1 text-fg-dim">{item.text}</p>
              </article>
            </Reveal>
          ))}
        </div>
      </div>
    </section>
  );
}
