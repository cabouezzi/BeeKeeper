import Combine
import XCTest
@testable import BeeKeeper

final class HiveTests: XCTestCase {
    func testDisplayedPricingMatchesGameRules() {
        for count in 0..<12 {
            let expected = GameRules.incubationCost(count)
            let actual = GamePricing.incubationCost(beeCount: count, tutorial: false)
            XCTAssertEqual(actual, Resources(money: expected.money, honey: expected.honey, pollen: expected.pollen, beeBread: expected.beeBread))
        }
        XCTAssertEqual(GamePricing.incubationCost(beeCount: 6, tutorial: true), Resources())
        XCTAssertEqual(GamePricing.incubationCost(beeCount: 12, tutorial: false), GamePricing.unavailable)
        XCTAssertEqual(GamePricing.incubationCost(beeCount: 12, tutorial: true), GamePricing.unavailable)

        let worker = BeeState(id: UUID(), nickname: "Bee", genes: [GeneID(rawValue: "engineerII")], assignedStructureID: nil)
        for count in 0..<3 {
            let expected = GameRules.honeycombTerms(count: count, workers: [worker])
            let actual = GamePricing.honeycombTerms(count: count, workers: [worker], tutorial: false)
            XCTAssertEqual(actual.cost, Resources(money: expected.cost.money, honey: expected.cost.honey, pollen: expected.cost.pollen, beeBread: expected.cost.beeBread))
            XCTAssertEqual(actual.duration, expected.duration)
        }
        let firstTutorialComb = GamePricing.honeycombTerms(count: 0, workers: [worker], tutorial: true)
        XCTAssertEqual(firstTutorialComb.cost, Resources())
        XCTAssertEqual(firstTutorialComb.duration, 5)
        XCTAssertEqual(GamePricing.honeycombTerms(count: 3, workers: [], tutorial: false).cost, GamePricing.unavailable)
    }

    @MainActor
    func testStructureDetailsForwardEventsWithInjectedDependencies() throws {
        let hive = Hive()
        let apiaryID = UUID()
        let rewardID = UUID()
        let date = Date(timeIntervalSince1970: 100)
        var events: [GameEvent] = []
        let model = StructureDetailsViewModel(
            structure: hive, apiaryID: { apiaryID }, bees: { [] },
            honeycombCost: { _ in Resources(honey: 25) }, incubationCost: { Resources(pollen: 5) },
            send: { events.append($0) }, now: { date }, makeID: { rewardID }
        )
        var completed = false
        let subscription = model.didBuildHoneycomb.sink { _ in completed = true }

        XCTAssertEqual(model.honeycombCost(for: hive), Resources(honey: 25))
        XCTAssertEqual(model.incubationCost, Resources(pollen: 5))
        try model.startHoneycomb(in: hive)
        guard case .startHoneycomb(let actualApiary, let actualHive, let actualReward, let actualDate) = events[0] else {
            return XCTFail("Expected honeycomb construction")
        }
        XCTAssertEqual(actualApiary, apiaryID)
        XCTAssertEqual(actualHive, hive.id)
        XCTAssertEqual(actualReward, rewardID)
        XCTAssertEqual(actualDate, date)
        XCTAssertFalse(completed)
        try model.claimHoneycomb(in: hive)
        XCTAssertTrue(completed)
        withExtendedLifetime(subscription) {}
    }

    @MainActor
    func testFailedHoneycombClaimDoesNotAdvanceTutorial() {
        let hive = Hive()
        let model = StructureDetailsViewModel(
            structure: hive, apiaryID: UUID.init, bees: { [] },
            honeycombCost: { _ in Resources() }, incubationCost: { Resources() },
            send: { _ in throw GameRuleError.jobIncomplete }
        )
        var completed = false
        let subscription = model.didBuildHoneycomb.sink { _ in completed = true }
        XCTAssertThrowsError(try model.claimHoneycomb(in: hive))
        XCTAssertFalse(completed)
        withExtendedLifetime(subscription) {}
    }

    func testSelfTransfer() throws {
        let hive = Hive()
        XCTAssertThrowsError(try hive.transfer(to: hive))
    }

    func testCumulativeCapacityAndConstructionLimit() throws {
        try withFundedHive { hive in
            XCTAssertEqual(hive.containing, Resources())
            XCTAssertEqual(hive.maximum, Resources())

            for _ in 0..<3 {
                try constructHoneycomb(in: hive)
            }

            XCTAssertEqual(hive.maximum, Resources(honey: 3_000))
            XCTAssertEqual(hive.maximumAssignedBees, 4)

            for honeycomb in hive.honeycombs {
                var fill = Resources(honey: 33, pollen: 1)
                try honeycomb.fill(&fill)
                XCTAssertEqual(fill, Resources(pollen: 1))
            }

            XCTAssertEqual(hive.containing, Resources(honey: 99))
            XCTAssertThrowsError(try hive.startHoneycombConstruction())
        }
    }

    func testOverflowAndRemoval() throws {
        try withFundedHive { hive in
            try constructHoneycomb(in: hive)
            try constructHoneycomb(in: hive)

            var excess = Resources(honey: 2_003)
            XCTAssertThrowsError(try hive.fill(&excess))
            XCTAssertEqual(hive.honeycombs.map(\.containing.honey), [1_000, 1_000])
            XCTAssertEqual(excess, Resources(honey: 3))

            XCTAssertThrowsError(try hive.remove(Resources(honey: 2_001)))
            try hive.remove(Resources(honey: 150))
            XCTAssertEqual(hive.containing, Resources(honey: 1_850))

            var refill = Resources(honey: 150)
            try hive.fill(&refill)
            XCTAssertTrue(refill.isEmpty())
            try hive.remove(Resources(honey: 2_000))
            XCTAssertTrue(hive.containing.isEmpty())
            XCTAssertTrue(hive.honeycombs.allSatisfy { $0.containing.isEmpty() })
        }
    }

    private func withFundedHive(_ body: (Hive) throws -> Void) throws {
        let storage = try XCTUnwrap(GameManager.shared.apiary.structures.compactMap { $0 as? HoneyStorage }.first)
        let original = storage.containing
        defer { storage.containing = original }
        storage.containing = Resources(honey: 6_000)
        try body(Hive())
    }

    private func constructHoneycomb(in hive: Hive) throws {
        try hive.startHoneycombConstruction()
        try hive.forceCompleteConstruction()
        try hive.claimHoneycombConstruction()
    }
}
