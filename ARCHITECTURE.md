# Архитектура

WhisperHot (до 0.3.0 — WhisperLocal) — Swift 5.9 / SwiftPM macOS
приложение. Компактная кодовая база (несколько десятков Swift-файлов,
порядка 9 тыс. строк; точное число дрейфует почти с каждым коммитом —
пересчитывайте `find Sources/WhisperHot -name '*.swift' | xargs wc -l`,
не полагайтесь на цифру в этом файле буквально). После v0.7.2 добавлены
sleep/wake recovery, per-session audio primitives, ephemeral
URLSession, полноценное главное окно и защита от Keychain prompt-loop.
Три SwiftPM target:
`WhisperHotLib` (library), `WhisperHot` (thin executable),
`WhisperHotTests` (unit tests с @testable import). AppKit — основная оболочка,
SwiftUI живёт внутри Main Window, Settings, Onboarding, History и
recording indicator через `NSHostingView`.

Платформенный статус: текущая реализация macOS-only. Windows-порт
зафиксирован как отдельное направление в
[`docs/windows-support-plan.md`](docs/windows-support-plan.md); он требует
платформенных адаптеров вместо прямой сборки текущего AppKit/AVFoundation
кода под Windows.

## Действующий путь диктовки

Звук, словарные подсказки, инструкции для правки и текст диктовки обрабатываются только на Mac. Обычная диктовка и повтор используют локальный whisper.cpp. При включённой постобработке текст получает локальный llama.cpp. Буфер обмена для результата ограничен текущим Mac. Сеть используется по явной команде для установки движка, скачивания модели или проверки версии. Эти операции не получают содержимое диктовки.

Запись и локальный повтор используют один маршрут распознавания. После словарных замен результат направляется в локальный текстовый редактор, если он включён, затем в историю согласно настройкам и в буфер обмена текущего Mac. При разрешённой автовставке текст получает активное приложение.

Сетевые классы и диаграммы прежних выпусков сохранены ниже для чтения истории. Решение ADR-020 исключило их из конвейера диктовки.

## Почему AppKit, а не MenuBarExtra

Первая редакция плана тянулась к SwiftUI `MenuBarExtra` и SwiftUI
settings scene. Ревизия перешла на AppKit `NSStatusItem`, потому что:

1. Recording indicator — это non-activating floating `NSPanel` с
   специфичными флагами `collectionBehavior` (`canJoinAllSpaces`,
   `stationary`, `fullScreenAuxiliary`). MenuBarExtra не даёт
   такого уровня контроля над окнами.
2. Main Window, Settings и Onboarding должны уметь возвращать фокус на
   приложение, в которое ты диктовал. Для этого нужен ручной захват
   `previousApp = NSWorkspace.shared.frontmostApplication` и явный
   `.activate(options: [])` перед записью или на close. SwiftUI scenes
   крадут фокус агрессивно и неудобны для такой задачи.
3. Auto-paste зависит от того, что перед стартом записи WhisperHot
   отдаёт фокус целевому приложению. После main-window MVP приложение
   больше не `LSUIElement` и появляется в Dock, но AppKit shell всё ещё
   нужен, чтобы вручную управлять focus handoff.

SwiftUI всё равно используется для всего реального UI внутри этих
окон. Внешний контейнер — AppKit, содержимое — SwiftUI.

## Карта модулей

```
Sources/WhisperHot/
├── WhisperHotApp.swift           @main entry point; регистрирует defaults
├── AppDelegate.swift             NSApplication lifecycle; retention hooks
├── MenuBarController.swift       Status item, state machine, фабрика провайдеров
│
├── Audio/
│   ├── AudioError.swift
│   ├── AudioRecorder.swift       AVAudioEngine → 16 kHz mono PCM WAV
│   └── SoundPlayer.swift         Custom AIFF из bundle, fallback на системные
│
├── ContextRouter/
│   ├── ContextRule.swift          Модель правила (bundleID → preset)
│   └── ContextRouter.swift        Маршрутизатор: target app → PostProcessingPreset
│
├── Hotkey/
│   ├── HotkeyManager.swift       Carbon RegisterEventHotKey (⌥⌘5 + ⌥⌘⇧5 raw)
│   ├── HotkeyRecorder.swift      SwiftUI recorder для кастомного хоткея
│   └── FnKeyMonitor.swift        CGEventTap на maskSecondaryFn (opt-in)
│
├── Transcription/
│   ├── TranscriptionService.swift  Протокол + TranscriptionOptions + result
│   ├── TranscriptionCoordinator.swift  Pipeline: provider → fallback → replace → post-process
│   ├── FallbackTranscriptionService.swift  Offline fallback wrapper
│   ├── WordReplacement.swift      Словарь замен (коммит→commit и т.д.)
│   ├── TranscriptionError.swift
│   └── Providers/
│       ├── OpenAICompatibleSTTProvider.swift  OpenAI + Groq
│       ├── OpenRouterAudioProvider.swift       Chat completions with audio
│       └── LocalWhisperProvider.swift          whisper.cpp subprocess
│
├── PostProcessing/
│   ├── PostProcessingPreset.swift  Cleanup, email, Slack, technical, ...
│   ├── LLMPostProcessor.swift      /chat/completions (OpenRouter/OpenAI/Groq/custom)
│   └── LocalLLMProcessor.swift    llama-cli subprocess (полностью офлайн)
│
├── Paste/
│   └── PasteService.swift        Pasteboard write + guarded CGEventPost
│
├── Permissions/
│   ├── PermissionsCoordinator.swift  Mic, AX, Input Monitoring
│   └── OnboardingWindowController.swift  First-run window
│
├── Settings/
│   ├── Preferences.swift         UserDefaults ключи + типизированные accessors
│   └── SettingsView.swift        SwiftUI settings sections; standalone sidebar + embedded main-window mode
│
├── SettingsWindowController.swift  NSWindow host для SettingsView
├── MainWindow/
│   └── MainWindowController.swift  Dock window shell: Dashboard, settings sections, History, Setup
│
├── Indicator/
│   ├── IndicatorController.swift   NSPanel owner; читает Preferences, мапит 2 стиля
│   ├── IndicatorViewModel.swift    20 Hz RMS + elapsed + destination publisher
│   ├── MinimalIndicatorView.swift  Компактная капсула: dot + 5-bar wave + timer + "→ цель"
│   └── MediumIndicatorView.swift   Средняя панель: dot + 20-bar RMS wave + timer + "→ цель"
│
├── LocalSetup/
│   ├── WhisperInstaller.swift    One-click brew install + model download
│   └── UpdateChecker.swift       GitHub Releases API, semver compare
│
├── Localization/
│   └── L10n.swift                Русский/английский UI, переключатель в Settings
│
├── Keychain/
│   └── Keychain.swift            String + Data API, не-синкаемые items
│
├── History/
│   ├── TranscriptRecord.swift    Плоский Codable model
│   ├── HistoryStore.swift        AES-GCM файл + key orphan guard
│   └── HistoryWindowController.swift  SwiftUI List через NSHostingView
│
├── LaunchAtLogin/
│   └── LaunchAtLoginController.swift  SMAppService.mainApp wrapper
│
├── Concurrency/
│   └── DataBuffer.swift            Thread-safe NSLock-guarded byte accumulator
│                                   (shared by всех subprocess pipe drain handlers)
│
├── Networking/
│   ├── Endpoints.swift             Single source of truth для HTTP-эндпоинтов
│   │                               (OpenAI/OpenRouter/Groq/PolzaAI, stt + chat)
│   └── HTTPClient.swift            Shared ephemeral URLSession для всех cloud
│                                   провайдеров; `timeoutIntervalForResource = 180s`,
│                                   `waitsForConnectivity = false` (ADR-015)
│
└── Privacy/
    └── AudioRetentionSweeper.swift    Startup sweep + shutdown wipe
```

## Историческая диаграмма одной записи до ADR-020

```
Пользователь жмёт ⌥⌘5
   │
   ▼
HotkeyManager (Carbon) → onHotkey (синхронно, main thread)
   │
   ▼
MenuBarController.toggleRecording
   │  state: .idle → .recording
   │  захватывает frontmostApplication в `recordingTarget`
   │  ставит AudioRetentionSweeper.activeRecordingURL = url
   │  играет стартовый chime
   ▼
AudioRecorder.startRecording
   │  AVAudioEngine.inputNode.installTap (real-time thread)
   │    └→ AVAudioConverter → 16 kHz mono Int16 PCM
   │         └→ session.writerQueue.async → AVAudioFile.write
   │  session.tapGroup.enter/leave для учёта in-flight callback'ов
   │  per-session DispatchGroup + DispatchQueue (ADR-015)
   │  OSAllocatedUnfairLock на session + RMS
   ▼
Пользователь говорит. IndicatorViewModel поллит currentRMS на 20 Hz.
   │
   │  Если во время записи меняется аудиоустройство (AirPods, USB-микрофон,
   │  смена входа в System Settings) — прилетает
   │  .AVAudioEngineConfigurationChange:
   │    AudioRecorder.handleConfigurationChange
   │      │  removeTap; engine.stop
   │      ▼
   │    attemptDeviceSwitch (attempt 0…9, до 10 попыток)
   │      │  фаза A: пересобирает AVAudioEngine (если сменился default
   │      │           input device), новый converter + inputFormat; отказ
   │      │           здесь не трогает живую сессию — просто следующий ретрай
   │      │  фаза B: sessionLock очищается, tapGroup.wait(timeout: 500 мс)
   │      │  фаза C: публикует successor (наследует audioFile / outputURL /
   │      │           writerQueue / tapGroup), installTap, engine.start()
   │      ▼
   │    ├─ успех → запись продолжается в тот же WAV (ADR-019)
   │    │
   │    ├─ обычная ошибка (invalidInputFormat / converterUnavailable /
   │    │  engineStartFailed) и попытки ещё остались → asyncAfter(150 мс),
   │    │  следующая попытка (только попытки 1…9 идут через задержку —
   │    │  суммарно 1.35 с фиксированного backoff, попытка 0 синхронна);
   │    │  все 10 попыток исчерпаны → abandonSwitch
   │    │
   │    └─ AudioError.tapDrainTimedOut (drain фазы B не уложился в 500 мс) —
   │       терминально, БЕЗ ретрая, сразу abandonSwitch (исходная сессия
   │       перед throw возвращается в слот)
   │      ▼
   │    abandonSwitch → resetAfterWake() → onAutoStop()
   │      │  resetAfterWake логирует "orphaned WAV" и НЕ удаляет файл;
   │      │  handleAutoStop возвращает меню в .idle, транскрипция не стартует
   │      │  WAV остаётся на диске до срабатывания политики AudioRetention
   │      │  (.forever — никогда автоматически; .untilQuit — при выходе
   │      │  и на следующем запуске)
   │
   ▼
Пользователь жмёт ⌥⌘5 снова
   │
   ▼
MenuBarController.stopRecordingFromMenu
   │  играет stop chime
   ▼
AudioRecorder.stopRecording
   │  removeTap; engine.stop; capture session + clear slot
   │  finished.tapGroup.wait; finished.writerQueue.sync {}
   │  возвращает WAV URL (per-session primitives, ADR-015)
   ▼
MenuBarController.kickOffTranscription
   │  state: .recording → .transcribing
   │  cancel any prior transcriptionTask; bump epoch (ADR-015)
   │  строит service через makeTranscriptionService(for: Preferences.provider)
   │  снапшотит PostProcessingOptions + LLMPostProcessor если включён
   │
   │  transcriptionTask = Task.detached:
   │   ├─ service.transcribe(url, options)  [network / subprocess]
   │   ├─ опциональный postProcessor.process(raw.text) [network]
   │   └─ await self?.deliverTranscriptionResult(outcome:epoch:)
   │
   │  deliverTranscriptionResult (main actor):
   │   ├─ epoch != current → drop (stale: cancelled/superseded run)
   │   └─ epoch ok → finishTranscription(outcome:)
   │
   ▼
MenuBarController.finishTranscription (main actor)
   │  state: .transcribing → .idle
   │
   ├─ .success:
   │   ├─ Preferences.autoPaste → PasteService.deliver
   │   │    (focus guard, secure-input guard, CGEventPost Cmd+V)
   │   ├─ иначе pasteboard-only write
   │   ├─ playChimeIfEnabled(.done)
   │   ├─ Preferences.historyEnabled → historyStore.append
   │   ├─ Preferences.audioRetention == .immediate AND history OK
   │   │    → AudioRetentionSweeper.delete(url)
   │   └─ postProcessing .failed → setPostProcessingError banner
   │
   └─ .failure:
       └─ только NSLog; WAV остаётся для ретрая
```

## Threading model

- **Main thread.** Весь lifecycle, state machine, hotkey callbacks,
  UI updates, управление NSPanel, Settings, Keychain reads.
- **Real-time audio thread.** Callback от
  `AVAudioEngine.inputNode.installTap`. Захватывает session через
  `OSAllocatedUnfairLock` (разовый снапшот, локи не держатся на
  I/O), запускает `AVAudioConverter` в свежий `AVAudioPCMBuffer`,
  диспатчит реальный `AVAudioFile.write` на serial `writerQueue`.
- **writerQueue.** Serial dispatch queue с QoS `userInitiated`.
  Весь диск I/O для записи происходит здесь, чтобы audio thread
  никогда не блокировался на filesystem-стоппере. `stopRecording`
  дренит её через `writerQueue.sync {}` после ожидания `tapGroup`
  для in-flight callback'ов.
- **Task.detached (транскрибация).** Background concurrency domain
  для network upload + сборки multipart + опционального
  post-processing. Никогда не на main. Возвращает результаты на main
  через `await self?.finishTranscription(outcome:)`.
- **Carbon event handler.** Только для Fn key path. Работает на
  main runloop потому что мы добавляем `CGEventTap` source в
  `CFRunLoopGetMain()`. Триггерит `onFnKeyPressed` синхронно.
- **NotificationCenter observer queues.** Config change для
  `AVAudioEngineConfigurationChange` слушает на main. Observer
  UserDefaults changes для Fn-key toggle слушает на main.
- **Process.terminationHandler.** Для `LocalWhisperProvider`.
  Работает на private dispatch queue. Читает дренированные данные
  из буферов, защищённых `DispatchGroup`, и резьюмит continuation.

## Ключевые design-решения

### Историческая фабрика провайдеров до ADR-020

`MenuBarController.makeTranscriptionService(for:)` создаёт свежий
объект провайдера каждый раз, когда запись останавливается. Это
позволяет пользователю переключить провайдера в Settings и
использовать новый на следующей же записи — без рестарта, без
observer'ов. Объекты провайдеров дёшевы в создании (пара closure'ов
и endpoint URL), так что трейд целиком в плюс.

### Плоская post-processing provenance в TranscriptRecord

`PostProcessingOutcome` — sealed enum внутри TranscriptionResult
(`.succeeded(model, preset)` / `.failed(reason)` / nil). Но когда
он попадает в `TranscriptRecord` для хранения в истории, три
состояния разворачиваются в nullable flat поля:
`postProcessingModel` / `postProcessingPreset` / `postProcessingFailed`
/ `postProcessingFailureReason`.

Обоснование: Codable enum synthesis хрупок к schema evolution.
Плоские nullable поля лучше переживают добавление кейсов,
переименования и миграции формата, чем sealed-enum Codable blob.

### Audio retention задан приложением, не провайдером

`OpenAICompatibleSTTProvider` принимает `maxAudioBytes` в init.
И OpenAI, и Groq сейчас уходят на 25 MB — это hard limit OpenAI и
предел free tier Groq. Dev tier Groq выше (100 MB + URL upload для
больших файлов), но default остаётся консервативным.
`OpenRouterAudioProvider` ограничен 8 MB потому что OpenRouter не
публикует ceiling и возвращает 413 на oversized chat requests.

Cap бросает `TranscriptionError.audioFileTooLarge` ДО какого-либо
base64 encoding или сборки multipart. Fail fast, не трать CPU на
загрузки, которые провайдер отклонит.

### Carbon fallback остаётся живым пока Fn пытается стартовать

`MenuBarController.syncHotkeyBindings` СНАЧАЛА пробует
`fnKeyMonitor.start()` когда пользователь включает toggle. Только
на успехе он делает `hotkeyManager.unregister()` Carbon. На
неудаче он вызывает `hotkeyManager.register()`, чтобы Carbon был
живым как fallback, и поднимает 3-секундный retry timer
(`fnRetryTimer`, `tolerance = 1.0`), который поллит пока Fn не
поднимется или пока пользователь не выключит toggle.

Пользователь никогда не остаётся без работающего keyboard trigger.
Это инвариант.

### Зашифрованная история отказывается осиротить ciphertext

`HistoryStore.encryptionKey()` строго обрабатывает "first use"
detection. Отсутствующий Keychain item интерпретируется как
first-use ТОЛЬКО если `history.bin` тоже не существует. Если файл
есть, а ключ пропал, метод бросает `HistoryError.decryptionFailed`
с remediation текстом, указывающим на Settings → History → Clear
all. Он никогда не создаёт молча replacement ключ, который оставил
бы старый зашифрованный файл un-decryptable.

### Stage manager и multi-display индикатор

`IndicatorController.positionOnScreen` использует
`NSScreen.main ?? NSScreen.screens.first`, потому что
`NSScreen.main` отслеживает экран key window активного приложения
и может быть nil. `collectionBehavior` панели —
`[.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]`
так что она переживает переходы между Spaces и full-screen.
Точное позиционирование эвристическое ("top-center видимой
области, 12pt ниже menu bar"), не идеальное под Stage Manager,
но корректное для общего случая.

### Стабильная подпись вместо ad-hoc

До 0.2.1 `build.sh` подписывал `.app` ad-hoc (`codesign --sign -`).
Ad-hoc identity выводится из code-directory-хэша бинаря, поэтому
каждая пересборка давала новый designated requirement. Все
Keychain items, ACL которых трастил предыдущую идентичность,
начинали выпрашивать login-пароль на каждый доступ. Та же проблема
и с TCC grants (Accessibility, Microphone): смена подписи = новое
приложение в глазах macOS.

0.2.1+ подписывается стабильным self-signed сертификатом
`whisper-hot-local` из login keychain пользователя. SHA-1 cert'а
фиксирован между пересборками, так что после одного клика
"Always Allow" на первом запуске новой идентичности все последующие
сборки молчат. Сертификат создаётся однократно через
`scripts/create-signing-identity.sh` — идемпотентный скрипт, который
генерит RSA 2048 + self-signed X.509 с `extendedKeyUsage codeSigning`,
заливает его через `security import` + `set-key-partition-list`,
пишет user-domain trust через `add-trusted-cert`, и прогоняет
end-to-end signing probe (компилит stub Mach-O, подписывает,
верифицирует). Любая ошибка на любом шаге валит скрипт.

`build.sh` резолвит identity через `security find-identity -p
codesigning` по CN. Если identity отсутствует или найдены
дубликаты — скрипт падает с инструкцией запустить one-shot setup.
Ad-hoc fallback не предусмотрен специально: тихий откат на ad-hoc
был бы именно тем регрессом, от которого мы ушли.

Для публичной раздачи `build.sh` поддерживает
`SIGNING_MODE=developer-id`. В этом режиме identity должна быть
Apple-issued `Developer ID Application: ... (TEAMID)`, а подпись
получает Hardened Runtime (`--options runtime`), timestamp и
`Resources/WhisperHot.entitlements` с audio-input entitlement для
доступа к микрофону. `build-dmg.sh` в том же режиме подписывает DMG,
заливает его через `xcrun notarytool submit --wait`, staple-ит ticket
через `xcrun stapler`, и проверяет Gatekeeper assessment. Credentials
для `notarytool` хранятся в Keychain профилем `WhisperHotNotary`,
который создаётся интерактивным `scripts/setup-notary-profile.sh`.

В 0.7.1 была попытка repair'ить старые Keychain item ACL через
`kSecAttrAccess`; на живых user items это могло вызвать повторяющийся
macOS prompt-loop. 0.7.2 откатывает этот путь полностью. Главное окно
не читает API key при запуске и по 0.75s UI timer: provider readiness
для cloud-провайдеров показывается без touching Keychain. Реальное
чтение ключа остаётся только на явных путях, где secret действительно
нужен: Providers/Settings и transcription pipeline.

Два макОС-specific gotchas зашиты в комментарии
`scripts/create-signing-identity.sh` шаг [2/7]:

1. OpenSSL 3.x держит PBE-SHA1-3DES / RC2 / MD5 за "legacy provider",
   который не загружен по умолчанию. Без `-legacy` флага
   `-keypbe`/`-certpbe` тихо игнорируются, и файл выходит
   AES-256-CBC + SHA-256, который Apple `security import` не
   понимает.
2. Apple `security` на macOS 13+ отвергает PKCS#12 с пустым
   passphrase, выдавая `MAC verification failed during PKCS12
   import (wrong password?)`, даже если формат правильный. Скрипт
   генерит случайный transport passphrase через `openssl rand -hex`,
   передаёт в обе команды, и отпускает его с tempdir'ом.

### iCloud-safe build output

`build.sh` собирает `.app` bundle под
`~/Library/Caches/WhisperHot-build/`, не под `./build/` в корне
проекта. Причина: проект живёт в `~/Documents`, который синкается
iCloud Drive. File Provider переклеивает
`com.apple.FinderInfo` и `com.apple.fileprovider.fpfs#P` xattrs к
файлам в iCloud-синкаемых директориях быстрее чем `xattr -cr`
может их снять, и `codesign` отказывается подписывать что-либо
с такими xattrs на месте. Перемещение вывода за пределы
синкаемого дерева — единственный надёжный фикс.

## Остаточные риски

Задокументированы в `whisper.md` §14 и подняты в codex review, но
не блокеры для 0.1.0:

- **Focus TOCTOU на paste.** Всегда есть микроскопическое окно
  между focus-check в `PasteService.deliver` и реальным
  `CGEventPost`. Нормальные race деградируют до clipboard-only.
  Убрать в приложении нельзя.
- **`.untilQuit` на force-quit.** `applicationWillTerminate` не
  срабатывает на force-quit или краше. Startup sweep на следующем
  запуске подхватывает остатки файлов (Block 18 добавил явный
  `.untilQuit` launch wipe для этого случая).
- **Per-tap AVAudioPCMBuffer allocation.** Не real-time perfect,
  но voice recorder на 16 kHz mono имеет достаточно низкий
  data rate, чтобы давление аллокаций не было измеримым.
- **Позиционирование под Stage Manager / multi-display.**
  Эвристическое, не pixel-perfect.
- **BTM / Login Items state при смене install-пути.** Apple
  документирует, что Login Items cleanup задержан. Dev-mode
  тестирование `SMAppService` из `~/Library/Caches/` — шум.

## Версия

Единый источник правды для shipping версии —
`Resources/Info.plist` → `CFBundleShortVersionString`. Верхнеуровневый
файл `VERSION` дублирует её для удобства tooling. `build-dmg.sh`
читает значение из Info.plist через `plutil -extract` и называет
DMG как `WhisperHot-<version>.dmg`.
