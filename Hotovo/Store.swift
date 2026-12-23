import Foundation
import SwiftUI
import UniformTypeIdentifiers

// File encoding, full validation and disk access run off the UI actor.
actor BackupWriter {
    let file: URL
    init(file: URL) { self.file = file }
    func save(_ backup: Backup) throws {
        _ = try backup.validated()
        let data = try JSONEncoder().encode(backup)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: file.path) {
            let previous = file.deletingLastPathComponent().appendingPathComponent("hotovo-previous.json")
            // Do not change the live file if the safety copy or the atomic write fails.
            let old = try Data(contentsOf: file)
            try old.write(to: previous, options: [.atomic, .completeFileProtectionUnlessOpen])
        }
        try data.write(to: file, options: [.atomic, .completeFileProtectionUnlessOpen])
        publishWidget(backup)
    }
    func export(_ backup: Backup, original: Bool) throws -> Data {
        if original { return try Data(contentsOf: file) }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(backup)
    }
    func readBackup(_ url: URL) throws -> Backup {
        let granted = url.startAccessingSecurityScopedResource(); defer { if granted { url.stopAccessingSecurityScopedResource() } }
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= 25_000_000 else { throw HotovoError.invalidBackup }
        let data = try Data(contentsOf: url); guard data.count <= 25_000_000 else { throw HotovoError.invalidBackup }
        let backup = try JSONDecoder().decode(Backup.self, from: data); _ = try backup.validated(); return backup
    }
}
@MainActor final class FinanceStore: ObservableObject {
    @Published private(set) var records: [Entry] = []
    @Published private(set) var settings = AppSettings()
    @Published private(set) var isWriting = false
    @Published var message: String?
    private var readFailed = false
    private let file: URL
    private let writer: BackupWriter
    init(fileURL: URL? = nil) {
        var selectedFile = fileURL ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("hotovo-native-v2.json")
        #if DEBUG
        if fileURL == nil && ProcessInfo.processInfo.arguments.contains("--ui-testing") {
            selectedFile = FileManager.default.temporaryDirectory.appendingPathComponent("Hotovo-UITests/hotovo-native-v2.json")
            try? FileManager.default.removeItem(at: selectedFile.deletingLastPathComponent())
        }
        #endif
        file = selectedFile; writer = BackupWriter(file: selectedFile)
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        do { let backup = try JSONDecoder().decode(Backup.self, from: Data(contentsOf: file)); records = try backup.validated(); settings = backup.settings ?? AppSettings() }
        catch { readFailed = true; message = "Údaje sa nepodarilo načítať. Súbor zostal zachovaný. Exportujte ho cez Záloha; neodinštalujte aplikáciu. Pred novými záznamami obnovte platnú zálohu." }
    }
    private func write(_ next: [Entry], restoring: Bool = false, newSettings: AppSettings? = nil) async throws {
        guard !isWriting else { throw ActionFailure(message: "Predchádzajúce ukladanie ešte prebieha. Počkajte, prosím.") }
        guard !readFailed || restoring else { throw ActionFailure(message: "Pôvodné údaje sa nepodarilo načítať. Najskôr ich exportujte cez Záloha a obnovte platnú zálohu.") }
        isWriting = true; defer { isWriting = false }
        let nextSettings = newSettings ?? settings
        try await writer.save(Backup(settings: nextSettings, records: next))
        records = next; settings = nextSettings; readFailed = false
    }
    func save(_ entry: Entry) async throws {
        var next = records; if let i = next.firstIndex(where: { $0.id == entry.id }) { next[i] = entry } else { next.append(entry) }
        try await write(next)
    }
    func delete(_ id: String) async throws { try await write(records.filter { $0.id != id }) }
    func restore(_ backup: Backup) async throws { try await write(backup.records, restoring: true, newSettings: backup.settings ?? AppSettings()) }
    func updateSettings(_ next: AppSettings) async throws { try await write(records, newSettings: next) }
    func refreshWidget() async {
        guard !readFailed else { return }
        await writer.publishWidget(Backup(settings: settings, records: records))
    }
    func rateText(for currency: String) -> String {
        let saved = settings.rateText(currency)
        if FX.rate(saved) != nil { return saved }
        return records.filter { $0.currency == currency }.max { $0.date < $1.date }?.unitsPerEUR ?? ""
    }
    func total(_ entries: [Entry]) -> Int { entries.reduce(0) { $0 + $1.converted(to: settings) } }
    func backupData() async throws -> Data { try await writer.export(Backup(settings: settings, records: records), original: readFailed) }
    func importData(_ url: URL) async throws -> Backup { try await writer.readBackup(url) }
}
struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}
