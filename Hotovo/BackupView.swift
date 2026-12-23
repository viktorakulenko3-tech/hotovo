import SwiftUI
import UniformTypeIdentifiers

struct BackupView: View {
    @EnvironmentObject private var store: FinanceStore
    @State private var exporting = false
    @State private var importing = false
    @State private var busy = false
    @State private var document = BackupDocument(data: Data())
    @State private var pending: Backup?
    @State private var confirm = false
    @State private var feedback: String?
    var body: some View {
        Form {
            Section("Zálohovanie") {
                Button {
                    guard !busy else { return }; busy = true
                    Task { @MainActor in
                        do { document = BackupDocument(data: try await store.backupData()); busy = false; exporting = true }
                        catch { busy = false; feedback = error.localizedDescription }
                    }
                } label: { Label("Exportovať zálohu JSON", systemImage: "square.and.arrow.up") }
                    .buttonStyle(.borderless).accessibilityIdentifier("backup.export").disabled(busy || store.isWriting)
                Button { pending = nil; importing = true } label: { Label("Obnoviť zo zálohy", systemImage: "square.and.arrow.down") }
                    .buttonStyle(.borderless).accessibilityIdentifier("backup.import").disabled(busy || store.isWriting)
                if busy { ProgressView("Spracúvam zálohu…") }
            }
            Section("O aplikácii") {
                Text("Hotovo Native 3.4")
                Text("SwiftUI · Apple Vision · Lokálne údaje").font(.footnote)
            }
        }.navigationTitle("Záloha")
        .fileExporter(isPresented: $exporting, document: document, contentType: .json, defaultFilename: "hotovo-\(Day.string(Date()))") { result in
            switch result { case .success: feedback = "Záloha bola exportovaná."; case .failure(let error): feedback = error.localizedDescription }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url):
                busy = true
                Task { @MainActor in
                    do { pending = try await store.importData(url); busy = false; if !importing { confirm = true } }
                    catch { busy = false; feedback = "Obnova zlyhala: \(error.localizedDescription)" }
                }
            case .failure(let error): feedback = error.localizedDescription
            }
        }
        .onChange(of: importing) { visible in if !visible && pending != nil { confirm = true } }
        .confirmationDialog("Nahradiť aktuálne údaje?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Obnoviť \(pending?.records.count ?? 0) záznamov", role: .destructive) {
                guard let backup = pending, !busy else { return }; pending = nil; busy = true
                Task { @MainActor in
                    do { try await store.restore(backup); busy = false; feedback = "Záloha bola obnovená." }
                    catch { busy = false; feedback = error.localizedDescription }
                }
            }
            Button("Zrušiť", role: .cancel) { pending = nil }
        } message: { Text("Odporúčame najskôr exportovať súčasnú zálohu.") }
        .alert("Záloha", isPresented: Binding(get: { feedback != nil }, set: { if !$0 { feedback = nil } })) { Button("OK") { feedback = nil } } message: { Text(feedback ?? "") }
    }
}
