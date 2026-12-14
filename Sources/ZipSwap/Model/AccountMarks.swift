import Foundation

/// What the person has said about one account's subscription. ZipSwap can't read
/// a plan's billing, so a cancelled plan is marked by hand.
struct AccountMark: Codable, Equatable {
    /// The subscription is cancelled. The account still works until the plan runs out.
    var cancelled = false
    /// The last day a cancelled plan works, as yyyy-MM-dd in Israel time.
    var worksUntil: String?
    /// Left off the panel's cards unless it is the account in use.
    var hidden = false
    /// What the plan costs each month in US cents, as the person entered it.
    var priceCents: Int?

    var isEmpty: Bool { !cancelled && !hidden && worksUntil == nil && priceCents == nil }

    /// The moment the plan stops: the start of the day after its last day.
    func planEnd() -> Date? {
        guard cancelled, let last = worksUntil.flatMap(ClaudeResetLedger.day) else { return nil }
        return ClaudeResetLedger.calendar.date(byAdding: .day, value: 1, to: last)
    }

    func lastDay() -> Date? { cancelled ? worksUntil.flatMap(ClaudeResetLedger.day) : nil }
}

/// Cancelled and hidden marks, kept between launches. Marks never expire on
/// their own: a resubscribed account keeps its mark until the person clears it.
struct AccountMarks {
    static let key = "accountMarks.v1"

    private(set) var marks: [String: AccountMark]
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        marks = defaults.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode([String: AccountMark].self, from: $0) } ?? [:]
    }

    /// Keyed by provider and email: Claude slot numbers move when accounts are
    /// re-added. A Codex account whose email isn't known yet uses its own id.
    static func id(_ account: Account) -> String {
        let email = account.email.trimmingCharacters(in: .whitespaces).lowercased()
        return email.isEmpty ? account.id : "\(account.provider.rawValue):\(email)"
    }

    func mark(for account: Account) -> AccountMark { marks[Self.id(account)] ?? AccountMark() }

    func isHidden(_ account: Account) -> Bool { mark(for: account).hidden }

    func isCancelled(_ account: Account) -> Bool { mark(for: account).cancelled }

    /// The entered price, or the plan's list price when nothing was entered.
    func cost(for account: Account) -> PlanCost? {
        if let cents = mark(for: account).priceCents { return PlanCost(cents: cents, entered: true) }
        return PlanPrice.list(account.provider, plan: account.plan).map { PlanCost(cents: $0, entered: false) }
    }

    /// Hidden accounts count, since they are still paid for; cancelled ones
    /// are kept apart because they won't bill again.
    func total(_ accounts: [Account]) -> PlanTotal {
        var total = PlanTotal()
        for account in accounts {
            let cancelled = isCancelled(account)
            guard let cost = cost(for: account) else {
                if !cancelled { total.unpriced.append(account.title) }
                continue
            }
            if cancelled { total.cancelledCents += cost.cents } else { total.cents += cost.cents }
        }
        return total
    }

    /// The cards the panel draws: hidden accounts are left out, except the one
    /// in use, which always shows so the default login is never invisible.
    func visible(_ accounts: [Account]) -> [Account] {
        accounts.filter { $0.isActive || !isHidden($0) }
    }

    /// Hidden accounts the panel is leaving out right now.
    func hidden(_ accounts: [Account]) -> [Account] {
        accounts.filter { !$0.isActive && isHidden($0) }
    }

    /// Clearing the mark also clears the date, so a resubscribed plan starts clean.
    mutating func setCancelled(_ account: Account, _ cancelled: Bool) {
        update(account) { $0.cancelled = cancelled; if !cancelled { $0.worksUntil = nil } }
    }

    mutating func setWorksUntil(_ account: Account, _ day: Date?) {
        update(account) { $0.cancelled = true; $0.worksUntil = day.map(ClaudeResetLedger.dayText) }
    }

    /// Nil goes back to the plan's list price.
    mutating func setPrice(_ account: Account, cents: Int?) {
        update(account) { $0.priceCents = cents.map { min(max($0, 0), 100_000_00) } }
    }

    mutating func setHidden(_ account: Account, _ hidden: Bool) {
        update(account) { $0.hidden = hidden }
    }

    private mutating func update(_ account: Account, _ change: (inout AccountMark) -> Void) {
        let id = Self.id(account)
        var mark = marks[id] ?? AccountMark()
        change(&mark)
        marks[id] = mark.isEmpty ? nil : mark
        if let data = try? JSONEncoder().encode(marks) { defaults.set(data, forKey: Self.key) }
    }
}

extension Account {
    /// The line under the email: when a cancelled plan stops if that comes
    /// before the sign-in ends, otherwise when the sign-in ends.
    func endLine(_ mark: AccountMark, at now: Date) -> SignInEnd? {
        let signIn = signInEnd(at: now)
        guard let end = mark.planEnd(), let last = mark.lastDay() else { return signIn }
        if let login = loginExpiresAt, login < end { return signIn }
        let day = Format.dateText(last, format: "MMM d")
        let left = end.timeIntervalSince(now)
        if left <= 0 { return SignInEnd(text: "Plan ended", warn: true, exact: "Cancelled plan ended after \(day)") }
        let exact = "Cancelled, works through \(day)"
        if left <= Account.signInWarning { return SignInEnd(text: "Plan ends \(Format.countdown(end, now: now))", warn: true, exact: exact) }
        return SignInEnd(text: "Plan ends \(day)", warn: false, exact: exact)
    }
}
