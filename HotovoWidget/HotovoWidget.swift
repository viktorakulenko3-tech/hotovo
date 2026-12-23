import SwiftUI
import WidgetKit

private struct SummaryEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
}
private struct SummaryProvider: TimelineProvider {
    func placeholder(in context: Context) -> SummaryEntry {
        SummaryEntry(date: Date(), snapshot: WidgetSnapshot(currency: "EUR", updatedAt: Date(), months: []))
    }
    func getSnapshot(in context: Context, completion: @escaping (SummaryEntry) -> Void) {
        completion(SummaryEntry(date: Date(), snapshot: WidgetExchange.load()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<SummaryEntry>) -> Void) {
        let now = Date(), calendar = Calendar(identifier: .gregorian)
        let snapshot = WidgetExchange.load()
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now.addingTimeInterval(3600)
        // Supply the next month's entry in advance, so old totals are never labelled as a new month.
        let nextMonth = calendar.dateInterval(of: .month, for: now)?.end ?? tomorrow
        let entries = [SummaryEntry(date: now, snapshot: snapshot), SummaryEntry(date: nextMonth, snapshot: snapshot)]
        completion(Timeline(entries: entries, policy: .after(min(tomorrow, nextMonth))))
    }
}
private struct SummaryView: View {
    let entry: SummaryEntry
    @Environment(\.widgetFamily) private var family
    private let expense = Color(red: 0.68, green: 0.08, blue: 0.11)
    private let income = Color(red: 0.17, green: 0.29, blue: 0.04)
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("hotovo", systemImage: "checkmark.seal.fill").font(.headline).foregroundColor(Color(red: 0.06, green: 0.45, blue: 0.16))
                Spacer()
                if family == .systemMedium { Text(entry.date.formatted(.dateTime.month(.wide).year().locale(Locale(identifier: "sk_SK")))).font(.caption).foregroundColor(.secondary) }
            }
            if let snapshot = entry.snapshot {
                let month = snapshot.month(at: entry.date)
                if family == .systemSmall { Text(entry.date.formatted(.dateTime.month(.wide).locale(Locale(identifier: "sk_SK")))).font(.caption).foregroundColor(.secondary) }
                if family == .systemMedium {
                    HStack(spacing: 10) {
                        metric("Výdavky", cents: month.expenseCents, count: month.expenseCount, currency: snapshot.currency, foreground: expense, background: Color(red: 1, green: 0.91, blue: 0.91))
                        metric("Príjmy", cents: month.incomeCents, count: month.incomeCount, currency: snapshot.currency, foreground: income, background: Color(red: 0.79, green: 0.94, blue: 0.56))
                    }
                } else {
                    VStack(spacing: 7) {
                        smallMetric("Výdavky", cents: month.expenseCents, currency: snapshot.currency, foreground: expense, background: Color(red: 1, green: 0.91, blue: 0.91))
                        smallMetric("Príjmy", cents: month.incomeCents, currency: snapshot.currency, foreground: income, background: Color(red: 0.79, green: 0.94, blue: 0.56))
                    }
                }
            } else {
                Spacer(minLength: 0)
                Text("Otvorte Hotovo").font(.headline)
                Text("Načítajte údaje aplikácie. Pre zdieľanie musí byť nastavená App Group.").font(.caption).foregroundColor(.secondary)
                Spacer(minLength: 0)
            }
        }
        .modifier(WidgetBackground())
    }
    private func amount(_ cents: Int, currency: String) -> String {
        let f = NumberFormatter(); f.locale = Locale(identifier: "sk_SK"); f.numberStyle = .currency; f.currencyCode = currency
        return f.string(from: NSDecimalNumber(decimal: Decimal(cents) / 100)) ?? "—"
    }
    private func metric(_ title: String, cents: Int, count: Int, currency: String, foreground: Color, background: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.caption.weight(.semibold))
            Text(amount(cents, currency: currency)).font(.title3.bold()).minimumScaleFactor(0.5).lineLimit(1).privacySensitive()
            Text("Počet: \(count)").font(.caption2).privacySensitive()
        }.frame(maxWidth: .infinity, alignment: .leading).padding(10).foregroundColor(foreground).background(background).clipShape(RoundedRectangle(cornerRadius: 12))
    }
    private func smallMetric(_ title: String, cents: Int, currency: String, foreground: Color, background: Color) -> some View {
        HStack { Text(title).font(.caption2); Spacer(minLength: 3); Text(amount(cents, currency: currency)).font(.caption.bold()).minimumScaleFactor(0.5).lineLimit(1).privacySensitive() }
            .padding(7).foregroundColor(foreground).background(background).clipShape(RoundedRectangle(cornerRadius: 8))
    }
}
private struct WidgetBackground: ViewModifier {
    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 17.0, *) { content.containerBackground(for: .widget) { Color(.systemBackground) } }
        else { content.padding().background(Color(.systemBackground)) }
    }
}
@main struct HotovoWidget: Widget {
    let kind = "HotovoMonthlySummary"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: SummaryProvider()) { SummaryView(entry: $0) }
            .configurationDisplayName("Hotovo – mesačný prehľad")
            .description("Príjmy a výdavky za aktuálny mesiac v mene prehľadu.")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}
