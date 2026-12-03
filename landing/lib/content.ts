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
  { id: "providers", label: "Локальные модели" },
  { id: "advantages", label: "Преимущества" },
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
    title: "Нажми \u2325\u23185",
    text: "Стартовый chime звучит, когда микрофон реально готов. Появляется плавающий индикатор — можно говорить сразу.",
  },
  {
    n: "02",
    title: "Говори",
    text: "Живая RMS-волна и таймер показывают, что тебя слышно. Одно приложение, ноль вкладок, ноль отвлечения.",
  },
  {
    n: "03",
    title: "Текст у курсора",
    text: "Транскрипт попадает в буфер и автоматически вставляется через Cmd+V туда, где стоит курсор. Слышишь done-chime.",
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
    title: "Хоткей под себя",
    text: "\u2325\u23185 старт/стоп, \u2325\u2318\u21E75 — сырой текст без обработки. Хоткей переназначается — можно повесить запись даже на одну клавишу Fn (🌐, экспериментально: нужен доступ Input Monitoring).",
  },
  {
    icon: "paste",
    title: "Авто-вставка",
    text: "Текст сам оказывается у курсора в любом приложении — Slack, Notes, терминал, IDE. Никогда не теряется: он всегда и в буфере.",
  },
  {
    icon: "llm",
    title: "LLM-обработка",
    text: "Локальная модель может убрать слова-паразиты, расставить знаки препинания и подготовить письмо.",
  },
  {
    icon: "routing",
    title: "Контекстный роутинг",
    text: "Стиль обработки выбирается по активному приложению: Slack — казуально, Mail — формально, VS Code — техдокументация.",
  },
  {
    icon: "offline",
    title: "Диктовка без интернета",
    text: "После установки whisper.cpp и модели для диктовки достаточно микрофона и твоего Mac.",
  },
  {
    icon: "privacy",
    title: "Приватность по умолчанию",
    text: "История выключена по умолчанию. Если включить её, записи сохраняются на Mac с шифрованием AES-GCM.",
  },
  {
    icon: "waveform",
    title: "2 стиля индикатора",
    text: "Маленький и средний — живая RMS-волна с фирменным градиентом, таймер записи и куда попадёт текст: активное приложение при авто-вставке, иначе буфер обмена.",
  },
  {
    icon: "dictionary",
    title: "Технический словарь",
    text: "Подсказки распознавания (commit, deploy, push) и автозамены после транскрипции: коммит → commit, деплой → deploy.",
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
    detail: "macOS 13.0 Ventura и новее на Apple Silicon (M1 и новее). Dock-иконка, главное окно и быстрый контроллер в menu bar.",
  },
  {
    key: "windows",
    name: "Windows",
    status: "planned",
    badge: "В дорожной карте",
    detail: "Порт принят как продуктовая цель — отдельная работа, а не флаг сборки: текущий код завязан на AppKit, AVAudioEngine и Keychain.",
  },
  {
    key: "intel",
    name: "Intel Mac",
    status: "unsupported",
    badge: "Не поддерживается",
    detail: "Поддержка Intel не входила в цели MVP. Нужен процессор Apple Silicon.",
  },
];

/* ---------- Local models ---------- */
export const LOCAL_MODELS = [
  {
    name: "whisper.cpp",
    title: "Из голоса в текст",
    text: "Скачай движок и модель один раз или укажи файлы, которые уже есть на Mac. После остановки записи Whisper расшифрует звук на устройстве.",
  },
  {
    name: "llama.cpp",
    title: "Правка текста по желанию",
    text: "Подключи локальную модель GGUF, чтобы убрать повторы, оформить письмо или переписать фразу. Сочетание ⌥⌘⇧5 пропускает эту правку.",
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
    text: "Одно сочетание начинает и заканчивает диктовку в активном приложении.",
  },
  {
    metric: "WAV",
    label: "Локальная запись",
    text: "В настройках приватности можно выбрать срок хранения записи и удалить сохранённое аудио.",
  },
  {
    metric: "AES-GCM",
    label: "Шифрование истории",
    text: "Транскрипты из включённой истории шифруются ключом, который хранится в Keychain этого Mac.",
  },
  {
    metric: "RU / EN",
    label: "Язык интерфейса",
    text: "Язык меню и настроек можно выбрать независимо от языка диктовки.",
  },
];
