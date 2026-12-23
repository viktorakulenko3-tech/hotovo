import SwiftUI
import Charts

struct CategoriesView: View {
    @EnvironmentObject private var store: FinanceStore
    @State private var period: StatisticsPeriod = .month
    @State private var anchor = Date()
    var body: some View {
        let range = SpendingStatistics.interval(period, around: anchor)
        let label = SpendingStatistics.label(period, around: anchor)
        let entries = SpendingStatistics.records(store.records, interval: range)
        let buckets = SpendingStatistics.buckets(entries, settings: store.settings, period: period, around: anchor)
        return List {
            Section {
                Picker("Obdobie", selection: $period) {
                    ForEach(StatisticsPeriod.allCases) { Text($0.title).tag($0) }
                }.pickerStyle(.segmented).accessibilityIdentifier("statistics.period")
                HStack {
                    Button { anchor = SpendingStatistics.move(anchor, period: period, by: -1) } label: { Image(systemName: "chevron.left").frame(minWidth: 40, minHeight: 40) }
                        .accessibilityLabel("Predchádzajúce obdobie").accessibilityIdentifier("statistics.previous")
                    Spacer(minLength: 4)
                    Text(label).font(.headline).multilineTextAlignment(.center).accessibilityIdentifier("statistics.label")
                    Spacer(minLength: 4)
                    Button { anchor = SpendingStatistics.move(anchor, period: period, by: 1) } label: { Image(systemName: "chevron.right").frame(minWidth: 40, minHeight: 40) }
                        .accessibilityLabel("Nasledujúce obdobie").accessibilityIdentifier("statistics.next")
                }.buttonStyle(.borderless)
                HStack {
                    Spacer()
                    Button("Aktuálne obdobie") { anchor = Date() }.buttonStyle(.borderless).accessibilityIdentifier("statistics.current")
                    Spacer()
                }
            }
            Section {
                ExpenseChart(parts: ExpenseBreakdown.make(entries, settings: store.settings), currency: store.settings.balanceCurrency, period: label)
                    .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
            }
            Section {
                SpendingTrend(buckets: buckets, period: period, currency: store.settings.balanceCurrency)
                    .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
            }
            ForEach(expenseCategories, id: \.self) { category in
                let matching = entries.filter { $0.category == category }
                NavigationLink {
                    if category == "Potraviny" { FoodStoresView(interval: range, periodLabel: label) }
                    else { EntryList(title: category, category: category, storeName: nil, interval: range, periodLabel: label) }
                } label: {
                    HStack {
                        Circle().fill(CategoryPalette.color(category)).frame(width: 10, height: 10).accessibilityHidden(true)
                        Label(category, systemImage: category == "Potraviny" ? "basket" : "folder")
                        Spacer()
                        MoneyBadge(cents: store.total(matching), income: false, currency: store.settings.balanceCurrency)
                    }
                }
            }
        }.navigationTitle("Kategórie")
    }
}
struct FoodStoresView: View {
    @EnvironmentObject private var store: FinanceStore
    var interval: DateInterval? = nil
    var periodLabel = "Celé obdobie"
    private var entries: [Entry] {
        let records = interval.map { SpendingStatistics.records(store.records, interval: $0) } ?? store.records
        return records.filter { $0.type == "expense" && $0.category == "Potraviny" }
    }
    private var stores: [String] { Array(Set(foodStores + entries.map { $0.store.isEmpty ? "Nezaradený obchod" : $0.store })).sorted() }
    var body: some View {
        List {
            Section { Text(periodLabel + " · Podkategórie potravín podľa obchodu. Nový obchod pridáte pri zapisovaní nákupu.").font(.footnote).foregroundColor(FinanceStyle.muted) }
            ForEach(stores, id: \.self) { name in
                let matching = entries.filter { ($0.store.isEmpty ? "Nezaradený obchod" : $0.store) == name }
                NavigationLink { EntryList(title: name, category: "Potraviny", storeName: name, interval: interval, periodLabel: periodLabel) } label: {
                    HStack {
                        VStack(alignment: .leading) { Label(name, systemImage: "building.2"); Text("Počet nákupov: \(matching.count)").font(.subheadline).foregroundColor(FinanceStyle.muted) }
                        Spacer(); MoneyBadge(cents: store.total(matching), income: false, currency: store.settings.balanceCurrency)
                    }
                }
            }
        }.navigationTitle("Potraviny")
    }
}
struct EntryList: View {
    @EnvironmentObject private var store: FinanceStore
    var title: String; var category: String; var storeName: String?
    var interval: DateInterval? = nil
    var periodLabel = "Celé obdobie"
    private var entries: [Entry] {
        let records = interval.map { SpendingStatistics.records(store.records, interval: $0) } ?? store.records
        return records.filter { e in e.type == "expense" && e.category == category && (storeName == nil || (e.store.isEmpty ? "Nezaradený obchod" : e.store) == storeName) }.sorted { $0.date > $1.date }
    }
    var body: some View { List { Section { Text(periodLabel).font(.subheadline).foregroundColor(FinanceStyle.muted) }; if entries.isEmpty { ContentEmpty(text: "Zatiaľ bez nákupov.") }; ForEach(entries) { entry in NavigationLink { EntryDetail(id: entry.id) } label: { EntryRow(entry: entry) } } }.navigationTitle(title) }
}

// Native SwiftUI paths work on iOS 16 as well as newer iPhones; no web charts.
enum CategoryPalette {
    static func color(_ category: String) -> Color {
        switch category {
        case "Potraviny": return Color(red: 0.16, green: 0.62, blue: 0.36)
        case "Bývanie": return Color(red: 0.20, green: 0.46, blue: 0.86)
        case "Doprava": return Color(red: 0.94, green: 0.55, blue: 0.10)
        case "Zdravie": return Color(red: 0.87, green: 0.25, blue: 0.36)
        case "Voľný čas": return Color(red: 0.57, green: 0.35, blue: 0.80)
        case "Nákupy": return Color(red: 0.04, green: 0.61, blue: 0.66)
        default: return Color(red: 0.46, green: 0.51, blue: 0.59)
        }
    }
}
private struct ExpenseArc: Shape {
    var start: Double
    var end: Double
    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let outer = min(rect.width, rect.height) / 2
        let inner = outer * 0.65
        let first = Angle.degrees(start * 360 - 90)
        let last = Angle.degrees(end * 360 - 90)
        var path = Path()
        path.addArc(center: center, radius: outer, startAngle: first, endAngle: last, clockwise: false)
        path.addArc(center: center, radius: inner, startAngle: last, endAngle: first, clockwise: true)
        path.closeSubpath()
        return path
    }
}
struct ExpenseChart: View {
    var parts: [ExpensePart]
    var currency: String
    var period: String
    private var total: Int { parts.reduce(0) { $0 + $1.cents } }
    private func percent(_ value: Int) -> String {
        (Double(value) / Double(max(total, 1))).formatted(.percent.precision(.fractionLength(1)).locale(Locale(identifier: "sk_SK")))
    }
    var body: some View {
        let sum = total
        let fractions = parts.map { Double($0.cents) / Double(max(sum, 1)) }
        let starts = fractions.indices.map { fractions.prefix($0).reduce(0, +) }
        return VStack(alignment: .leading, spacing: 16) {
            Text("Výdavky podľa kategórií").font(.headline)
            Text(period).font(.subheadline).foregroundColor(FinanceStyle.muted)
            ZStack {
                Circle().stroke(Color(.separator).opacity(0.35), lineWidth: 32).padding(16)
                ForEach(Array(parts.enumerated()), id: \.element.id) { index, part in
                    ExpenseArc(start: starts[index], end: min(1, starts[index] + fractions[index]))
                        .fill(CategoryPalette.color(part.category))
                }
                VStack(spacing: 5) {
                    Text("Výdavky").font(.caption).foregroundColor(FinanceStyle.muted)
                    Text(Money.format(sum, currency: currency)).font(.headline.bold()).minimumScaleFactor(0.5).lineLimit(1)
                }.padding(.horizontal, 40)
            }.frame(width: 220, height: 220).frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Výdavky, " + period)
                .accessibilityValue(Money.format(sum, currency: currency))
            if parts.isEmpty {
                Text("Za toto obdobie zatiaľ nemáte výdavky.").font(.subheadline).foregroundColor(FinanceStyle.muted)
            } else {
                ForEach(parts) { part in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Circle().fill(CategoryPalette.color(part.category)).frame(width: 10, height: 10).accessibilityHidden(true)
                        Text(part.category + " · " + percent(part.cents)).font(.subheadline)
                        Spacer(minLength: 8)
                        Text(Money.format(part.cents, currency: currency)).font(.subheadline.weight(.semibold)).monospacedDigit()
                    }.accessibilityElement(children: .combine)
                }
            }
        }.padding(18).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 18))
            .accessibilityIdentifier("expense.chart")
    }
}


struct SpendingTrend: View {
    var buckets: [SpendingBucket]
    var period: StatisticsPeriod
    var currency: String
    private var sum: Int { buckets.reduce(0) { $0 + $1.cents } }
    private func bucketLabel(_ date: Date) -> String {
        if period == .year { return date.formatted(.dateTime.month(.wide).year().locale(Locale(identifier: "sk_SK"))) }
        return Day.display(Day.string(date))
    }
    var body: some View {
        let total = sum
        let maximum = buckets.map(\.cents).max() ?? 0
        return VStack(alignment: .leading, spacing: 14) {
            Text("Dynamika výdavkov").font(.headline)
            Text((period == .year ? "Po mesiacoch" : "Po dňoch") + " · " + currency).font(.subheadline).foregroundColor(FinanceStyle.muted)
            Chart(buckets) { bucket in
                BarMark(
                    x: .value("Obdobie", bucket.date, unit: period == .year ? .month : .day),
                    y: .value("Výdavky", Double(bucket.cents) / 100)
                )
                .foregroundStyle(Color(red: 0.79, green: 0.16, blue: 0.22))
                .cornerRadius(3)
                .accessibilityLabel(bucketLabel(bucket.date))
                .accessibilityValue(Money.format(bucket.cents, currency: currency))
            }
            .chartYScale(domain: 0...max(1, Double(maximum) / 100 * 1.15))
            .chartXAxis {
                if period == .year {
                    AxisMarks(values: .stride(by: .month, count: 2)) { _ in
                        AxisGridLine(); AxisTick(); AxisValueLabel(format: .dateTime.month(.abbreviated))
                    }
                } else if period == .week {
                    AxisMarks(values: .stride(by: .day)) { _ in
                        AxisGridLine(); AxisTick(); AxisValueLabel(format: .dateTime.weekday(.abbreviated))
                    }
                } else {
                    AxisMarks(values: .stride(by: .day, count: 5)) { _ in
                        AxisGridLine(); AxisTick(); AxisValueLabel(format: .dateTime.day())
                    }
                }
            }
            .frame(height: 220)
            .accessibilityIdentifier("statistics.trend")
            if total == 0 { Text("Za toto obdobie zatiaľ nemáte výdavky.").font(.subheadline).foregroundColor(FinanceStyle.muted) }
            LabeledContent("Spolu", value: Money.format(total, currency: currency)).fontWeight(.semibold)
            if let peak = buckets.max(by: { $0.cents < $1.cents }), peak.cents > 0 {
                LabeledContent("Najviac: " + bucketLabel(peak.date), value: Money.format(peak.cents, currency: currency)).font(.subheadline)
            }
            DisclosureGroup("Presné sumy podľa obdobia") {
                ForEach(buckets) { bucket in
                    LabeledContent(bucketLabel(bucket.date), value: Money.format(bucket.cents, currency: currency)).font(.subheadline)
                }
            }
        }.padding(18).background(Color(.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 18))
    }
}
