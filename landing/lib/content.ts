import { BUILD_VERSION } from "@/lib/version";

export const REPO_URL = "https://github.com/LexorCrypto/whisper-hot";
export const RELEASES_URL = `${REPO_URL}/releases/latest`;
export const VERSION = BUILD_VERSION;

/* ---------- Navigation ---------- */
export interface NavLink {
  id: string;
  label: string;
}
export const NAV_LINKS: NavLink[] = [
  { id: "how", label: "Как это работает" },
  { id: "features", label: "Возможности" },
  { id: "platforms", label: "Платформы" },
  { id: "providers", label: "Модели" },
  { id: "advantages", label: "В деталях" },
];

/* ---------- How it works (a real ordered sequence) ---------- */
export interface Step {
  n: string;
  title: string;
  text: string;
}
export const STEPS: Step[] = [
  {
    n: "01",
    title: "Начни запись",
    text: "Поставь курсор в поле ввода и нажми ⌥⌘5. Когда микрофон будет готов, прозвучит сигнал.",
  },
  {
    n: "02",
    title: "Продиктуй фразу",
    text: "Говори в удобном темпе. На индикаторе видны уровень звука и время записи.",
  },
  {
    n: "03",
    title: "Заверши запись",
    text: "Нажми ⌥⌘5 ещё раз. WhisperHot распознает речь на Mac и скопирует готовый текст.",
  },
];

/* ---------- Features ---------- */
export type FeatureIcon =
  | "hotkey"
  | "paste"
  | "llm"
  | "routing"
  | "offline"
  | "privacy"
  | "waveform"
  | "dictionary";

export interface Feature {
  icon: FeatureIcon;
  title: string;
  text: string;
}
export const FEATURES: Feature[] = [
  {
    icon: "hotkey",
    title: "Горячие клавиши",
    text: "Назначь своё сочетание. Экспериментальный режим Fn требует доступа к мониторингу ввода и может конфликтовать с системной диктовкой.",
  },
  {
    icon: "paste",
    title: "Автовставка",
    text: "Включи автовставку, чтобы текст появился у курсора. Если переключишься в другое приложение, текст останется в буфере обмена.",
  },
  {
    icon: "llm",
    title: "Правка текста",
    text: "Локальная модель убирает слова-паразиты, расставляет знаки препинания и оформляет текст.",
  },
  {
    icon: "routing",
    title: "Стиль по приложению",
    text: "Выбери свой стиль для каждого приложения. Например, деловой для Mail и разговорный для Slack.",
  },
  {
    icon: "offline",
    title: "Диктовка офлайн",
    text: "После установки whisper.cpp и модели для диктовки достаточно микрофона и Mac.",
  },
  {
    icon: "privacy",
    title: "Приватность",
    text: "История по умолчанию выключена. Если её включить, расшифровки хранятся на Mac в зашифрованном виде.",
  },
  {
    icon: "waveform",
    title: "Два вида индикатора",
    text: "«Маленький» и «Стандартный» показывают уровень звука, таймер и место вставки. Выбери вид в разделе «Запись».",
  },
  {
    icon: "dictionary",
    title: "Свой словарь",
    text: "В главном окне рядом с «Диктовкой» и историей есть «Словарь». Добавь подсказки или настрой замену «коммит» на commit.",
  },
];

/* ---------- Platforms ---------- */
export interface Platform {
  key: "macos" | "windows" | "intel";
  name: string;
  status: "shipped" | "planned" | "unsupported";
  badge: string;
  detail: string;
}
export const PLATFORMS: Platform[] = [
  {
    key: "macos",
    name: "macOS",
    status: "shipped",
    badge: "Доступно сейчас",
    detail: "Нужен Mac с чипом Apple Silicon (M1 или новее) и macOS 13 Ventura или новее.",
  },
  {
    key: "windows",
    name: "Windows",
    status: "planned",
    badge: "В планах",
    detail: "Версия для Windows в планах. Дата выхода пока неизвестна.",
  },
  {
    key: "intel",
    name: "Intel Mac",
    status: "unsupported",
    badge: "Не поддерживается",
    detail: "Сборка для процессоров Intel недоступна.",
  },
];

/* ---------- Local models ---------- */
export const LOCAL_MODELS = [
  {
    name: "whisper.cpp",
    title: "Из голоса в текст",
    text: "Скачай движок и модель один раз или укажи свои файлы. После остановки записи Whisper распознает речь на устройстве.",
  },
  {
    name: "llama.cpp",
    title: "Правка текста по желанию",
    text: "Подключи локальную модель GGUF, чтобы убрать повторы или оформить письмо. Сочетание ⌥⌘⇧5 пропускает эту правку.",
  },
];

/* ---------- Advantages ---------- */
export interface Advantage {
  metric: string;
  label: string;
  text: string;
}
export const ADVANTAGES: Advantage[] = [
  {
    metric: "⌥⌘5",
    label: "Один хоткей",
    text: "Одно сочетание для начала и остановки записи.",
  },
  {
    metric: "WAV",
    label: "Локальная запись",
    text: "Срок хранения аудио можно изменить в настройках.",
  },
  {
    metric: "AES-GCM",
    label: "Шифрование истории",
    text: "Ключ шифрования хранится в связке ключей Mac.",
  },
  {
    metric: "RU / EN",
    label: "Язык интерфейса",
    text: "Язык меню можно выбрать независимо от языка диктовки.",
  },
];
