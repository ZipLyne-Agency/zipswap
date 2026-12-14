import XCTest
@testable import ZipSwapCore

final class AccountMarksTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suite: String!

    override func setUp() {
        suite = "zipswap-marks-test-\(UUID())"
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
    }

    private func account(_ id: String, _ provider: Provider = .claude, email: String, active: Bool = false, loginEnds: Date? = nil) -> Account {
        var value = Account(id: id, provider: provider, slot: provider == .claude ? 1 : nil, name: "Dev", email: email, plan: "Max",
                            isActive: active, disabled: false, windows: [])
        value.loginExpiresAt = loginEnds
        return value
    }

    private func israel(_ text: String) -> Date {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = TimeZone(identifier: "Asia/Jerusalem")
        formatter.formatOptions = [.withFullDate, .withTime, .withColonSeparatorInTime, .withDashSeparatorInDate]
        return formatter.date(from: text)!
    }

    func testMarkFollowsTheEmailWhenTheClaudeSlotMoves() {
        var marks = AccountMarks(defaults: defaults)
        marks.setCancelled(account("claude-2", email: "Dev@Ziplyne.agency"), true)
        XCTAssertTrue(marks.isCancelled(account("claude-5", email: "dev@ziplyne.agency")))
    }

    func testSameEmailUnderTwoProvidersKeepsSeparateMarks() {
        var marks = AccountMarks(defaults: defaults)
        marks.setHidden(account("claude-1", email: "dev@ziplyne.agency"), true)
        XCTAssertFalse(marks.isHidden(account("codex-abc", .codex, email: "dev@ziplyne.agency")))
    }

    func testCodexAccountWithoutAnEmailIsKeyedByItsId() {
        var marks = AccountMarks(defaults: defaults)
        marks.setHidden(account("codex-abc", .codex, email: ""), true)
        XCTAssertTrue(marks.isHidden(account("codex-abc", .codex, email: "")))
        XCTAssertFalse(marks.isHidden(account("codex-xyz", .codex, email: "")))
    }

    func testMarksSurviveARelaunch() {
        var marks = AccountMarks(defaults: defaults)
        let dev = account("claude-1", email: "dev@ziplyne.agency")
        marks.setWorksUntil(dev, ClaudeResetLedger.day("2026-12-19"))
        marks.setHidden(dev, true)
        let reloaded = AccountMarks(defaults: defaults).mark(for: dev)
        XCTAssertEqual(reloaded, AccountMark(cancelled: true, worksUntil: "2026-12-19", hidden: true))
    }

    func testClearingCancelledClearsTheDateAndDropsAnEmptyMark() {
        var marks = AccountMarks(defaults: defaults)
        let dev = account("claude-1", email: "dev@ziplyne.agency")
        marks.setWorksUntil(dev, ClaudeResetLedger.day("2026-12-19"))
        marks.setCancelled(dev, false)
        XCTAssertTrue(marks.marks.isEmpty)
        marks.setCancelled(dev, true)
        XCTAssertNil(marks.mark(for: dev).worksUntil)
    }

    func testTheAccountInUseShowsEvenWhenHidden() {
        var marks = AccountMarks(defaults: defaults)
        let active = account("claude-1", email: "go@ziplyne.agency", active: true)
        let other = account("claude-2", email: "dev@ziplyne.agency")
        marks.setHidden(active, true)
        marks.setHidden(other, true)
        XCTAssertEqual(marks.visible([active, other]).map(\.id), ["claude-1"])
        XCTAssertEqual(marks.hidden([active, other]).map(\.id), ["claude-2"])
    }

    func testPlanEndReplacesTheSignInLineWhenItComesFirst() {
        var marks = AccountMarks(defaults: defaults)
        let dev = account("claude-1", email: "dev@ziplyne.agency", loginEnds: israel("2026-12-30T10:00:00"))
        marks.setWorksUntil(dev, ClaudeResetLedger.day("2026-12-19"))
        let mark = marks.mark(for: dev)

        XCTAssertEqual(dev.endLine(mark, at: israel("2026-12-10T12:00:00"))?.text, "Plan ends Dec 19")
        let close = dev.endLine(mark, at: israel("2026-12-18T12:00:00"))
        XCTAssertEqual(close?.text, "Plan ends in 1d 12h")
        XCTAssertEqual(close?.warn, true)
        // The plan works through the whole of its last day.
        XCTAssertEqual(dev.endLine(mark, at: israel("2026-12-19T23:59:00"))?.text.hasPrefix("Plan ends in"), true)
        XCTAssertEqual(dev.endLine(mark, at: israel("2026-12-20T00:00:00"))?.text, "Plan ended")
    }

    func testSignInLineStaysWhenTheSignInEndsFirstOrNoDateIsSet() {
        var marks = AccountMarks(defaults: defaults)
        let dev = account("claude-1", email: "dev@ziplyne.agency", loginEnds: israel("2026-12-15T10:00:00"))
        marks.setWorksUntil(dev, ClaudeResetLedger.day("2026-12-19"))
        let now = israel("2026-12-10T12:00:00")
        XCTAssertEqual(dev.endLine(marks.mark(for: dev), at: now), dev.signInEnd(at: now))

        marks.setWorksUntil(dev, nil)
        XCTAssertTrue(marks.isCancelled(dev))
        XCTAssertEqual(dev.endLine(marks.mark(for: dev), at: now), dev.signInEnd(at: now))
    }
}
