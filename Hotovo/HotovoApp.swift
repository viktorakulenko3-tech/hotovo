import SwiftUI

@main struct HotovoApp: App {
    @StateObject private var store = FinanceStore()
    var body: some Scene { WindowGroup { MainView().task { await store.refreshWidget() }.environmentObject(store).environment(\.locale, Locale(identifier: "sk_SK")).font(.body.weight(.medium)).tint(Color(red: 0.15, green: 0.36, blue: 0.29)) } }
}


// Bright financial surfaces with dark text keep the light green income readable.
enum FinanceStyle {
    static let incomeFill = Color(red: 0.79, green: 0.94, blue: 0.56)
    static let incomeText = Color(red: 0.17, green: 0.29, blue: 0.04)
    static let expenseFill = Color(red: 1.0, green: 0.91, blue: 0.91)
    static let expenseText = Color(red: 0.68, green: 0.08, blue: 0.11)
    static let muted = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.82, green: 0.85, blue: 0.89, alpha: 1)
            : UIColor(red: 0.27, green: 0.30, blue: 0.34, alpha: 1)
    })
    static func fill(income: Bool) -> Color { income ? incomeFill : expenseFill }
    static func text(income: Bool) -> Color { income ? incomeText : expenseText }
}
struct MoneyBadge: View {
    var cents: Int
    var income: Bool
    var signed = false
    var currency = "EUR"
    var body: some View {
        Text((signed ? (income ? "+" : "−") : "") + Money.format(cents, currency: currency))
            .fontWeight(.semibold).monospacedDigit()
            .foregroundColor(FinanceStyle.text(income: income))
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(FinanceStyle.fill(income: income))
            .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}
