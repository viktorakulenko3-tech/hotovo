import SwiftUI
import PhotosUI
import AVFoundation

enum MainSheet: Identifiable {
    case entry(EditDraft), settings, repeatPicker
    var id: String {
        switch self { case .entry(let draft): return "entry-" + draft.id.uuidString; case .settings: return "settings"; case .repeatPicker: return "repeat" }
    }
}
struct MainView: View {
    @EnvironmentObject private var store: FinanceStore
    @State private var month = Date()
    @State private var route: MainSheet?
    @State private var pendingRepeat: EditDraft?
    @State private var pendingScan: EditDraft?
    @State private var photo: PhotosPickerItem?
    @State private var photoPicker = false
    @State private var camera = false
    @State private var captured: Data?
    @State private var scanning = false
    @State private var scanID: UUID?
    @State private var scanTask: Task<Void, Never>?
    @State private var scanStatus = "Rozpoznávam bloček…"
    @State private var testLaunchHandled = false
    @State private var search = ""
    @State private var recordType = "all"
    private var brandGreen: Color {
        Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.34, green: 0.90, blue: 0.43, alpha: 1)
                : UIColor(red: 0.06, green: 0.45, blue: 0.16, alpha: 1)
        })
    }
    private var monthRecords: [Entry] { store.records.filter { $0.date.hasPrefix(String(Day.string(month).prefix(7))) }.sorted { $0.date > $1.date } }
    var body: some View {
        let monthly = monthRecords
        let income = store.total(monthly.filter { $0.type == "income" })
        let expense = store.total(monthly.filter { $0.type == "expense" })
        return TabView {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        HStack(spacing: 12) {
                            ZStack {
                                LinearGradient(colors: [Color(red: 0.15686, green: 0.80392, blue: 0.25490), Color(red: 0.14467, green: 0.84101, blue: 0.32131)], startPoint: .top, endPoint: .bottom)
                                Image("HotovoHeaderReceipt").resizable().scaledToFit().opacity(0.85)
                                Image("HotovoHeaderCheckmark").resizable().scaledToFit()
                            }
                            .frame(width: 48, height: 48)
                            .clipShape(RoundedRectangle(cornerRadius: 11))
                            .overlay(RoundedRectangle(cornerRadius: 11).stroke(Color.white.opacity(0.3), lineWidth: 0.5))
                            .accessibilityHidden(true)
                            Text("hotovo").font(.largeTitle.bold()).foregroundColor(brandGreen)
                        }.accessibilityElement(children: .combine).accessibilityLabel("hotovo")
                        monthControl
                        ExpenseChart(parts: ExpenseBreakdown.make(monthly, settings: store.settings), currency: store.settings.balanceCurrency, period: month.formatted(.dateTime.month(.wide).year().locale(Locale(identifier: "sk_SK"))))
                        VStack(alignment: .leading, spacing: 12) { Text("Zostatok za mesiac").fontWeight(.semibold); Text(Money.format(income - expense, currency: store.settings.balanceCurrency)).font(.largeTitle.bold()).minimumScaleFactor(0.5); Text("Príjmy mínus výdavky · \(store.settings.balanceCurrency)").font(.subheadline) }.frame(maxWidth: .infinity, alignment: .leading).padding(24).background(income - expense < 0 ? FinanceStyle.expenseFill : FinanceStyle.incomeFill).foregroundColor(income - expense < 0 ? FinanceStyle.expenseText : FinanceStyle.incomeText).clipShape(RoundedRectangle(cornerRadius: 20))
                        HStack { stat("Príjmy", income, "arrow.down", isIncome: true); stat("Výdavky", expense, "arrow.up", isIncome: false) }
                        Text("Posledné záznamy").font(.headline)
                        if monthly.isEmpty { ContentEmpty(text: "Za tento mesiac ešte nemáte záznamy.") }
                        ForEach(Array(monthly.prefix(5))) { entry in NavigationLink { EntryDetail(id: entry.id) } label: { EntryRow(entry: entry).padding().background(Color(.secondarySystemGroupedBackground)).clipShape(RoundedRectangle(cornerRadius: 14)) }.foregroundColor(.primary) }
                    }.padding(20)
                }.background(Color(.systemGroupedBackground)).navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .navigationBarTrailing) { addMenu } }
            }.tabItem { Label("Prehľad", systemImage: "square.grid.2x2") }
            NavigationStack {
                List {
                    Section { monthControl; Picker("Typ", selection: $recordType) { Text("Všetky").tag("all"); Text("Výdavky").tag("expense"); Text("Príjmy").tag("income") }.pickerStyle(.segmented) }
                    let filtered = monthly.filter { (recordType == "all" || $0.type == recordType) && (search.isEmpty || ($0.category + " " + $0.store + " " + $0.note + " " + $0.items.map(\.name).joined(separator: " ")).localizedCaseInsensitiveContains(search)) }
                    if filtered.isEmpty { ContentEmpty(text: "Žiadne záznamy pre tento výber.") }
                    ForEach(filtered) { entry in NavigationLink { EntryDetail(id: entry.id) } label: { EntryRow(entry: entry) } }
                }.navigationTitle("História").searchable(text: $search, prompt: "Obchod, tovar, poznámka")
                    .toolbar { ToolbarItem(placement: .navigationBarTrailing) { addMenu } }
            }.tabItem { Label("História", systemImage: "clock") }
            NavigationStack { CategoriesView() }.tabItem { Label("Kategórie", systemImage: "folder") }
            NavigationStack { BackupView() }.tabItem { Label("Záloha", systemImage: "externaldrive") }
        }
        .onAppear {
            #if DEBUG
            if !testLaunchHandled && ProcessInfo.processInfo.arguments.contains("--ui-testing") && ProcessInfo.processInfo.arguments.contains("--ui-test-receipt") {
                testLaunchHandled = true
                let sample = Entry(amount: 250, date: Day.string(Date()), category: "Potraviny", store: "Kaufland", receiptText: "Testovací bloček")
                route = .entry(EditDraft(entry: sample, scanned: true))
            }
            #endif
        }
        .sheet(item: $route, onDismiss: {
            if let next = pendingRepeat { pendingRepeat = nil; route = .entry(next) }
        }) { destination in
            switch destination {
            case .entry(let draft): EntryEditor(draft).environmentObject(store)
            case .settings: SettingsView().environmentObject(store)
            case .repeatPicker: RepeatPicker { entry in
                pendingRepeat = EditDraft(entry: entry.repeated(on: Day.string(Date())), repeated: true)
                route = nil
            }.environmentObject(store)
            }
        }
        .photosPicker(isPresented: $photoPicker, selection: $photo, matching: .images)
        .fullScreenCover(isPresented: $camera, onDismiss: { if let data = captured { captured = nil; recognize(data) } }) { CameraCapture { data in captured = data; camera = false }.ignoresSafeArea() }
        .onChange(of: photo) { value in
            guard let value = value else { return }
            startScan(photo: value)
        }
        .onChange(of: photoPicker) { visible in
            if !visible, let draft = pendingScan { pendingScan = nil; route = .entry(draft) }
        }
        .overlay {
            if scanning {
                ZStack {
                    Color.black.opacity(0.25).ignoresSafeArea()
                    VStack(spacing: 20) {
                        ProgressView(scanStatus)
                        Button("Zrušiť") { scanID = nil; scanTask?.cancel(); scanTask = nil; scanning = false; photo = nil; pendingScan = nil }
                            .accessibilityIdentifier("scan.cancel")
                    }.padding(28).background(.regularMaterial).clipShape(RoundedRectangle(cornerRadius: 16))
                }
            }
        }
        .alert("Hotovo", isPresented: Binding(get: { store.message != nil }, set: { if !$0 { store.message = nil } })) { Button("OK") { store.message = nil } } message: { Text(store.message ?? "") }
    }
    private var addMenu: some View {
        Menu {
            Button { add() } label: { Label("Pridať záznam", systemImage: "square.and.pencil") }.accessibilityIdentifier("menu.add")
            Button { requestCamera() } label: { Label("Odfotiť bloček", systemImage: "camera") }
                .disabled(!UIImagePickerController.isSourceTypeAvailable(.camera))
            Button { photo = nil; photoPicker = true } label: { Label("Dodať bloček", systemImage: "photo") }.accessibilityIdentifier("menu.photo")
            Divider()
            Button { route = .repeatPicker } label: { Label("Zopakovať", systemImage: "arrow.clockwise") }.accessibilityIdentifier("menu.repeat").disabled(store.records.isEmpty)
            Button { route = .settings } label: { Label("Nastavenia", systemImage: "gearshape") }.accessibilityIdentifier("menu.settings")
        } label: {
            Image(systemName: "plus").font(.title3.weight(.semibold))
                .frame(minWidth: 44, minHeight: 44)
        }
        .accessibilityIdentifier("main.addMenu")
        .accessibilityLabel("Pridať")
        .accessibilityHint("Záznam, fotografia bločku alebo výber z galérie")
        .disabled(scanning)
    }
    private var monthControl: some View {
        HStack {
            Button { moveMonth(-1) } label: { Image(systemName: "chevron.left") }.accessibilityLabel("Predchádzajúci mesiac")
            Spacer(); Text(month.formatted(.dateTime.month(.wide).year().locale(Locale(identifier: "sk_SK")))).font(.headline); Spacer()
            Button { moveMonth(1) } label: { Image(systemName: "chevron.right") }.accessibilityLabel("Nasledujúci mesiac")
        }.buttonStyle(.borderless).padding(.vertical, 8)
    }
    private func moveMonth(_ n: Int) { if let d = Calendar.current.date(byAdding: .month, value: n, to: month) { month = d } }
    private func stat(_ label: String, _ value: Int, _ icon: String, isIncome: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) { Label(label, systemImage: icon).font(.subheadline.weight(.semibold)); Text(Money.format(value, currency: store.settings.balanceCurrency)).font(.title3.bold()).minimumScaleFactor(0.5) }.frame(maxWidth: .infinity, alignment: .leading).padding(18).background(FinanceStyle.fill(income: isIncome)).foregroundColor(FinanceStyle.text(income: isIncome)).clipShape(RoundedRectangle(cornerRadius: 16))
    }
    private func add() { route = .entry(EditDraft(entry: Entry(amount: 0, date: Day.string(Date()), category: "Potraviny", currency: store.settings.defaultCurrency, unitsPerEUR: store.rateText(for: store.settings.defaultCurrency)))) }
    private func requestCamera() {
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else { store.message = "Kamera nie je dostupná. V simulátore použite Dodať bloček."; return }
        AVCaptureDevice.requestAccess(for: .video) { allowed in DispatchQueue.main.async { if allowed { camera = true } else { store.message = "Povoľte kameru pre Hotovo v Nastaveniach iPhonu." } } }
    }
    private func receiptCurrency(_ text: String) -> String {
        let upper = ReceiptParser.folded(text)
        if upper.range(of: "\\b(CZK|KC)\\b", options: .regularExpression) != nil { return "CZK" }
        if upper.range(of: "\\bUSD\\b", options: .regularExpression) != nil { return "USD" }
        if upper.contains("EUR") || upper.contains("€") { return "EUR" }
        return store.settings.defaultCurrency
    }
    private func recognize(_ data: Data) { startScan(data: data) }
    private func startScan(data: Data? = nil, photo selectedPhoto: PhotosPickerItem? = nil) {
        guard !scanning else { return }
        let token = UUID(); scanID = token; scanning = true; scanStatus = selectedPhoto == nil ? "Rozpoznávam bloček…" : "Načítavam fotografiu…"
        scanTask = Task { @MainActor in
            do {
                let imageData: Data
                if let selected = selectedPhoto {
                    guard let loaded = try await selected.loadTransferable(type: Data.self) else { throw HotovoError.unreadableImage }
                    imageData = loaded
                } else if let data = data { imageData = data }
                else { throw HotovoError.unreadableImage }
                guard !Task.isCancelled, scanID == token else { return }
                scanStatus = "Rozpoznávam bloček…"
                let draft = try await ReceiptScanner.scan(imageData)
                guard !Task.isCancelled, scanID == token else { return }
                let food = draft.store.isEmpty || foodStores.contains(draft.store)
                let currency = receiptCurrency(draft.text)
                let entry = Entry(amount: draft.amount ?? 0, date: draft.date ?? Day.string(Date()), category: food ? "Potraviny" : "Nákupy", store: food ? draft.store : "", note: food ? "" : draft.store, items: draft.items, receiptText: draft.text, currency: currency, unitsPerEUR: store.rateText(for: currency))
                let edit = EditDraft(entry: entry, scanned: true, missingDate: draft.date == nil)
                scanning = false; scanID = nil; photo = nil; scanTask = nil
                if photoPicker { pendingScan = edit } else { route = .entry(edit) }
            } catch {
                guard scanID == token else { return }
                scanning = false; scanID = nil; scanTask = nil; photo = nil; store.message = error.localizedDescription
            }
        }
    }
}
struct ContentEmpty: View { var text: String; var body: some View { VStack(spacing: 12) { Image(systemName: "tray").font(.title); Text(text).multilineTextAlignment(.center) }.foregroundColor(FinanceStyle.muted).frame(maxWidth: .infinity).padding(24) } }
struct EntryRow: View {
    @EnvironmentObject private var store: FinanceStore
    var entry: Entry
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: entry.type == "income" ? "arrow.down.circle.fill" : "bag.fill").foregroundColor(FinanceStyle.text(income: entry.type == "income")).padding(8).background(FinanceStyle.fill(income: entry.type == "income")).clipShape(Circle())
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.store.isEmpty ? (entry.note.isEmpty ? entry.category : entry.note) : entry.store).font(.headline)
                Text(entry.category + " · " + Day.display(entry.date)).font(.subheadline).foregroundColor(FinanceStyle.muted)
                if !entry.items.isEmpty { Text("Položky: \(entry.items.count)").font(.subheadline).foregroundColor(FinanceStyle.muted) }
            }
            Spacer(); VStack(alignment: .trailing, spacing: 4) { MoneyBadge(cents: entry.amount, income: entry.type == "income", signed: true, currency: entry.currency); if entry.currency != store.settings.balanceCurrency { Text("≈ " + Money.format(entry.converted(to: store.settings), currency: store.settings.balanceCurrency)).font(.caption).foregroundColor(FinanceStyle.muted) } }
        }.padding(.vertical, 4)
    }
}
struct EntryDetail: View {
    @EnvironmentObject private var store: FinanceStore
    @Environment(\.dismiss) private var dismiss
    let id: String
    @State private var editor: EditDraft?
    @State private var deleting = false
    @State private var actionError: String?
    var body: some View {
        Group {
            if let entry = store.records.first(where: { $0.id == id }) {
                List {
                    Section(entry.type == "income" ? "Celkový príjem" : "Celková suma bločku") {
                        MoneyBadge(cents: entry.amount, income: entry.type == "income", currency: entry.currency).font(.title.bold())
                        if entry.currency != "EUR" { Text("Uložený kurz: 1 EUR = \(entry.unitsPerEUR) \(entry.currency)").font(.subheadline) }
                        if entry.currency != store.settings.balanceCurrency { LabeledContent("V mene prehľadu", value: "≈ " + Money.format(entry.converted(to: store.settings), currency: store.settings.balanceCurrency)) }
                    }
                    Section("Nákup") {
                        LabeledContent("Dátum", value: entry.date)
                        LabeledContent("Kategória", value: entry.category)
                        if !entry.store.isEmpty { LabeledContent("Podkategória – obchod", value: entry.store) }
                        if !entry.note.isEmpty { Text(entry.note) }
                    }
                    Section("Tovary") {
                        if !entry.items.isEmpty { LabeledContent("Súčet položiek", value: Money.format(entry.items.reduce(0) { $0 + $1.totalCents }, currency: entry.currency)).fontWeight(.semibold) }
                        if entry.items.isEmpty { Text("Táto staršia alebo ručná položka nemá zoznam tovarov.").foregroundColor(FinanceStyle.muted) }
                        ForEach(entry.items) { ItemRow(item: $0, currency: entry.currency) }
                    }
                    if !entry.receiptText.isEmpty { Section { DisclosureGroup("Text bločku") { Text(entry.receiptText).font(.caption.monospaced()).textSelection(.enabled) } } }
                    Button("Odstrániť záznam", role: .destructive) { deleting = true }.disabled(store.isWriting).accessibilityIdentifier("detail.delete")
                }.toolbar { Button("Upraviť") { editor = EditDraft(entry: entry) }.disabled(store.isWriting).accessibilityIdentifier("detail.edit") }
            } else { ContentEmpty(text: "Záznam už nie je dostupný.") }
        }.navigationTitle("Detail záznamu").navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editor) { EntryEditor($0).environmentObject(store) }
        .alert("Operácia zlyhala", isPresented: Binding(get: { actionError != nil }, set: { if !$0 { actionError = nil } })) { Button("OK") { actionError = nil } } message: { Text(actionError ?? "") }
        .confirmationDialog("Odstrániť tento záznam?", isPresented: $deleting, titleVisibility: .visible) { Button("Odstrániť", role: .destructive) { Task { @MainActor in do { try await store.delete(id); dismiss() } catch { actionError = error.localizedDescription } } } }
    }
}

struct SettingsView: View {
    @EnvironmentObject private var store: FinanceStore
    @Environment(\.dismiss) private var dismiss
    @State private var draft = AppSettings()
    @State private var loaded = false
    @State private var error = ""
    @State private var showError = false
    @State private var saving = false
    var body: some View {
        NavigationStack {
            Form {
                Section("Meny") {
                    Picker("Predvolená mena", selection: $draft.defaultCurrency) { ForEach(Currency.codes, id: \.self) { Text(Currency.title($0)).tag($0) } }.accessibilityIdentifier("settings.defaultCurrency")
                    Picker("Mena prehľadu", selection: $draft.balanceCurrency) { ForEach(Currency.codes, id: \.self) { Text(Currency.title($0)).tag($0) } }
                }
                Section("Ručné kurzy voči EUR") {
                    HStack { Text("1 EUR ="); TextField("Zadajte kurz", text: $draft.usdPerEUR).accessibilityIdentifier("settings.usd").keyboardType(.decimalPad); Text("USD") }
                    HStack { Text("1 EUR ="); TextField("Zadajte kurz", text: $draft.czkPerEUR).accessibilityIdentifier("settings.czk").keyboardType(.decimalPad); Text("CZK") }
                    Text("Príklad zápisu: 1 EUR = 25 CZK. Nie je to aktuálny kurz. Zadajte vlastný overený kurz. Internet ani automatické kurzy sa nepoužívajú.").font(.footnote)
                }
                Section("Ako sa počíta prehľad") {
                    Text("Každý záznam si uchová pôvodnú sumu, menu a vlastný kurz k EUR platný pre dátum operácie. Staré záznamy sú v EUR.")
                    Text("Pri prehľade v EUR sa použije uložený kurz každej operácie. Pri prehľade v USD alebo CZK sa navyše použije ručný kurz z týchto nastavení. Jeho zmena preto zmení zobrazené prepočty, nie pôvodné nákupy.")
                    Text("Uložený kurz sa pri nových operáciách použije automaticky. V jednotlivom zázname ho môžete upraviť bez ďalšieho potvrdenia. Zmena nastavení neprepíše uložené kurzy starých záznamov.")
                }.font(.subheadline)

            }.navigationTitle("Nastavenia").navigationBarTitleDisplayMode(.inline)
            .onAppear { if !loaded { draft = store.settings; loaded = true } }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Zrušiť") { dismiss() }.disabled(saving).accessibilityIdentifier("settings.cancel") }
                ToolbarItem(placement: .confirmationAction) { Button(saving ? "Ukladám…" : "Uložiť") {
                    guard draft.valid else { error = "Vyplňte kurz pre predvolenú menu aj menu prehľadu. Kurz musí byť od 0,000001 do 1000, najviac 6 desatinných miest. Nepoužité kurzy môžu zostať prázdne."; showError = true; return }
                    guard !saving else { return }; saving = true
                    Task { @MainActor in
                        do { try await store.updateSettings(draft); saving = false; dismiss() }
                        catch let failure { saving = false; self.error = failure.localizedDescription; showError = true }
                    }
                }.disabled(saving || store.isWriting).accessibilityIdentifier("settings.save") }
            }
            .interactiveDismissDisabled(saving)
            .alert("Nastavenia sa neuložili", isPresented: $showError) { Button("OK", role: .cancel) {} } message: { Text(error) }
            .toolbar { ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("Hotovo") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) } } }
        }
    }
}
struct RepeatPicker: View {
    @EnvironmentObject private var store: FinanceStore
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    let selected: (Entry) -> Void
    var body: some View {
        NavigationStack {
            List {
                Section { Text("Vyberte záznam. Otvorí sa kópia s dnešným dátumom; pred uložením skontrolujte sumu a tovary; uložený kurz sa použije automaticky. Pôvodný záznam sa nezmení.").font(.footnote) }
                ForEach(store.records.filter { search.isEmpty || ($0.store + " " + $0.note + " " + $0.category).localizedCaseInsensitiveContains(search) }.sorted { $0.date > $1.date }) { entry in
                    Button { selected(entry) } label: { EntryRow(entry: entry).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()) }.buttonStyle(.borderless).foregroundColor(.primary).accessibilityIdentifier("repeat.entry.\(entry.id)")
                }
            }.navigationTitle("Zopakovať").searchable(text: $search, prompt: "Vyhľadať záznam")
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Zrušiť") { dismiss() } } }
        }
    }
}
