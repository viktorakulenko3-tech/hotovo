import Foundation

struct WidgetMonth: Codable, Equatable {
    var month: String
    var expenseCents: Int = 0
    var incomeCents: Int = 0
    var expenseCount: Int = 0
    var incomeCount: Int = 0
}
struct WidgetSnapshot: Codable, Equatable {
    var version = 1
    var currency: String
    var updatedAt: Date
    var months: [WidgetMonth]
    static func monthKey(_ date: Date, calendar: Calendar = Calendar(identifier: .gregorian)) -> String {
        let c = calendar.dateComponents([.year, .month], from: date)
        return String(format: "%04d-%02d", c.year ?? 0, c.month ?? 0)
    }
    func month(at date: Date, calendar: Calendar = Calendar(identifier: .gregorian)) -> WidgetMonth {
        let key = Self.monthKey(date, calendar: calendar)
        return months.first { $0.month == key } ?? WidgetMonth(month: key)
    }
    var valid: Bool {
        version == 1 && ["EUR", "USD", "CZK"].contains(currency)
        && Set(months.map(\.month)).count == months.count
        && months.allSatisfy { value in
            let pieces = value.month.split(separator: "-")
            return value.month.count == 7 && pieces.count == 2 && pieces[0].count == 4
                && (Int(pieces[0]).map { $0 > 0 } ?? false)
                && (Int(pieces[1]).map { (1...12).contains($0) } ?? false)
                && value.expenseCents >= 0 && value.incomeCents >= 0 && value.expenseCount >= 0 && value.incomeCount >= 0
        }
    }
}
enum WidgetExchange {
    static var groupID: String {
        Bundle.main.object(forInfoDictionaryKey: "HotovoAppGroup") as? String ?? "group.com.hotovo.personal"
    }
    static var url: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID)?.appendingPathComponent("widget-summary-v1.json")
    }
    static func save(_ snapshot: WidgetSnapshot) throws {
        guard snapshot.valid else { throw CocoaError(.coderInvalidValue) }
        guard let url = url else { throw CocoaError(.fileNoSuchFile) }
        let data = try JSONEncoder().encode(snapshot)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    static func load() -> WidgetSnapshot? {
        guard let url = url, let data = try? Data(contentsOf: url),
              let snapshot = try? JSONDecoder().decode(WidgetSnapshot.self, from: data), snapshot.valid else { return nil }
        return snapshot
    }
}
