import XCTest
@testable import ZipSwapCore

final class PlanPricingTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suite: String!

    override func setUp() {
        suite = "zipswap-pricing-test-\(UUID())"
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
    }

    private func account(_ id: String, _ provider: Provider, email: String, plan: String) -> Account {
        Account(id: id, provider: provider, slot: provider == .claude ? 1 : nil, name: id, email: email, plan: plan,
                isActive: false, disabled: false, windows: [])
    }

    func testPricesReadAsCentsAndPrintWithoutNeedlessDecimals() {
        XCTAssertEqual(PlanPrice.cents(from: "200"), 200_00)
        XCTAssertEqual(PlanPrice.cents(from: " $199.99 "), 199_99)
        XCTAssertEqual(PlanPrice.cents(from: "1,200"), 1_200_00)
        XCTAssertNil(PlanPrice.cents(from: "two hundred"))
        XCTAssertNil(PlanPrice.cents(from: "-5"))
        XCTAssertEqual(PlanPrice.text(200_00), "$200")
        XCTAssertEqual(PlanPrice.text(199_99), "$199.99")
        XCTAssertEqual(PlanPrice.text(1_399_98), "$1,399.98")
    }

    func testOnlyPlansWithOnePublishedPriceGetAListPrice() {
        XCTAssertEqual(PlanPrice.list(.claude, plan: "Ultra"), 200_00)
        XCTAssertNil(PlanPrice.list(.codex, plan: "ChatGPT Pro"), "Pro is sold at $100, $200 and $500")
        XCTAssertNil(PlanPrice.list(.gemini, plan: "Ultra"), "AI Ultra is sold at two prices")
        XCTAssertNil(PlanPrice.list(.claude, plan: "Isaac H"), "an organization name isn't a plan")
    }

    func testEnteredPriceWinsAndClearingItReturnsToTheListPrice() {
        var marks = AccountMarks(defaults: defaults)
        let admin = account("claude-3", .claude, email: "admin@ziplyne.agency", plan: "Ultra")
        XCTAssertEqual(marks.cost(for: admin), PlanCost(cents: 200_00, entered: false))
        marks.setPrice(admin, cents: 236_00)
        XCTAssertEqual(AccountMarks(defaults: defaults).cost(for: admin), PlanCost(cents: 236_00, entered: true))
        marks.setPrice(admin, cents: nil)
        XCTAssertEqual(marks.cost(for: admin), PlanCost(cents: 200_00, entered: false))
        XCTAssertTrue(marks.marks.isEmpty, "a cleared price leaves no empty mark behind")
    }

    func testTotalCountsEveryAccountAndNamesTheOnesWithoutAPrice() {
        var marks = AccountMarks(defaults: defaults)
        let claude = account("claude-1", .claude, email: "go@ziplyne.agency", plan: "Ultra")
        let codex = account("codex-a", .codex, email: "admin@ziplyne.agency", plan: "ChatGPT Pro")
        let gemini = account("gemini-a", .gemini, email: "horowitzisaac@gmail.com", plan: "Ultra")
        marks.setCancelled(claude, true)
        marks.setHidden(claude, true)
        marks.setPrice(codex, cents: 100_00)
        let total = marks.total([claude, codex, gemini])
        XCTAssertEqual(total.cents, 100_00, "a cancelled plan stays out of the total")
        XCTAssertEqual(total.cancelledCents, 200_00)
        marks.setCancelled(claude, false)
        XCTAssertEqual(marks.total([claude, codex, gemini]).cents, 300_00, "a hidden plan still counts")
        marks.setCancelled(gemini, true)
        XCTAssertTrue(marks.total([gemini]).unpriced.isEmpty, "a cancelled plan needs no price")
        XCTAssertEqual(total.unpriced, [gemini.title])
    }

    func testClaudePlanNameComesFromTheSavedConfigOfThatAccountOnly() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("zipswap-configs-\(UUID())")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let config = #"{"oauthAccount":{"emailAddress":"il@ziplyne.agency","planDisplayName":"Ultra"}}"#
        try Data(config.utf8).write(to: dir.appendingPathComponent(".claude-config-4-il@ziplyne.agency.json"))
        XCTAssertEqual(ClaudeService.planName(slot: 4, email: "il@ziplyne.agency", configs: dir), "Ultra")
        XCTAssertNil(ClaudeService.planName(slot: 5, email: "il@ziplyne.agency", configs: dir), "no config for that slot")
        try Data(config.utf8).write(to: dir.appendingPathComponent(".claude-config-6-dev@ziplyne.agency.json"))
        XCTAssertNil(ClaudeService.planName(slot: 6, email: "dev@ziplyne.agency", configs: dir), "config belongs to another email")
    }
}
