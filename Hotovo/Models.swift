import Foundation

let expenseCategories = ["Potraviny", "Bývanie", "Doprava", "Zdravie", "Voľný čas", "Nákupy", "Ostatné"]
let incomeCategories = ["Výplata", "Podnikanie", "Dar", "Ostatné"]
let foodStores = ["Kaufland", "Lidl", "Tesco", "Billa", "COOP", "Terno", "Kraj", "Iný obchod"]

struct ReceiptItem: Identifiable, Codable, Equatable {
    var id = UUID().uuidString
    var name: String
    var quantity: String = "1"
    var unit: String = "ks"
    var unitPriceCents: Int? = nil
    var totalCents: Int
}

struct Entry: Identifiable, Codable, Equatable {
    var id = UUID().uuidString
    var type: String = "expense"
    var amount: Int
    var date: String
    var category: String
    var store: String = ""
    var note: String = ""
    var items: [ReceiptItem] = []
    var receiptText: String = ""
    var currency: String = "EUR"
    var unitsPerEUR: String = "1"

    enum CodingKeys: String, CodingKey { case id, type, amount, date, category, store, note, items, receiptText, currency, unitsPerEUR }
    init(id: String = UUID().uuidString, type: String = "expense", amount: Int, date: String, category: String, store: String = "", note: String = "", items: [ReceiptItem] = [], receiptText: String = "", currency: String = "EUR", unitsPerEUR: String = "1") {
        self.id = id; self.type = type; self.amount = amount; self.date = date; self.category = category; self.store = store; self.note = note; self.items = items; self.receiptText = receiptText; self.currency = currency; self.unitsPerEUR = currency == "EUR" ? "1" : unitsPerEUR
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        type = try c.decode(String.self, forKey: .type)
        amount = try c.decode(Int.self, forKey: .amount)
        date = try c.decode(String.self, forKey: .date)
        category = try c.decode(String.self, forKey: .category)
        store = try c.decodeIfPresent(String.self, forKey: .store) ?? ""
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        items = try c.decodeIfPresent([ReceiptItem].self, forKey: .items) ?? []
        receiptText = try c.decodeIfPresent(String.self, forKey: .receiptText) ?? ""
        currency = try c.decodeIfPresent(String.self, forKey: .currency) ?? "EUR"
        unitsPerEUR = try c.decodeIfPresent(String.self, forKey: .unitsPerEUR) ?? (currency == "EUR" ? "1" : "")
        if store.isEmpty, category == "Potraviny", let known = ReceiptParser.store(in: note) { store = known }
    }
    var valid: Bool {
        let allowed = type == "expense" ? expenseCategories : incomeCategories
        guard amount > 0, amount <= 99_999_999_999, Currency.codes.contains(currency), let fx = FX.rate(unitsPerEUR), (currency != "EUR" || fx == 1), FX.convert(amount, fromRate: fx, toRate: 1) <= 99_999_999_999, ["expense", "income"].contains(type),
              allowed.contains(category), Day.date(date) != nil, !id.isEmpty, id.count <= 100,
              store.count <= 120, note.count <= 1000, receiptText.count <= 100_000,
              items.count <= 1000, Set(items.map(\.id)).count == items.count else { return false }
        return items.allSatisfy { item in
            guard !item.id.isEmpty, item.id.count <= 100, !item.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  item.name.count <= 200, item.quantity.count <= 30,
                  let quantity = Double(item.quantity.replacingOccurrences(of: ",", with: ".")), quantity.isFinite, quantity > 0,
                  ["ks", "kg", "g", "l"].contains(item.unit), item.totalCents >= -99_999_999_999,
                  item.totalCents <= 99_999_999_999 else { return false }
            return item.unitPriceCents.map { $0 >= 0 && $0 <= 99_999_999_999 } ?? true
        }
    }
}

struct Backup: Codable {
    var app = "hotovo"
    var version = 3
    var settings: AppSettings? = nil
    var records: [Entry]
    func validated() throws -> [Entry] {
        guard app == "hotovo", [1, 2, 3].contains(version), (settings?.valid ?? true), records.count <= 50_000, records.allSatisfy(\.valid), Set(records.map(\.id)).count == records.count else { throw HotovoError.invalidBackup }
        return records
    }
}
enum HotovoError: LocalizedError {
    case invalidBackup, unreadableImage, noText
    var errorDescription: String? {
        switch self {
        case .invalidBackup: return "Neplatná záloha Hotovo. Aktuálne údaje zostali zachované."
        case .unreadableImage: return "Fotografiu sa nepodarilo načítať."
        case .noText: return "Text sa nenašiel. Skúste ostrú fotografiu celého bločku."
        }
    }
}
enum Money {
    private static let unsignedPattern = try! NSRegularExpression(pattern: "^[0-9]{1,9}(\\.[0-9]{1,2})?$")
    private static let signedPattern = try! NSRegularExpression(pattern: "^-?[0-9]{1,9}(\\.[0-9]{1,2})?$")
    private static let formatLock = NSLock()
    private static var formatters: [String: NumberFormatter] = [:]
    static func parse(_ value: String, signed: Bool = false) -> Int? {
        let s = value.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\u{00a0}", with: "").replacingOccurrences(of: " ", with: "").replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: "−", with: "-")
        let pattern = signed ? signedPattern : unsignedPattern
        guard pattern.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil else { return nil }
        let parts = s.split(separator: ".", omittingEmptySubsequences: false)
        guard let whole = Int(parts[0]) else { return nil }
        let fraction = parts.count == 2 ? Int(String(parts[1]).padding(toLength: 2, withPad: "0", startingAt: 0)) ?? 0 : 0
        return whole * 100 + (s.hasPrefix("-") ? -fraction : fraction)
    }
    static func input(_ cents: Int) -> String { String(format: "%.2f", Double(cents) / 100).replacingOccurrences(of: ".", with: ",") }
    static func format(_ cents: Int, currency: String = "EUR") -> String {
        formatLock.lock(); defer { formatLock.unlock() }
        let f: NumberFormatter
        if let cached = formatters[currency] { f = cached } else {
            f = NumberFormatter(); f.locale = Locale(identifier: "sk_SK"); f.numberStyle = .currency; f.currencyCode = currency
            f.minimumFractionDigits = 2; f.maximumFractionDigits = 2; formatters[currency] = f
        }
        return f.string(from: NSDecimalNumber(decimal: Decimal(cents) / 100)) ?? "—"
    }
}
enum Day {
    private static let lock = NSLock()
    private static let cached: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.calendar = Calendar(identifier: .gregorian); f.timeZone = .autoupdatingCurrent; f.dateFormat = "yyyy-MM-dd"; f.isLenient = false; return f
    }()
    static func string(_ date: Date) -> String { lock.lock(); defer { lock.unlock() }; return cached.string(from: date) }
    static func date(_ value: String) -> Date? {
        lock.lock(); defer { lock.unlock() }
        guard let d = cached.date(from: value), cached.string(from: d) == value else { return nil }; return d
    }
    static func display(_ value: String) -> String {
        let p = value.split(separator: "-")
        return p.count == 3 ? "\(p[2]).\(p[1]).\(p[0])" : value
    }
}


enum Currency {
    static let codes = ["EUR", "USD", "CZK"]
    static func title(_ code: String) -> String {
        switch code { case "USD": return "USD – Americký dolár"; case "CZK": return "CZK – Česká koruna"; default: return "EUR – Euro" }
    }
}
enum FX {
    private static let pattern = try! NSRegularExpression(pattern: "^[0-9]{1,4}(\\.[0-9]{1,6})?$")
    // Direction is always explicit: 1 EUR = X units of the original currency.
    static func rate(_ text: String) -> Decimal? {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        guard pattern.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil,
              let d = Decimal(string: s, locale: Locale(identifier: "en_US_POSIX")), d >= Decimal(string: "0.000001")!, d <= 1000 else { return nil }
        return d
    }
    static func convert(_ cents: Int, fromRate: Decimal, toRate: Decimal) -> Int {
        var value = Decimal(cents) / fromRate * toRate
        var rounded = Decimal()
        NSDecimalRound(&rounded, &value, 0, .plain)
        return NSDecimalNumber(decimal: rounded).intValue
    }
}
struct AppSettings: Codable, Equatable {
    var defaultCurrency = "EUR"
    var balanceCurrency = "EUR"
    var usdPerEUR = ""
    var czkPerEUR = ""
    func rateText(_ code: String) -> String { code == "EUR" ? "1" : (code == "USD" ? usdPerEUR : czkPerEUR) }
    var valid: Bool {
        Currency.codes.contains(defaultCurrency) && Currency.codes.contains(balanceCurrency)
        && (usdPerEUR.isEmpty || FX.rate(usdPerEUR) != nil) && (czkPerEUR.isEmpty || FX.rate(czkPerEUR) != nil)
        && FX.rate(rateText(balanceCurrency)) != nil
        && FX.rate(rateText(defaultCurrency)) != nil
    }
}
extension Entry {
    func converted(to settings: AppSettings) -> Int {
        // Called only for validated records/settings. Source rates are immutable until the record is edited.
        FX.convert(amount, fromRate: FX.rate(unitsPerEUR)!, toRate: FX.rate(settings.rateText(settings.balanceCurrency))!)
    }
    func repeated(on date: String) -> Entry {
        var copy = self
        copy.id = UUID().uuidString; copy.date = date; copy.receiptText = ""
        copy.items = items.map { item in var new = item; new.id = UUID().uuidString; return new }
        return copy
    }
}


struct ActionFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}
// Pure preparation logic shared by the save button and regression tests.
// A valid stored/manual rate is sufficient; there is no confirmation flag.
enum EntryPreparation {
    static func prepare(_ original: Entry, amountText: String, date: Date, dateConfirmed: Bool, rateText: String, otherStoreName: String = "") throws -> Entry {
        guard let cents = Money.parse(amountText), cents > 0 else { throw ActionFailure(message: "Zadajte kladnú sumu s najviac dvoma desatinnými miestami.") }
        guard let rate = FX.rate(original.currency == "EUR" ? "1" : rateText) else { throw ActionFailure(message: "Chýba platný kurz. Zadajte ho do poľa 1 EUR = … alebo ho uložte v Nastaveniach. Potvrdenie kurzu nie je potrebné.") }
        guard FX.convert(cents, fromRate: rate, toRate: 1) <= 99_999_999_999 else { throw ActionFailure(message: "Suma po prepočte je príliš vysoká. Skontrolujte sumu a kurz.") }
        guard dateConfirmed else { throw ActionFailure(message: "Na bločku sa nenašiel dátum. Vyberte dátum alebo pri poli Dátum stlačte Použiť tento dátum.") }
        var entry = original; entry.amount = cents; entry.date = Day.string(date)
        entry.unitsPerEUR = entry.currency == "EUR" ? "1" : rateText.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        if entry.type == "expense" && entry.category == "Potraviny" {
            if entry.store == "Iný obchod", !otherStoreName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { entry.store = otherStoreName }
            entry.store = entry.store.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !entry.store.isEmpty else { throw ActionFailure(message: "Vyberte obchod v poli Obchody. Ak obchod nepoznáte, vyberte Iný obchod.") }
            if let known = foodStores.first(where: { $0.caseInsensitiveCompare(entry.store) == .orderedSame }) { entry.store = known }
        } else { entry.store = "" }
        if entry.type == "income" { entry.items = []; entry.receiptText = "" }
        for (index, item) in entry.items.enumerated() {
            let single = Entry(amount: 1, date: entry.date, category: "Ostatné", items: [item])
            guard single.valid else { throw ActionFailure(message: "Tovar č. \(index + 1) (\(item.name.prefix(40))) má neplatný názov, množstvo, jednotku alebo cenu. Otvorte ho a opravte, prípadne odstráňte.") }
        }
        guard entry.valid else { throw ActionFailure(message: "Záznam obsahuje neplatné údaje. Skontrolujte kategóriu a dĺžku názvu obchodu/poznámky (najviac 120/1000 znakov).") }
        return entry
    }
}

struct ExpensePart: Identifiable, Equatable {
    var category: String
    var cents: Int
    var id: String { category }
}
enum ExpenseBreakdown {
    // Convert each entry using exactly the same rules as the balance before summing.
    static func make(_ records: [Entry], settings: AppSettings) -> [ExpensePart] {
        var sums: [String: Int] = [:]
        for entry in records where entry.type == "expense" {
            sums[entry.category, default: 0] += entry.converted(to: settings)
        }
        return expenseCategories.compactMap { category in
            let cents = sums[category, default: 0]
            return cents > 0 ? ExpensePart(category: category, cents: cents) : nil
        }
    }
}

enum StatisticsPeriod: String, CaseIterable, Identifiable {
    case week, month, year
    var id: String { rawValue }
    var title: String { switch self { case .week: return "Týždeň"; case .month: return "Mesiac"; case .year: return "Rok" } }
    var component: Calendar.Component { switch self { case .week: return .weekOfYear; case .month: return .month; case .year: return .year } }
}
struct SpendingBucket: Identifiable, Equatable {
    var date: Date
    var cents: Int
    var id: Date { date }
}
enum SpendingStatistics {
    static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian); c.timeZone = .autoupdatingCurrent; c.firstWeekday = 2; c.minimumDaysInFirstWeek = 4; return c
    }
    static func interval(_ period: StatisticsPeriod, around date: Date) -> DateInterval {
        calendar.dateInterval(of: period.component, for: date)!
    }
    static func move(_ date: Date, period: StatisticsPeriod, by step: Int) -> Date {
        calendar.date(byAdding: period.component, value: step, to: interval(period, around: date).start)!
    }
    static func records(_ records: [Entry], interval: DateInterval) -> [Entry] {
        let start = Day.string(interval.start), end = Day.string(interval.end)
        return records.filter { $0.type == "expense" && $0.date >= start && $0.date < end }
    }
    static func buckets(_ records: [Entry], settings: AppSettings, period: StatisticsPeriod, around date: Date) -> [SpendingBucket] {
        let range = interval(period, around: date)
        let selected = self.records(records, interval: range)
        var amounts: [String: Int] = [:]
        for entry in selected {
            let key = period == .year ? String(entry.date.prefix(7)) : entry.date
            amounts[key, default: 0] += entry.converted(to: settings)
        }
        var result: [SpendingBucket] = []
        var cursor = range.start
        let component: Calendar.Component = period == .year ? .month : .day
        while cursor < range.end {
            let dateKey = Day.string(cursor)
            let key = period == .year ? String(dateKey.prefix(7)) : dateKey
            result.append(SpendingBucket(date: cursor, cents: amounts[key, default: 0]))
            guard let next = calendar.date(byAdding: component, value: 1, to: cursor), next > cursor else { break }
            cursor = next
        }
        return result
    }
    static func label(_ period: StatisticsPeriod, around date: Date) -> String {
        let range = interval(period, around: date)
        switch period {
        case .week:
            let last = calendar.date(byAdding: .day, value: -1, to: range.end)!
            return Day.display(Day.string(range.start)) + " – " + Day.display(Day.string(last))
        case .month: return range.start.formatted(.dateTime.month(.wide).year().locale(Locale(identifier: "sk_SK")))
        case .year: return String(calendar.component(.year, from: range.start))
        }
    }
}
