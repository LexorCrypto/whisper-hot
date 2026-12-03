import Reveal from "@/components/Reveal";
import { LOCAL_MODELS } from "@/lib/content";

export default function LocalModels() {
  return (
    <section id="providers" aria-labelledby="local-models-title" className="scroll-mt-[92px] py-24 md:py-32">
      <div className="container-wh">
        <Reveal>
          <h2 id="local-models-title" className="max-w-2xl text-4xl font-semibold tracking-tight md:text-5xl">
            Модели на твоём Mac
          </h2>
          <p className="mt-4 max-w-xl text-lg text-fg-dim">
            Запись, словарные подсказки и расшифрованный текст обрабатываются на устройстве.
            Интернет нужен для загрузки выбранных файлов или проверки обновлений.
          </p>
        </Reveal>
        <div className="mt-12 grid gap-5 md:grid-cols-2">
          {LOCAL_MODELS.map((model) => (
            <Reveal key={model.name}>
              <article className="card h-full rounded-2xl p-6 md:p-8">
                <p className="font-mono text-sm text-accent">{model.name}</p>
                <h3 className="mt-3 text-xl font-semibold tracking-tight">{model.title}</h3>
                <p className="mt-3 text-fg-dim">{model.text}</p>
              </article>
            </Reveal>
          ))}
        </div>
      </div>
    </section>
  );
}
