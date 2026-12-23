import Foundation
import WidgetKit

enum WidgetSnapshotBuilder {
    static func make(records: [Entry], settings: AppSettings, at date: Date = Date()) -> WidgetSnapshot {
        var months: [String: WidgetMonth] = [:]
        for entry in records {
            let key = String(entry.date.prefix(7))
            var month = months[key] ?? WidgetMonth(month: key)
            if entry.type == "expense" { month.expenseCents += entry.converted(to: settings); month.expenseCount += 1 }
            else { month.incomeCents += entry.converted(to: settings); month.incomeCount += 1 }
            months[key] = month
        }
        return WidgetSnapshot(currency: settings.balanceCurrency, updatedAt: date, months: months.values.sorted { $0.month < $1.month })
    }
}
extension BackupWriter {
    func publishWidget(_ backup: Backup) {
        #if HOTOVO_WIDGET
        do {
            let snapshot = WidgetSnapshotBuilder.make(records: backup.records, settings: backup.settings ?? AppSettings())
            try WidgetExchange.save(snapshot)
            WidgetCenter.shared.reloadTimelines(ofKind: "HotovoMonthlySummary")
        } catch {
            // Widget failure must never turn a successful transaction into an apparent save failure.
            print("Hotovo widget: shared snapshot is unavailable; verify the App Group configuration.")
        }
        #endif
    }
}
