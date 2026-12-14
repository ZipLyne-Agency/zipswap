import Foundation

/// What a plan costs each month, in US cents. No provider reports what an
/// account is billed, so the person enters it; until they do, a plan with a
/// single published price uses that price.
enum PlanPrice {
    /// US list prices before tax, from each provider's pricing page, checked
    /// 14 December 2026. Plans sold at more than one price (ChatGPT Pro at
    /// $100, $200 or $500, Google AI Ultra at $99.99 or $199.99) are left out:
    /// only the person knows which one they pay.
    static func list(_ provider: Provider, plan: String) -> Int? {
        let name = plan.lowercased()
        switch provider {
        case .claude:
            return ["ultra": 200_00, "max": 100_00, "pro": 20_00][name]
        case .codex:
            return ["chatgpt plus": 20_00, "chatgpt go": 8_00][name]
        case .gemini:
            return nil
        }
    }

    /// "$200" for whole dollars, "$99.99" otherwise.
    static func text(_ cents: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = "USD"
        formatter.locale = Locale(identifier: "en_US")
        formatter.minimumFractionDigits = cents % 100 == 0 ? 0 : 2
        formatter.maximumFractionDigits = formatter.minimumFractionDigits
        return formatter.string(from: NSNumber(value: Double(cents) / 100)) ?? "$\(cents / 100)"
    }

    /// Reads "200", "$199.99" or "1,200" as cents. Nil when it isn't a price.
    static func cents(from text: String) -> Int? {
        let cleaned = text.replacingOccurrences(of: "$", with: "").replacingOccurrences(of: ",", with: "")
            .trimmingCharacters(in: .whitespaces)
        guard !cleaned.isEmpty, let value = Decimal(string: cleaned, locale: Locale(identifier: "en_US")),
              value >= 0, value <= 100_000 else { return nil }
        var cents = value * 100
        var rounded = Decimal()
        NSDecimalRound(&rounded, &cents, 0, .plain)
        return NSDecimalNumber(decimal: rounded).intValue
    }
}

/// One account's monthly cost and where it came from.
struct PlanCost: Equatable {
    let cents: Int
    /// Entered by the person, rather than the plan's list price.
    let entered: Bool
}

/// What the plans still being paid for cost each month.
struct PlanTotal: Equatable {
    /// Plans that will renew. Cancelled plans are left out.
    var cents = 0
    /// Cancelled plans, which won't bill again.
    var cancelledCents = 0
    /// Accounts with no price yet, so the total leaves them out.
    var unpriced: [String] = []
}
