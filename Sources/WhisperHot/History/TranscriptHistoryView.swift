import SwiftUI

struct TranscriptHistoryView: View {
    let store: HistoryStore
    @State private var records: [TranscriptRecord] = []
    @State private var errorMessage: String?
    @State private var confirmClear = false
    @State private var copyFailed = false
    @AppStorage(Preferences.Key.historyEnabled) private var historyEnabled = Preferences.Defaults.historyEnabled

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                if errorMessage == nil {
                    Text(L10n.historyCount(records.count)).foregroundStyle(.secondary)
                }
                Spacer()
                Button(L10n.historyReload) { reload() }
                Button(L10n.historyClearAll, role: .destructive) { confirmClear = true }
                    .disabled(records.isEmpty && errorMessage == nil)
            }
            .padding()
            Divider()
            if let errorMessage {
                Text(errorMessage)
                    .textSelection(.enabled)
                    .foregroundStyle(.red)
                    .padding()
            }
            if copyFailed {
                Text(L10n.historyCopyFailure).font(.caption).foregroundStyle(.red).padding(.horizontal)
            }
            if errorMessage == nil && records.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "text.magnifyingglass").font(.largeTitle)
                    Text(L10n.historyEmpty).font(.title3)
                    Text(historyEnabled ? L10n.historyReadyToSave : L10n.historyDisabled)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if errorMessage == nil {
                List(records) { record in
                    rowView(for: record)
                        .contextMenu { Button(L10n.historyCopy) { copy(record) } }
                }
                .listStyle(.inset)
            }
        }
        .onAppear { reload() }
        .onReceive(NotificationCenter.default.publisher(for: .whisperHotHistoryWillShow)) { _ in reload() }
        .alert(L10n.historyClearTitle, isPresented: $confirmClear) {
            Button(L10n.historyCancel, role: .cancel) {}
            Button(L10n.clear, role: .destructive) {
                do {
                    try store.clear()
                    reload()
                } catch {
                    errorMessage = error.localizedDescription
                }
            }
        } message: { Text(L10n.historyClearExplanation) }
    }

    private func rowView(for record: TranscriptRecord) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(record.createdAt.formatted(date: .abbreviated, time: .shortened))
                Text(record.providerModel).font(.caption2)
                Spacer()
                Button(L10n.historyCopy) { copy(record) }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            Text(record.preview(lines: 3))
                .lineLimit(3)
            if let model = record.postProcessingModel, let preset = record.postProcessingPreset {
                Text(L10n.historyProcessed(model, preset)).font(.caption2).foregroundStyle(.secondary)
            } else if record.postProcessingFailed == true {
                Text(L10n.historyProcessingFailure(record.postProcessingFailureReason))
                    .font(.caption2).foregroundStyle(.red)
            }
        }
        .padding(.vertical, 4)
    }

    private func reload() {
        copyFailed = false
        do {
            try store.load()
            records = store.records
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func copy(_ record: TranscriptRecord) {
        copyFailed = !PasteService.copy(record.text)
    }
}

extension L10n {
    static func historySaveFailure(_ reason: String) -> String {
        lang == .ru ? "Не удалось сохранить диктовку в истории. \(reason)" : "Could not save this transcript to history. \(reason)"
    }

    static func historyCount(_ count: Int) -> String {
        lang == .ru ? "Записей: \(count)" : "Transcripts: \(count)"
    }
    static var historyEmpty: String { lang == .ru ? "Записей пока нет" : "No transcripts yet" }
    static var historyReadyToSave: String {
        lang == .ru ? "Здесь появится следующая диктовка." : "Your next dictation will appear here."
    }
    static var historyDisabled: String {
        lang == .ru ? "Включите сохранение истории в настройках приватности." : "Enable history in Privacy settings."
    }
    static var historyReload: String { lang == .ru ? "Обновить" : "Reload" }
    static var historyCopy: String { lang == .ru ? "Скопировать" : "Copy" }
    static var historyCopyFailure: String { lang == .ru ? "Не удалось записать текст в буфер обмена." : "Could not write to the clipboard." }
    static func historyProcessed(_ model: String, _ preset: String) -> String {
        lang == .ru ? "Обработка: \(model) (\(preset))" : "Processed with \(model) (\(preset))"
    }
    static func historyProcessingFailure(_ reason: String?) -> String {
        let message = lang == .ru ? "Ошибка обработки" : "Post-processing failed"
        return reason.map { "\(message): \($0)" } ?? message
    }
    static var historyClearAll: String { lang == .ru ? "Очистить историю…" : "Clear history…" }
    static var historyClearTitle: String { lang == .ru ? "Удалить все сохранённые диктовки?" : "Delete all saved transcripts?" }
    static var historyCancel: String { lang == .ru ? "Отмена" : "Cancel" }
    static var historyClearExplanation: String {
        lang == .ru ? "Зашифрованный файл истории будет удалён. Отменить удаление нельзя. Ключ в Связке ключей сохранится." :
            "This permanently deletes the encrypted transcript file. The encryption key stays in your Keychain."
    }
    private static var historyKeyRecovery: String {
        let item = "\(Keychain.defaultService) / \(Keychain.historyAccount)"
        return lang == .ru
            ? "Разблокируйте локальную связку «Вход» и проверьте запись \(item). Для чтения сохранённой истории нужен исходный 32-байтовый ключ. Если он утрачен, расшифровать файл невозможно. После восстановления исходного ключа нажмите «Обновить»."
            : "Unlock your local login keychain and check the item \(item). Reading saved history requires the original 32-byte key. If it is lost, the file cannot be decrypted. After restoring the original key, click Reload."
    }
    static var historyMissingKey: String {
        (lang == .ru ? "Ключ сохранённой истории отсутствует. " : "The key for the saved history is missing. ") + historyKeyRecovery
    }
    static var historyInvalidKey: String {
        (lang == .ru ? "Ключ истории повреждён. " : "The history key is invalid. ") + historyKeyRecovery
    }
    static var historyDecryptionFailed: String {
        (lang == .ru ? "Не удалось расшифровать историю. Проверьте, что файл истории цел и соответствует ключу. " :
            "Could not decrypt history. Check that the history file is intact and matches the key. ") + historyKeyRecovery
    }
    static func historyKeychainUnavailable(_ reason: String) -> String {
        lang == .ru ? "Связка ключей недоступна. Разблокируйте локальную связку «Вход» и нажмите «Обновить». \(reason)" :
            "Could not access Keychain. Unlock your local login keychain and click Reload. \(reason)"
    }
    static func historyDecodingFailed(_ reason: String) -> String {
        lang == .ru ? "Не удалось прочитать формат сохранённой истории. \(reason)" : "Could not decode stored history. \(reason)"
    }
}
