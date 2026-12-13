import Reveal from "@/components/Reveal";
import { LOCAL_MODELS } from "@/lib/content";

export default function LocalModels() {
  return (
    <section id="providers" className="section models">
      <div className="container-wh grid gap-10 lg:grid-cols-[1.05fr_1.7fr]">
        <div>
          <h2>Модели <em>на Mac</em></h2>
          <p className="mt-5 max-w-sm text-lg">
            Запись и текст обрабатываются на устройстве. Интернет нужен для скачивания моделей и проверки обновлений.
          </p>
        </div>
        <div className="grid gap-8 sm:grid-cols-2">
          {LOCAL_MODELS.map((model, i) => (
            <Reveal key={model.name} delay={i * 80}>
              <article className="border-t border-current/40 pt-5">
                <p className="font-mono text-sm">{model.name}</p>
                <h3 className="mt-5 text-xl font-semibold tracking-tight">{model.title}</h3>
                <p className="mt-3">{model.text}</p>
              </article>
            </Reveal>
          ))}
        </div>
      </div>
    </section>
  );
}
