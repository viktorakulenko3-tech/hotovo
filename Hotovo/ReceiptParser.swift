import Foundation

struct OCRBlock { var text: String; var x: Double; var y: Double; var width: Double; var height: Double }
struct ReceiptDraft {
    var amount: Int?; var date: String?; var store: String; var items: [ReceiptItem]; var text: String
}
enum ReceiptParser {
    static func folded(_ s: String) -> String { s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "sk_SK")).uppercased() }
    static func matches(_ pattern: String, _ text: String) -> [[String]] {
        guard let r = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        let ns = text as NSString
        return r.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { match in (0..<match.numberOfRanges).map { match.range(at: $0).location == NSNotFound ? "" : ns.substring(with: match.range(at: $0)) } }
    }
    static func has(_ p: String, _ s: String) -> Bool { !matches(p, s).isEmpty }
    static func store(in text: String) -> String? {
        let s = folded(text)
        return ["Kaufland", "Lidl", "Tesco", "Billa", "COOP", "Terno", "Kraj", "IKEA", "dm", "Alza"].first { has("\\b" + $0 + "\\b", s) }
    }
    static func rows(_ blocks: [OCRBlock]) -> [String] {
        struct Row { var center: Double; var height: Double; var blocks: [OCRBlock] }
        var rows: [Row] = []
        for b in blocks.filter({ $0.height > 0 && $0.width > 0 }).sorted(by: { $0.y + $0.height / 2 > $1.y + $1.height / 2 }) {
            let center = b.y + b.height / 2
            if let i = rows.indices.filter({ abs(rows[$0].center - center) <= min(rows[$0].height, b.height) * 0.6 }).min(by: { abs(rows[$0].center - center) < abs(rows[$1].center - center) }) {
                rows[i].blocks.append(b)
                rows[i].center = rows[i].blocks.map { $0.y + $0.height / 2 }.reduce(0, +) / Double(rows[i].blocks.count)
                rows[i].height = min(rows[i].height, b.height)
            } else { rows.append(Row(center: center, height: b.height, blocks: [b])) }
        }
        return rows.sorted { $0.center > $1.center }.map { $0.blocks.sorted { $0.x < $1.x }.map(\.text).joined(separator: " ") }
    }
    static let amountPattern = "(?<![0-9.,])(-?[0-9]{1,3}(?:[ \\u00a0][0-9]{3})*[,.][0-9]{2}|-?[0-9]+[,.][0-9]{2})(?![0-9])"
    static func amounts(_ line: String) -> [Int] { matches(amountPattern, line).compactMap { Money.parse($0[1], signed: true) } }
    static func parse(text: String, blocks: [OCRBlock] = []) -> ReceiptDraft {
        let spatial = rows(blocks)
        let lines = (spatial.isEmpty ? text.components(separatedBy: .newlines) : spatial).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        var strong: [Int] = [], fallbackTotals: [Int] = [], taxSection = false
        var date: String?
        for (i, line) in lines.enumerated() {
            let upper = folded(line)
            if has("\\b(SADZBA|ZAKLAD|DPH|VAT|TAX)\\b", upper) { taxSection = true }
            let isStrong = has("\\b(NA UHRADU|K UHRADE|GRAND TOTAL|TOTAL DUE|AMOUNT DUE)\\b", upper)
            let total = has("\\b(CELKOM|SPOLU|TOTAL|NA UHRADU|K UHRADE)\\b", upper)
            if total && (isStrong || !taxSection) && !has("\\b(MEDZISUCET|SUBTOTAL|DPH|ZAKLAD|VYDAVOK|VYDAT|VYDANE|ZLAVA|USPORA)\\b", upper) {
                var values = amounts(line)
                if values.isEmpty && (isStrong || has("^(CELKOM|TOTAL)( EUR| €)?[: ]*$", upper)) && i + 1 < lines.count && has("^\\s*[0-9][0-9 ,.]*[,.][0-9]{2}\\s*(EUR|€)?\\s*$", lines[i + 1]) { values = amounts(lines[i + 1]) }
                if values.count == 1, let v = values.first, v > 0 { if isStrong { strong.append(v) } else { fallbackTotals.append(v) } }
            }
            if date == nil {
                for m in matches("\\b([0-9]{1,2})[./-]([0-9]{1,2})[./-]([0-9]{4})\\b", line) {
                    let s = String(format: "%04d-%02d-%02d", Int(m[3]) ?? 0, Int(m[2]) ?? 0, Int(m[1]) ?? 0)
                    if Day.date(s) != nil { date = s; break }
                }
                if date == nil, let m = matches("\\b[0-9]{4}-[0-9]{2}-[0-9]{2}\\b", line).first, Day.date(m[0]) != nil { date = m[0] }
            }
        }
        let totals = Set(strong.isEmpty ? fallbackTotals : strong)
        let items = parseItems(lines)
        return ReceiptDraft(amount: totals.count == 1 ? totals.first : nil, date: date, store: store(in: lines.joined(separator: "\n")) ?? "", items: items, text: lines.joined(separator: "\n"))
    }
    static func parseItems(_ lines: [String]) -> [ReceiptItem] {
        var items: [ReceiptItem] = []
        var pendingName: String?
        var started = false
        for line in lines {
            let upper = folded(line)
            if has("\\b(NA UHRADU|K UHRADE|CELKOM|SPOLU|TOTAL|SADZBA|ZAKLAD|DPH|HOTOVOST|KARTA|PLATBA)\\b", upper) { if started { break } else { pendingName = nil; continue } }
            if has("(ICO|DIC|IC DPH|BLOK|POKL|DATUM|\\bCAS\\b|CESTA|MESTSKA|ULICA|\\b[0-9]{1,2}[./-][0-9]{1,2}[./-][0-9]{2,4}\\b|[0-9]{2}:[0-9]{2})", upper) { pendingName = nil; continue }
            let priceMatches = matches(amountPattern, line)
            let quantity = matches("^\\s*([0-9]+(?:[,.][0-9]+)?)\\s*(KG|KS|L|G)\\s*[*x×]\\s*([0-9]+[,.][0-9]{2})", line).first
            if let q = quantity, !items.isEmpty, pendingName == nil {
                // Quantity continuation below a product with an already recognized line total.
                let j = items.count - 1
                items[j].quantity = q[1]; items[j].unit = q[2].lowercased(); items[j].unitPriceCents = Money.parse(q[3])
                continue
            }
            if let q = quantity, let name = pendingName {
                let values = amounts(line)
                // The last number may be a separate total; otherwise compute the draft from quantity × price.
                let price = Money.parse(q[3]) ?? 0
                let count = Double(q[1].replacingOccurrences(of: ",", with: ".")) ?? 0
                let total = values.count > 1 ? values.last! : Int((count * Double(price)).rounded())
                if total != 0 { items.append(ReceiptItem(name: name, quantity: q[1], unit: q[2].lowercased(), unitPriceCents: price, totalCents: total)); started = true }
                pendingName = nil; continue
            }
            guard let last = priceMatches.last, let total = Money.parse(last[1], signed: true) else {
                if line.count >= 3 && has("[A-ZÀ-ž]", line) && !has("CARD|XTRA|WWW|HTTPS|^[-_= ]+$", upper) { pendingName = line }
                continue
            }
            // Product label ends before its final price; standalone prices attach to the preceding label.
            guard let range = line.range(of: last[1], options: .backwards) else { continue }
            let label = String(line[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
            let name = has("[A-ZÀ-ž]{2}", label) ? label : (pendingName ?? "")
            guard !name.isEmpty, total != 0 else { continue }
            let inlineQuantity = matches("([0-9]+(?:[,.][0-9]+)?)\\s*(KS|KG)\\s*(?:[*x×])?\\s*$", name).first
            var cleaned = name
            if let q = inlineQuantity, let r = cleaned.range(of: q[0], options: [.backwards, .caseInsensitive]) { cleaned.removeSubrange(r) }
            cleaned = cleaned.trimmingCharacters(in: .whitespaces)
            guard !cleaned.isEmpty else { continue }
            items.append(ReceiptItem(name: String(cleaned.prefix(200)), quantity: inlineQuantity?[1] ?? "1", unit: inlineQuantity?[2].lowercased() ?? "ks", totalCents: total))
            pendingName = nil; started = true
        }
        return items
    }
}
