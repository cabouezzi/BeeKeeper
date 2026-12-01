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
            honeycombDuration: { _ in 123 }, incubationDuration: { 456 },
            send: { events.append($0) }, now: { date }, makeID: { rewardID }
        )
        var completed = false
        let subscription = model.didBuildHoneycomb.sink { _ in completed = true }

        XCTAssertEqual(model.honeycombCost(for: hive), Resources(honey: 25))
        XCTAssertEqual(model.incubationCost, Resources(pollen: 5))
        XCTAssertEqual(model.honeycombDuration(for: hive), 123)
        XCTAssertEqual(model.incubationDuration, 456)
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
            honeycombDuration: { _ in 5 }, incubationDuration: { 15 },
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


    @MainActor
    func testDisplayedHoneycombOfferMatchesStartedJob() throws {
        let now = Date(timeIntervalSince1970: 100)
        for count in 0..<3 {
            for tutorial in [false, true] {
                for gene in [nil, "engineerI", "engineerII", "engineerIII"] as [String?] {
                    var state = try fundedState(beeCount: 1, geneCount: 0, at: now)
                    let index = try XCTUnwrap(state.account.apiaries[0].structures.firstIndex { $0.kind == .hive })
                    let hiveID = state.account.apiaries[0].structures[index].id
                    let combs = (0..<count).map { _ in
                        HoneycombState(id: UUID(), kind: .honey, storage: StorageState(containing: ResourceState(), maximum: ResourceState(honey: 1_000)))
                    }
                    state.account.apiaries[0].structures[index].contents = .hive(HiveState(honeycombs: combs, currentConstruction: nil))
                    state.account.apiaries[0].bees[0].assignedStructureID = hiveID
                    state.account.apiaries[0].bees[0].genes = Set(gene.map { [GeneID(rawValue: $0)] } ?? [])
                    let workers = state.account.apiaries[0].bees
                    let terms = GamePricing.honeycombTerms(count: count, workers: workers, tutorial: tutorial)
                    let before = savedResources(in: state)
                    let apiaryID = state.activeApiaryID
                    let hive = Hive()
                    hive.id = hiveID
                    let rewardID = UUID()
                    let model = StructureDetailsViewModel(
                        structure: hive, apiaryID: { apiaryID }, bees: { [] },
                        honeycombCost: { _ in terms.cost }, incubationCost: { Resources() },
                        honeycombDuration: { _ in terms.duration }, incubationDuration: { 15 },
                        send: { try GameReducer.reduce(state: &state, event: $0, tutorial: tutorial) },
                        now: { now }, makeID: { rewardID }
                    )
                    let offer = try XCTUnwrap(model.honeycombOffer(for: hive))
                    try model.startHoneycomb(in: hive)
                    guard case .hive(let result) = state.account.apiaries[0].structures[index].contents else { return XCTFail("Missing hive") }
                    let job = try XCTUnwrap(result.currentConstruction)
                    XCTAssertEqual(job.duration, offer.duration)
                    XCTAssertEqual(job.startDate, now)
                    XCTAssertEqual(job.endDate, now.addingTimeInterval(offer.duration))
                    XCTAssertEqual(job.reward.id, rewardID)
                    assertSpent(offer.cost, before: before, after: savedResources(in: state))
                }
            }
        }
    }

    @MainActor
    func testDisplayedIncubationOfferMatchesStartedJob() throws {
        let now = Date(timeIntervalSince1970: 100)
        for count in [0, 9, 10, 11] {
            for tutorial in [false, true] {
                for geneCount in [0, 2] {
                    var state = try fundedState(beeCount: count, geneCount: geneCount, at: now)
                    let index = try XCTUnwrap(state.account.apiaries[0].structures.firstIndex { $0.kind == .incubator })
                    let incubator = Incubator()
                    incubator.id = state.account.apiaries[0].structures[index].id
                    let apiaryID = state.activeApiaryID
                    let rewardID = UUID()
                    let before = savedResources(in: state)
                    let model = StructureDetailsViewModel(
                        structure: incubator, apiaryID: { apiaryID }, bees: { [] },
                        honeycombCost: { _ in Resources() },
                        incubationCost: { GamePricing.incubationCost(beeCount: count, tutorial: tutorial) },
                        honeycombDuration: { _ in 5 },
                        incubationDuration: { GameRules.incubationDuration(beeCount: count, unlockedGeneCount: geneCount) },
                        send: { try GameReducer.reduce(state: &state, event: $0, tutorial: tutorial) },
                        now: { now }, makeID: { rewardID }
                    )
                    let offer = try XCTUnwrap(model.incubationOffer)
                    try model.startIncubation(in: incubator)
                    guard case .incubator(let pending) = state.account.apiaries[0].structures[index].contents else { return XCTFail("Missing incubator") }
                    let job = try XCTUnwrap(pending)
                    XCTAssertEqual(job.duration, offer.duration)
                    XCTAssertEqual(job.startDate, now)
                    XCTAssertEqual(job.endDate, now.addingTimeInterval(offer.duration))
                    XCTAssertEqual(job.reward.id, rewardID)
                    XCTAssertEqual(job.reward.genes, state.account.unlockedGenes)
                    assertSpent(offer.cost, before: before, after: savedResources(in: state))
                    if count >= 9 && !tutorial {
                        XCTAssertEqual(StructureDetailsViewModel.costItems(offer.cost).count, 3)
                    }
                }
            }
        }
    }

    @MainActor
    func testFullApiaryHasNoIncubationOfferAndRejectsStart() throws {
        let now = Date(timeIntervalSince1970: 100)
        for tutorial in [false, true] {
            var state = try fundedState(beeCount: 12, geneCount: 2, at: now)
            let before = state
            let incubator = Incubator()
            incubator.id = try XCTUnwrap(state.account.apiaries[0].structures.first { $0.kind == .incubator }?.id)
            let apiaryID = state.activeApiaryID
            let model = StructureDetailsViewModel(
                structure: incubator, apiaryID: { apiaryID }, bees: { [] },
                honeycombCost: { _ in Resources() },
                incubationCost: { GamePricing.incubationCost(beeCount: 12, tutorial: tutorial) },
                honeycombDuration: { _ in 5 },
                incubationDuration: { GameRules.incubationDuration(beeCount: 12, unlockedGeneCount: 2) },
                send: { try GameReducer.reduce(state: &state, event: $0, tutorial: tutorial) }, now: { now }
            )
            XCTAssertNil(model.incubationOffer)
            XCTAssertThrowsError(try model.startIncubation(in: incubator)) { error in
                guard case GameRuleError.capacity = error else { return XCTFail("Expected capacity rejection") }
            }
            XCTAssertEqual(state, before)
        }
    }


    @MainActor
    func testJobOffersRejectInvalidPricesAndDurations() {
        let fields: [WritableKeyPath<Resources, Float>] = [\.money, \.honey, \.pollen, \.beeBread]
        for field in fields {
            for invalid in [-Float(1), .infinity, .nan] {
                var cost = Resources()
                cost[keyPath: field] = invalid
                XCTAssertNil(StructureDetailsViewModel.JobOffer(cost: cost, duration: 15))
            }
        }
        for duration in [-TimeInterval(1), .infinity, -.infinity, .nan] {
            XCTAssertNil(StructureDetailsViewModel.JobOffer(cost: Resources(), duration: duration))
        }
        XCTAssertNotNil(StructureDetailsViewModel.JobOffer(cost: Resources(), duration: 0))
        XCTAssertNotNil(StructureDetailsViewModel.JobOffer(cost: Resources(honey: 1_500, pollen: 3_000, beeBread: 3), duration: 3_600))
    }

    @MainActor
    func testCostItemsKeepEveryPositiveResourceAndItsIcon() {
        let items = StructureDetailsViewModel.costItems(Resources(money: 4, honey: 1_500, pollen: 3_000, beeBread: 3))
        XCTAssertEqual(items.map(\.name), ["Honey", "Pollen", "Bee bread", "Money"])
        XCTAssertEqual(items.map(\.amount), [1_500, 3_000, 3, 4])
        XCTAssertEqual(Array(items.prefix(3)).map(\.iconName), ["honeySymbol", "pollenSymbol", "beeBreadSymbol"])
        XCTAssertEqual(Set(items.map(\.id)).count, items.count)
        XCTAssertTrue(StructureDetailsViewModel.costItems(Resources()).isEmpty)
        XCTAssertTrue(StructureDetailsViewModel.costItems(Resources(money: -1, honey: .nan, pollen: .infinity, beeBread: 0)).isEmpty)
    }


    @MainActor
    func testCostAmountTextPreservesFractionalAndExtremePrices() throws {
        let parser = NumberFormatter()
        parser.locale = .current
        parser.numberStyle = .decimal
        parser.generatesDecimalNumbers = true
        let amounts: [Float] = [0, 0.001, 1.001, 1.00001, 99.999, 1_500, 12_345_678, .leastNonzeroMagnitude, .leastNormalMagnitude, .greatestFiniteMagnitude]
        for amount in amounts {
            let text = StructureDetailsViewModel.costAmountText(amount)
            let parsed = try XCTUnwrap(parser.number(from: text), "Could not parse price: \(text)")
            XCTAssertEqual(parsed.floatValue, amount, "Displayed price changed \(amount) to \(text)")
        }
        XCTAssertEqual(StructureDetailsViewModel.costAmountText(0), "0")
        for amount in [-Float(1), .infinity, -.infinity, .nan] {
            XCTAssertEqual(StructureDetailsViewModel.costAmountText(amount), "Unavailable")
        }
    }

    @MainActor
    func testDurationTextCoversUnitsRoundingAndInvalidValues() {
        let cases: [(TimeInterval, String)] = [
            (-1, "0s"), (0, "0s"), (0.01, "1s"), (59, "59s"), (59.1, "1m"),
            (60, "1m"), (61, "1m 1s"), (3_599, "59m 59s"), (3_600, "1h"),
            (3_601, "1h 1s"), (86_400, "1d"), (90_061, "1d 1h 1m 1s"),
            (31_536_000, "365d"), (.infinity, "Unavailable"), (-.infinity, "Unavailable"), (.nan, "Unavailable")
        ]
        for (duration, expected) in cases {
            XCTAssertEqual(StructureDetailsViewModel.durationText(duration), expected, "Duration: \(duration)")
        }
        let enormous = StructureDetailsViewModel.durationText(.greatestFiniteMagnitude)
        XCTAssertTrue(enormous.contains("d"))
        XCTAssertFalse(enormous.contains("Unavailable"))
        XCTAssertFalse(enormous.lowercased().contains("nan"))
        XCTAssertFalse(enormous.lowercased().contains("inf"))
    }

    private func fundedState(beeCount: Int, geneCount: Int, at now: Date) throws -> GameState {
        var state = NewGameState.make(at: now, makeID: UUID.init)
        state.account.apiaries[0].bees = (0..<beeCount).map { index in
            BeeState(id: UUID(), nickname: "Bee \(index)", genes: [], assignedStructureID: nil)
        }
        state.account.unlockedGenes = Set(["furI", "stripesI"].prefix(geneCount).map { GeneID(rawValue: $0) })
        let index = try XCTUnwrap(state.account.apiaries[0].structures.firstIndex { $0.kind == .honeyStorage })
        let resources = ResourceState(honey: 6_000, pollen: 6_000, beeBread: 100)
        state.account.apiaries[0].structures[index].contents = .storage(StorageState(containing: resources, maximum: resources))
        return state
    }

    private func savedResources(in state: GameState) -> ResourceState {
        state.account.apiaries[0].structures.reduce(into: ResourceState()) { total, structure in
            if case .storage(let storage) = structure.contents { total.add(storage.containing) }
        }
    }

    private func assertSpent(_ cost: Resources, before: ResourceState, after: ResourceState, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(before.money - after.money, cost.money, file: file, line: line)
        XCTAssertEqual(before.honey - after.honey, cost.honey, file: file, line: line)
        XCTAssertEqual(before.pollen - after.pollen, cost.pollen, file: file, line: line)
        XCTAssertEqual(before.beeBread - after.beeBread, cost.beeBread, file: file, line: line)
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
