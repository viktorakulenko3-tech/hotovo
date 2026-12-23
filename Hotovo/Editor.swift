import SwiftUI

struct EditDraft: Identifiable { let id = UUID(); var entry: Entry; var scanned = false; var missingDate = false; var repeated = false }
struct EntryEditor: View {
    @EnvironmentObject private var store: FinanceStore
    @Environment(\.dismiss) private var dismiss
    @State private var entry: Entry
    @State private var amount: String
    @State private var date: Date
    @State private var dateConfirmed: Bool
    @State private var itemDraft: ReceiptItem?
    @State private var validation = ""
    @State private var otherStoreName = ""
    @State private var rateText: String
    @State private var saving = false
    @State private var showError = false
    private var storeOptions: [String] {
        Array(Set(foodStores + store.records.filter { $0.category == "Potraviny" }.map(\.store) + [entry.store])).filter { !$0.isEmpty }.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }
    private let scanned: Bool
    private var showsReceiptItems: Bool { scanned || !entry.items.isEmpty || !entry.receiptText.isEmpty }
    init(_ draft: EditDraft) {
        _entry = State(initialValue: draft.entry); _amount = State(initialValue: draft.entry.amount > 0 ? Money.input(draft.entry.amount) : "")
        _date = State(initialValue: Day.date(draft.entry.date) ?? Date()); _dateConfirmed = State(initialValue: !draft.missingDate); scanned = draft.scanned
        _rateText = State(initialValue: draft.entry.unitsPerEUR)
    }
    var body: some View {
        NavigationStack {
            Form {
                Section(entry.type == "income" ? "Celkový príjem" : "Celková suma bločku") {
                    HStack(alignment: .firstTextBaseline) {
                        TextField("0,00", text: $amount).accessibilityIdentifier("entry.amount").keyboardType(.decimalPad).font(.largeTitle.bold()).monospacedDigit()
                            .accessibilityLabel("Celková suma v zvolenej mene")
                        Text(entry.currency).font(.title2.bold())
                    }
                    .foregroundColor(FinanceStyle.text(income: entry.type == "income"))
                    .padding(.vertical, 8)
                    .listRowBackground(FinanceStyle.fill(income: entry.type == "income"))
                }
                Section("Mena a ručný kurz") {
                    Picker("Mena", selection: $entry.currency) { ForEach(Currency.codes, id: \.self) { Text(Currency.title($0)).tag($0) } }.pickerStyle(.menu).accessibilityIdentifier("entry.currency")
                    if entry.currency != "EUR" {
                        HStack { Text("1 EUR ="); TextField("Kurz", text: $rateText).accessibilityIdentifier("entry.rate").keyboardType(.decimalPad); Text(entry.currency) }
                        Text("Kurz z Nastavení sa použije automaticky, bez ďalšieho potvrdenia. V tomto zázname ho môžete upraviť. Napr. 1 EUR = 25 CZK.").font(.footnote)
                    }
                    if let cents = Money.parse(amount), let rate = FX.rate(entry.currency == "EUR" ? "1" : rateText) {
                        LabeledContent("Ekvivalent v EUR", value: Money.format(FX.convert(cents, fromRate: rate, toRate: 1)))
                    }
                }
                if scanned { Section { Label("Skontrolujte všetky údaje aj jednotlivé položky. OCR sa môže mýliť. Nič sa neuloží bez vášho potvrdenia.", systemImage: "checkmark.shield").font(.footnote) } }
                Section("Záznam") {
                    Picker("Typ", selection: $entry.type) { Text("Výdavok").tag("expense"); Text("Príjem").tag("income") }.pickerStyle(.segmented).tint(FinanceStyle.text(income: entry.type == "income"))
                    DatePicker("Dátum", selection: $date, displayedComponents: .date)
                    if !dateConfirmed { Button("Použiť tento dátum") { dateConfirmed = true }.accessibilityIdentifier("entry.confirmDate") }
                    Picker("Kategória", selection: $entry.category) { ForEach(entry.type == "expense" ? expenseCategories : incomeCategories, id: \.self) { Text($0).tag($0) } }.pickerStyle(.menu).accessibilityIdentifier("entry.category")
                    if entry.type == "expense" && entry.category == "Potraviny" {
                        Picker("Obchody", selection: $entry.store) {
                            Text("Vybrať obchod").tag("")
                            ForEach(storeOptions, id: \.self) { Text($0).tag($0) }
                        }.pickerStyle(.menu).accessibilityIdentifier("entry.store")
                        if entry.store == "Iný obchod" {
                            TextField("Názov iného obchodu (nepovinné)", text: $otherStoreName)
                        }
                    }
                    TextField("Poznámka", text: $entry.note)
                }
                if entry.type == "expense" && showsReceiptItems {
                    Section {
                        if !entry.items.isEmpty {
                            LabeledContent("Súčet položiek", value: Money.format(entry.items.reduce(0) { $0 + $1.totalCents }, currency: entry.currency)).fontWeight(.semibold)
                            if let total = Money.parse(amount), total != entry.items.reduce(0, { $0 + $1.totalCents }) {
                                Label("Súčet položiek sa líši od celkovej sumy. Skontrolujte chýbajúce tovary a zľavy. Ukladá sa celková suma uvedená hore.", systemImage: "exclamationmark.triangle").font(.footnote).foregroundColor(.primary)
                            }
                        }
                        ForEach(entry.items) { item in
                            Button { itemDraft = item } label: { ItemRow(item: item, currency: entry.currency).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()) }.buttonStyle(.borderless).foregroundColor(.primary).accessibilityIdentifier("entry.item.\(item.id)")
                        }.onDelete { entry.items.remove(atOffsets: $0) }
                        Button { itemDraft = ReceiptItem(name: "", totalCents: 0) } label: { Label("Pridať tovar alebo zľavu", systemImage: "plus") }.buttonStyle(.borderless).accessibilityIdentifier("entry.addItem")
                        if entry.items.isEmpty && scanned { Text("Tovary sa nepodarilo spoľahlivo nájsť. Pridajte ich ručne alebo upravte fotografiu.").font(.footnote).foregroundColor(FinanceStyle.muted) }
                    } header: { Text("Tovary z nákupu") } footer: { Text("Cena položky je za celý riadok, nie za jeden kus. Potiahnutím doľava položku odstránite. Zľavy majú zápornú sumu.") }
                }
                if !entry.receiptText.isEmpty { Section { DisclosureGroup("Rozpoznaný text bločku") { Text(entry.receiptText).font(.caption.monospaced()).textSelection(.enabled) } } }

            }
            .navigationTitle(scanned ? "Skontrolovať bloček" : "Záznam").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Zrušiť") { dismiss() }.disabled(saving).accessibilityIdentifier("entry.cancel") }
                ToolbarItem(placement: .confirmationAction) { Button(saving ? "Ukladám…" : "Uložiť") { save() }.disabled(saving || store.isWriting).accessibilityIdentifier("entry.save") }
            }
            .onChange(of: entry.currency) { value in rateText = store.rateText(for: value) }
            .onChange(of: date) { _ in dateConfirmed = true }
            .onChange(of: entry.type) { value in
                if !(value == "expense" ? expenseCategories : incomeCategories).contains(entry.category) { entry.category = "Ostatné" }
            }
            .toolbar { ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("Hotovo") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) } } }
            .interactiveDismissDisabled(saving)
            .alert("Záznam sa neuložil", isPresented: $showError) { Button("OK", role: .cancel) {} } message: { Text(validation) }
            .sheet(item: $itemDraft) { item in
                ItemEditor(item, currency: entry.currency) { next in if let i = entry.items.firstIndex(where: { $0.id == next.id }) { entry.items[i] = next } else { entry.items.append(next) } }
            }
        }
    }
    private func save() {
        guard !saving else { return }
        do {
            let prepared = try EntryPreparation.prepare(entry, amountText: amount, date: date, dateConfirmed: dateConfirmed, rateText: rateText, otherStoreName: otherStoreName)
            saving = true
            Task { @MainActor in
                do { try await store.save(prepared); saving = false; dismiss() }
                catch { saving = false; validation = error.localizedDescription; showError = true }
            }
        } catch { validation = error.localizedDescription; showError = true }
    }
}
struct ItemRow: View {
    var item: ReceiptItem
    var currency = "EUR"
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(item.name)
                Text("\(item.quantity) \(item.unit)" + (item.unitPriceCents.map { " × \(Money.format($0, currency: currency))" } ?? "")).font(.subheadline).foregroundColor(FinanceStyle.muted)
            }
            Spacer(); Text(Money.format(item.totalCents, currency: currency)).fontWeight(.semibold).monospacedDigit().foregroundColor(item.totalCents < 0 ? FinanceStyle.incomeText : FinanceStyle.expenseText).padding(.horizontal, 8).padding(.vertical, 4).background(item.totalCents < 0 ? FinanceStyle.incomeFill : FinanceStyle.expenseFill).clipShape(RoundedRectangle(cornerRadius: 6))
        }.padding(.vertical, 3)
    }
}
struct ItemEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var item: ReceiptItem
    @State private var total: String
    @State private var price: String
    @State private var error = ""
    @State private var showError = false
    @State private var submitted = false
    let currency: String
    let completed: (ReceiptItem) -> Void
    init(_ item: ReceiptItem, currency: String = "EUR", completed: @escaping (ReceiptItem) -> Void) { _item = State(initialValue: item); _total = State(initialValue: item.totalCents == 0 ? "" : Money.input(item.totalCents)); _price = State(initialValue: item.unitPriceCents.map(Money.input) ?? ""); self.completed = completed; self.currency = currency }
    var body: some View {
        NavigationStack {
            Form {
                TextField("Názov tovaru alebo zľavy", text: $item.name).accessibilityIdentifier("item.name")
                TextField("Množstvo", text: $item.quantity).keyboardType(.decimalPad)
                Picker("Jednotka", selection: $item.unit) { ForEach(["ks", "kg", "g", "l"], id: \.self) { Text($0).tag($0) } }
                TextField("Jednotková cena (\(currency)), nepovinné", text: $price).keyboardType(.decimalPad)
                TextField("Suma za položku (\(currency))", text: $total).accessibilityIdentifier("item.total").keyboardType(.numbersAndPunctuation)
                Text("Zľavu zadajte ako zápornú sumu, napr. −2,00 (použite bežné mínus -). Suma riadku sa automaticky neprepočítava.").font(.footnote).foregroundColor(FinanceStyle.muted)
                
            }.navigationTitle("Tovar").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Zrušiť") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Hotovo") {
                    guard !item.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let cents = Money.parse(total, signed: true), let quantity = Double(item.quantity.replacingOccurrences(of: ",", with: ".")), quantity.isFinite, quantity > 0 else { error = "Vyplňte názov, kladné množstvo a platnú sumu."; showError = true; return }
                    guard price.isEmpty || (Money.parse(price) != nil) else { error = "Skontrolujte jednotkovú cenu."; showError = true; return }
                    guard !submitted else { return }
                    var candidate = item
                    candidate.name = candidate.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    candidate.totalCents = cents; candidate.unitPriceCents = price.isEmpty ? nil : Money.parse(price)
                    guard Entry(amount: 1, date: Day.string(Date()), category: "Ostatné", items: [candidate]).valid else {
                        error = "Názov môže mať najviac 200 znakov. Skontrolujte množstvo, jednotku a cenu."; showError = true; return
                    }
                    submitted = true; completed(candidate); dismiss()
                }.disabled(submitted).accessibilityIdentifier("item.save") }
            }
            .alert("Tovar sa neuložil", isPresented: $showError) { Button("OK", role: .cancel) {} } message: { Text(error) }
            .toolbar { ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("Hotovo") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) } }
            }
        }
    }
}
