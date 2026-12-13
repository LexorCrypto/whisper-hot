import Foundation

/// Supported UI languages. Stored in UserDefaults.
enum AppLanguage: String, CaseIterable, Identifiable {
    case en
    case ru

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .en: return "English"
        case .ru: return "Русский"
        }
    }
}

/// Simple localization lookup. All UI strings live here.
/// Usage: `L10n.settings` returns the localized string for the current language.
enum L10n {
    static var lang: AppLanguage {
        let raw = UserDefaults.standard.string(forKey: Preferences.Key.appLanguage) ?? Preferences.Defaults.appLanguage
        return AppLanguage(rawValue: raw) ?? .ru
    }

    // MARK: - Settings sections
    static var recording: String { lang == .ru ? "Запись" : "Recording" }
    static var postProcessing: String { lang == .ru ? "Обработка" : "Post-processing" }
    static var hotkey: String { lang == .ru ? "Горячие клавиши" : "Shortcuts" }

    static var optionalFeatures: String { lang == .ru ? "Дополнительные возможности" : "Optional features" }
    static var fnPurpose: String { lang == .ru ? "Нужно для записи по клавише Fn. Для обычного сочетания разрешение не требуется." : "Only required for the Fn key. Standard shortcuts work without it." }
    static var fnSystemHint: String { lang == .ru ? "Если Fn также открывает эмодзи или системную диктовку, выберите «Нет действия» в настройках клавиатуры macOS." : "If Fn opens Emoji or Dictation, choose Do Nothing for the globe key in macOS Keyboard settings." }
    static var openInputMonitoring: String { lang == .ru ? "Открыть настройки мониторинга ввода" : "Open Input Monitoring settings" }
    static var vocabulary: String { lang == .ru ? "Словарь" : "Dictionary" }
    static var confirmReplacementReset: String { lang == .ru ? "Заменить ваш словарь стандартным?" : "Replace your dictionary with the defaults?" }
    static var confirmAudioWipe: String { lang == .ru ? "Удалить все сохранённые аудиозаписи с этого Mac?" : "Delete all saved recordings from this Mac?" }
    static var replaceFrom: String { lang == .ru ? "Исходное слово" : "Original word" }
    static var replaceTo: String { lang == .ru ? "Замена" : "Replacement" }
    static var pickWhisper: String { lang == .ru ? "Выберите whisper-cli" : "Choose whisper-cli" }
    static var pickModel: String { lang == .ru ? "Выберите модель GGML" : "Choose a GGML model" }
    static var appName: String { lang == .ru ? "Приложение" : "App name" }
    static var activeShortcut: String { lang == .ru ? "Сейчас работает" : "Active shortcut" }
    static var speechLanguage: String { lang == .ru ? "Язык речи" : "Spoken language" }
    static var automatic: String { lang == .ru ? "Авто" : "Automatic" }
    static var needModifier: String { lang == .ru ? "Нужна ⌘, ⌥ или ⌃" : "Use ⌘, ⌥ or ⌃" }
    static var pressKeys: String { lang == .ru ? "Введите сочетание…" : "Press shortcut…" }
    static var confirmRuleReset: String { lang == .ru ? "Заменить ваши правила стандартными?" : "Replace your rules with the defaults?" }
    static var removeRow: String { lang == .ru ? "Удалить строку" : "Remove row" }

    static func days(_ value: Int) -> String {
        if lang == .ru { return value == 1 ? "1 день" : "\(value) дней" }
        return value == 1 ? "1 day" : "\(value) days"
    }

    // MARK: - Recording tab
    static var language: String { lang == .ru ? "Язык" : "Language" }
    static var languageHint: String { lang == .ru ? "Whisper использует выбранный язык как подсказку. В режиме «Авто» он сам определяет язык записи." : "Whisper uses the selected language as a hint. Choose Auto to detect the spoken language." }
    static var afterTranscription: String { lang == .ru ? "После транскрипции" : "After transcription" }
    static var autoPasteToggle: String { lang == .ru ? "Автоматически вставлять в активное приложение" : "Auto-paste into the active app" }
    static var soundChimesToggle: String { lang == .ru ? "Звуковые сигналы" : "Play sound chimes" }
    static var autoPasteHint: String { lang == .ru ? "Для автовставки нужен универсальный доступ. Если активно другое приложение, текст останется в буфере обмена." : "Auto-paste requires Accessibility. If a different app is active, the text stays on the clipboard." }
    static var indicator: String { lang == .ru ? "Индикатор" : "Indicator" }
    static var style: String { lang == .ru ? "Стиль" : "Style" }
    static var startup: String { lang == .ru ? "Автозапуск" : "Startup" }
    static var loginPending: String { lang == .ru ? "Разрешите автозапуск в системных настройках в разделе «Основные» → «Объекты входа»." : "Approve WhisperHot in System Settings → General → Login Items." }
    static var loginNotFound: String { lang == .ru ? "macOS не нашла WhisperHot среди объектов входа." : "macOS could not find WhisperHot in Login Items." }
    static var loginUnknown: String { lang == .ru ? "Не удалось проверить автозапуск." : "The login item status is unavailable." }
    static var launchAtLogin: String { lang == .ru ? "Запускать при входе в систему" : "Launch at login" }
    static var interfaceLanguage: String { lang == .ru ? "Язык интерфейса" : "Interface language" }

    // MARK: - Local models
    static var model: String { lang == .ru ? "Модель" : "Model" }
    static var choose: String { lang == .ru ? "Выбрать…" : "Choose…" }
    static var clear: String { lang == .ru ? "Очистить" : "Clear" }
    static var binary: String { lang == .ru ? "Программа" : "Executable" }
    static var ggmlModel: String { lang == .ru ? "Модель GGML" : "GGML model" }
    static var notSet: String { lang == .ru ? "не задано" : "not set" }

    static func presetName(_ preset: PostProcessingPreset) -> String {
        switch preset {
        case .cleanup: return lang == .ru ? "Пунктуация и слова-паразиты" : "Punctuation and filler words"
        case .emailStyle: return lang == .ru ? "Деловое письмо" : "Professional email"
        case .slackCasual: return lang == .ru ? "Сообщение в чате" : "Casual chat"
        case .technical: return lang == .ru ? "Технический текст" : "Technical writing"
        case .translateEnglish: return lang == .ru ? "Перевод на английский" : "Translate to English"
        case .custom: return lang == .ru ? "Своя инструкция" : "Custom instruction"
        }
    }

    // MARK: - Post-processing tab
    static var llmCleanup: String { lang == .ru ? "Правка текста" : "Text editing" }
    static var llmCleanupToggle: String { lang == .ru ? "Обрабатывать текст с помощью llama.cpp" : "Process text with llama.cpp" }
    static var llmCleanupHint: String { lang == .ru ? "Локальная модель llama.cpp может убрать слова-паразиты, изменить стиль или перевести текст." : "A local llama.cpp model can remove filler words, adjust the tone, or translate the transcript." }
    static var preset: String { lang == .ru ? "Стиль текста" : "Writing style" }
    static var customSystemPrompt: String { lang == .ru ? "Пользовательский системный промпт" : "Custom system prompt" }
    static var contextRouting: String { lang == .ru ? "Правила для приложений" : "App rules" }
    static var contextRoutingToggle: String { lang == .ru ? "Автовыбор пресета по активному приложению" : "Auto-select preset based on active app" }
    static var contextRoutingHint: String { lang == .ru ? "Выберите, как обрабатывать текст для каждого приложения." : "Choose how to edit text for each destination app." }
    static var addRule: String { lang == .ru ? "Добавить правило…" : "Add rule..." }
    static var resetToDefaults: String { lang == .ru ? "Сбросить по умолчанию" : "Reset to defaults" }
    static var bundleIDTip: String { lang == .ru ? "Совет: чтобы узнать bundle ID приложения, выполните в Терминале: osascript -e 'id of app \"Имя\"'" : "Tip: to find an app's bundle ID, run in Terminal: osascript -e 'id of app \"AppName\"'" }

    // MARK: - Hotkey tab
    static var recordStop: String { lang == .ru ? "Запись / Стоп" : "Record / Stop" }
    static var shortcutUnavailable: String { lang == .ru ? "Недоступно — используйте кнопку записи" : "Unavailable — use the record button" }
    static var shortcut: String { lang == .ru ? "Сочетание клавиш" : "Shortcut" }
    static var reset: String { lang == .ru ? "Сбросить" : "Reset" }
    static var fnKeyExperimental: String { lang == .ru ? "Клавиша Fn" : "Fn key" }
    static var useFnKey: String { lang == .ru ? "Запускать и останавливать запись клавишей Fn" : "Use Fn to start and stop recording" }
    static var hotkeyActiveHint: String { lang == .ru ? "Нажмите на поле и введите сочетание с ⌘, ⌥ или ⌃. Esc отменяет ввод." : "Click the field and press a shortcut with ⌘, ⌥ or ⌃. Press Esc to cancel." }
    static var fnActiveHint: String { lang == .ru ? "Выключите Fn, чтобы изменить сочетание клавиш." : "Turn off Fn to change the shortcut." }

    // MARK: - History & Privacy tab
    static var transcriptHistory: String { lang == .ru ? "История транскриптов" : "Transcript history" }
    static var keepLocalHistory: String { lang == .ru ? "Хранить локальную историю" : "Keep a local history" }
    static var retention: String { lang == .ru ? "Хранение" : "Retention" }
    static var keepForever: String { lang == .ru ? "Хранить бессрочно" : "Keep forever" }
    static var maxEntries: String { lang == .ru ? "Макс. записей" : "Max entries" }
    static var historyEncryptionHint: String { lang == .ru ? "История зашифрована AES-GCM. Ключ хранится в macOS Keychain и не синхронизируется в iCloud." : "History is encrypted at rest with AES-GCM. The key lives in the macOS Keychain and never syncs to iCloud." }
    static var audioRetention: String { lang == .ru ? "Хранение аудио" : "Audio retention" }
    static var keepRecordings: String { lang == .ru ? "Хранить записи" : "Keep recordings" }
    static var wipeAllAudio: String { lang == .ru ? "Удалить все аудиозаписи" : "Wipe all recorded audio now" }
    static var privacyNotes: String { lang == .ru ? "Заметки о приватности" : "Privacy notes" }
    static var localProcessingPrivacy: String { lang == .ru ? "Распознавание речи и обработка текста выполняются на этом Mac." : "Speech recognition and text processing run on this Mac." }
    static var microphonePurpose: String { lang == .ru ? "Разрешите WhisperHot записывать речь для диктовки." : "Allow WhisperHot to record your voice for dictation." }
    static var accessibilityPurpose: String { lang == .ru ? "Это разрешение нужно для автовставки текста в активное приложение." : "Allows automatic pasting into the active application." }
    static var privacyClipboard: String { lang == .ru ? "Результат попадает в системный буфер обмена, в том числе при выключенной автовставке. Менеджеры буфера могут сохранить копию." : "Results go to the system clipboard even with auto-paste off. Clipboard managers can keep a copy." }
    static var onDeviceOnly: String { lang == .ru ? "Только на этом Mac" : "Only on this Mac" }
    static var retryLocally: String { lang == .ru ? "Повторить локально и скопировать" : "Retry locally and copy" }
    static var deleteFailedRecording: String { lang == .ru ? "Удалить нераспознанную запись" : "Delete failed recording" }
    static var noSpeech: String { lang == .ru ? "Речь не обнаружена" : "No speech detected" }
    static var copyFailed: String { lang == .ru ? "Не удалось скопировать текст. Запись доступна для повтора." : "Could not copy the text. You can retry the recording." }
    static var retryCopied: String { lang == .ru ? "Результат скопирован" : "Transcript copied" }
    static var privacyFiles: String { lang == .ru ? "WAV-файлы хранятся в ~/Library/Caches/WhisperHot/recordings/. Ключ шифрования истории хранится в Связке ключей этого Mac." : "WAV files are stored in ~/Library/Caches/WhisperHot/recordings/. The history encryption key stays in this Mac’s Keychain." }

    static var editMenu: String { lang == .ru ? "Правка" : "Edit" }
    static var windowMenu: String { lang == .ru ? "Окно" : "Window" }
    static var undo: String { lang == .ru ? "Отменить" : "Undo" }
    static var redo: String { lang == .ru ? "Повторить" : "Redo" }
    static var cut: String { lang == .ru ? "Вырезать" : "Cut" }
    static var copy: String { lang == .ru ? "Скопировать" : "Copy" }
    static var paste: String { lang == .ru ? "Вставить" : "Paste" }
    static var selectAll: String { lang == .ru ? "Выбрать всё" : "Select All" }
    static var close: String { lang == .ru ? "Закрыть окно" : "Close Window" }

    // MARK: - Menu items
    static var startRecording: String { lang == .ru ? "Начать запись" : "Start Recording" }
    static var stopRecording: String { lang == .ru ? "Остановить запись" : "Stop Recording" }
    static var transcribing: String { lang == .ru ? "Транскрибация…" : "Transcribing…" }
    static var settings: String { lang == .ru ? "Настройки…" : "Settings…" }
    static var openWhisperHot: String { lang == .ru ? "Открыть WhisperHot" : "Open WhisperHot" }
    static var history: String { lang == .ru ? "История" : "History" }
    static var about: String { lang == .ru ? "О WhisperHot" : "About WhisperHot" }
    static var permissions: String { lang == .ru ? "Разрешения…" : "Permissions…" }
    static var quit: String { lang == .ru ? "Завершить WhisperHot" : "Quit WhisperHot" }

    // MARK: - Main window
    static var mainGroupSettings: String { lang == .ru ? "Настройки" : "Settings" }
    static var mainGroupData: String { lang == .ru ? "Система" : "System" }
    static var speechModel: String { lang == .ru ? "Модель речи" : "Speech model" }
    static var modelNotConfigured: String { lang == .ru ? "Не настроена" : "Not configured" }
    static var dictationDestination: String { lang == .ru ? "Куда попадёт текст" : "Text destination" }
    static var microphoneNeeded: String { lang == .ru ? "Нужен доступ к микрофону" : "Microphone access needed" }
    static func targetIfFocused(_ app: String) -> String {
        lang == .ru ? "\(app), если останется активным" : "\(app), if it stays in focus"
    }
    static var cancelRecognition: String { lang == .ru ? "Отменить распознавание" : "Cancel transcription" }
    static var recognitionCancelled: String { lang == .ru ? "Распознавание отменено. Запись можно повторить." : "Transcription cancelled. You can retry the recording." }
    static var mainDashboard: String { lang == .ru ? "Диктовка" : "Dictation" }
    static var mainPrivacySettings: String { lang == .ru ? "Приватность" : "Privacy" }
    static var mainSetup: String { lang == .ru ? "Разрешения" : "Permissions" }
    static var mainStatusReady: String { lang == .ru ? "Готов к записи" : "Ready to record" }
    static var mainStatusRecording: String { lang == .ru ? "Идёт запись" : "Recording" }
    static var mainStatusTranscribing: String { lang == .ru ? "Распознаю речь" : "Transcribing" }
    static var mainLocalReady: String { lang == .ru ? "Whisper готов к диктовке" : "Whisper is ready for dictation" }
    static var mainLocalNotReady: String { lang == .ru ? "Настройте Whisper" : "Set up Whisper" }
    static var mainOpenSettings: String { lang == .ru ? "Открыть настройки" : "Open Settings" }
    static var mainConfigureProviders: String { lang == .ru ? "Выбрать или установить модель" : "Choose or install a model" }
    static var mainMicPermission: String { lang == .ru ? "Микрофон" : "Microphone" }
    static var mainAccessibilityPermission: String { lang == .ru ? "Универсальный доступ" : "Accessibility" }
    static var mainInputMonitoringPermission: String { lang == .ru ? "Мониторинг ввода" : "Input Monitoring" }
    static var mainGranted: String { lang == .ru ? "Разрешено" : "Granted" }
    static var mainRequestAccess: String { lang == .ru ? "Запросить доступ" : "Request Access" }
    static var mainOpenSystemSettings: String { lang == .ru ? "Открыть системные настройки" : "Open System Settings" }
    static var mainLocalProviderMissingDetail: String { lang == .ru ? "Установите Whisper и модель речи или укажите пути к существующим файлам." : "Install Whisper and a speech model, or select the files you already have." }

    // MARK: - Recording / transcription banners (status menu)
    static var recordingStopTimedOut: String {
        lang == .ru ? "Не удалось вовремя завершить запись. Можно начать новую." : "The recording took too long to finish. You can start a new one."
    }
    static func incompleteRecording(_ reason: String) -> String {
        lang == .ru ? "Запись неполная. \(reason)" : "The recording is incomplete. \(reason)"
    }
    static var audioBufferUnavailable: String {
        lang == .ru ? "Не удалось выделить аудиобуфер." : "Could not allocate an audio buffer."
    }
    static func recordingErrorBanner(_ message: String) -> String {
        lang == .ru ? "⚠ Ошибка записи: \(message)" : "⚠ Recording error: \(message)"
    }
    static func transcriptionErrorBanner(_ message: String) -> String {
        lang == .ru ? "⚠ Ошибка транскрипции: \(message)" : "⚠ Transcription error: \(message)"
    }

    // MARK: - Settings sections (additional)
    static var sectionUpdates: String { lang == .ru ? "Обновления" : "Updates" }
    static var sectionAbout: String { lang == .ru ? "О приложении" : "About" }
    static var sectionVersion: String { lang == .ru ? "Версия" : "Version" }
    static var technicalVocabulary: String { lang == .ru ? "Технический словарь" : "Technical vocabulary" }
    static var recognitionHints: String { lang == .ru ? "Подсказки для распознавания" : "Recognition hints" }
    static var recognitionHintsHelp: String { lang == .ru ? "Введите термины через запятую. Локальный Whisper использует их как подсказку для распознавания." : "Enter comma-separated terms to help local Whisper recognize technical vocabulary." }
    static var addReplacement: String { lang == .ru ? "Добавить замену" : "Add replacement" }
    static var wordReplacementsHelp: String {
        lang == .ru
            ? "Замены применяются к тексту сразу после транскрипции (до LLM-обработки). Регистр не учитывается."
            : "Replacements are applied right after transcription (before LLM processing). Case-insensitive."
    }

    // MARK: - Local whisper installer
    static var installerInstall: String { lang == .ru ? "Установить" : "Install" }
    static var installerCancel: String { lang == .ru ? "Отмена" : "Cancel" }
    static var manualPathConfiguration: String {
        lang == .ru ? "Ручная настройка путей" : "Manual path configuration"
    }
    static var localWhisperInstallHelp: String {
        lang == .ru
            ? "Нажмите «Установить» для автоматической установки whisper-cpp через Homebrew и загрузки модели ggml-large-v3-turbo-q8_0 (~834 МБ). Загрузка занимает несколько минут. Или настройте пути вручную."
            : "Click Install to automatically set up whisper-cpp via Homebrew and download the ggml-large-v3-turbo-q8_0 model (~834 MB). The download takes several minutes. Or configure paths manually."
    }
    static var homebrewNotFound: String {
        lang == .ru
            ? "Homebrew не найден. Установите (2-5 мин): /bin/bash -c \"$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)\""
            : "Homebrew not found. Install (2-5 min): /bin/bash -c \"$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)\""
    }
    static var installingWhisperViaBrew: String {
        lang == .ru
            ? "Установка whisper-cpp через Homebrew (2-5 мин)..."
            : "Installing whisper-cpp via Homebrew (2-5 min)..."
    }
    static var installFinishedFilesMissing: String {
        lang == .ru
            ? "Установка завершена, но файлы не найдены"
            : "Installation finished but files not found"
    }

    // MARK: - Local LLM (post-processing)
    static var llamaCliPath: String { lang == .ru ? "Путь к llama-cli" : "llama-cli path" }
    static var ggufModelPath: String { lang == .ru ? "Путь к GGUF модели" : "GGUF model path" }
    static var localLLMHelp: String {
        lang == .ru
            ? "Полностью офлайн обработка. Установите llama.cpp: brew install llama.cpp. Скачайте GGUF модель с huggingface.co."
            : "Fully offline processing. Install: brew install llama.cpp. Download a GGUF model from huggingface.co."
    }

    // MARK: - Updates
    static var currentVersionLabel: String { lang == .ru ? "Текущая версия:" : "Current version:" }
    static var checkingUpdates: String { lang == .ru ? "Проверяю..." : "Checking..." }
    static func upToDateMessage(_ version: String) -> String {
        lang == .ru
            ? "Вы используете последнюю версию (\(version))"
            : "You're on the latest version (\(version))"
    }
    static func updateAvailableMessage(latest: String, current: String) -> String {
        lang == .ru
            ? "Доступна версия \(latest) (у вас \(current))"
            : "Version \(latest) available (you have \(current))"
    }
    static var downloadUpdate: String {
        lang == .ru ? "Скачать обновление" : "Download update"
    }
    static var checkForUpdates: String {
        lang == .ru ? "Проверить обновления" : "Check for updates"
    }
    static var aboutAppDescription: String {
        lang == .ru
            ? "macOS приложение для голосовой транскрипции. Apple Silicon (M1+), macOS 13.0+."
            : "macOS speech-to-text app. Apple Silicon (M1+), macOS 13.0+."
    }
    static var githubRateLimitExceeded: String {
        lang == .ru
            ? "Превышен лимит запросов GitHub API. Попробуйте позже."
            : "GitHub API rate limit exceeded. Try again later."
    }

    // MARK: - Indicator styles
    static func indicatorStyleName(_ s: IndicatorStyle) -> String {
        switch s {
        case .minimal: return lang == .ru ? "Маленький" : "Small"
        case .medium: return lang == .ru ? "Стандартный" : "Standard"
        }
    }

    /// Compact destination label shown in the recording indicator when the
    /// transcript will only reach the clipboard (auto-paste off, or no valid
    /// target app captured at record start).
    static var hudWorking: String { lang == .ru ? "Распознаю" : "Processing" }
    static var indicatorClipboardTarget: String { lang == .ru ? "Буфер обмена" : "Clipboard" }

    // MARK: - Audio retention policies
    static func audioRetentionName(_ r: AudioRetention) -> String {
        switch r {
        case .immediate:
            return lang == .ru
                ? "Удалять сразу после транскрипции (рекомендуется)"
                : "Delete immediately after transcription (recommended)"
        case .oneHour:
            return lang == .ru ? "Хранить 1 час" : "Keep for 1 hour"
        case .oneDay:
            return lang == .ru ? "Хранить 24 часа" : "Keep for 24 hours"
        case .untilQuit:
            return lang == .ru
                ? "Хранить до выхода из WhisperHot (по возможности; не сработает при принудительном завершении или сбое)"
                : "Keep until WhisperHot quits (best-effort; skipped on force-quit / crash)"
        case .forever:
            return lang == .ru ? "Хранить бессрочно" : "Keep forever"
        }
    }
}
