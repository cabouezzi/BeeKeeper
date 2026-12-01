//
//  GeneTests.swift
//  BeeKeeperTests
//
//  Created by Chaniel Ezzi on 11/27/23.
//

import XCTest
@testable import BeeKeeper

final class GeneTests: XCTestCase {

    func testGeneDisplayCostsMatchResearchRules() throws {
        for gene in Gene.allCases {
            let rule = try XCTUnwrap(GameRules.geneRule(GeneID(rawValue: gene.rawValue)))
            let cost = try XCTUnwrap(gene.cost)
            XCTAssertEqual(cost, Resources(money: rule.cost.money, honey: rule.cost.honey, pollen: rule.cost.pollen, beeBread: rule.cost.beeBread), "Mismatch for \(gene.rawValue)")
        }
    }

    @MainActor
    func testEvolutionDetailsUseInjectedResearchAndGenes() {
        let research = TimedReward(duration: 60, reward: Gene.enzymesI)
        let active = EvolutionDetailsViewModel(activeResearch: research, unlockedGenes: [.furI], researchState: { .researching(research) }, sendEvent: { _ in })
        XCTAssertEqual(active.gene, .enzymesI)
        XCTAssertEqual(active.unlockedGenes, [.furI])

        let idle = EvolutionDetailsViewModel(activeResearch: nil, unlockedGenes: [], researchState: { .idle }, sendEvent: { _ in })
        XCTAssertEqual(idle.gene, .furI)
        XCTAssertTrue(idle.unlockedGenes.isEmpty)
    }

    @MainActor
    func testEvolutionDetailsSendEventsAndUpdateAfterClaim() throws {
        let date = Date(timeIntervalSince1970: 100)
        var events: [GameEvent] = []
        let model = EvolutionDetailsViewModel(
            activeResearch: nil,
            unlockedGenes: [],
            researchState: { .idle },
            sendEvent: { events.append($0) },
            now: { date }
        )
        XCTAssertFalse(model.isOwned)
        try model.startResearch()
        guard let first = events.first, case .startResearch(let gene, let time) = first else { return XCTFail("Missing research event") }
        XCTAssertEqual(gene.rawValue, Gene.furI.rawValue)
        XCTAssertEqual(time, date)
        try model.claimResearch(.furI)
        guard let last = events.last, case .claimResearch(let claimTime) = last else { return XCTFail("Missing claim event") }
        XCTAssertEqual(claimTime, date)
        XCTAssertTrue(model.isOwned)
    }

    @MainActor
    func testFailedResearchClaimDoesNotUnlockGene() {
        let model = EvolutionDetailsViewModel(
            activeResearch: nil,
            unlockedGenes: [],
            researchState: { .idle },
            sendEvent: { _ in throw GameRuleError.jobIncomplete }
        )
        XCTAssertThrowsError(try model.claimResearch(.furI))
        XCTAssertFalse(model.isOwned)
    }

    override func setUpWithError() throws {
        // Put setup code here. This method is called before the invocation of each test method in the class.
    }

    override func tearDownWithError() throws {
        // Put teardown code here. This method is called after the invocation of each test method in the class.
    }

    func testExample() throws {
        // This is an example of a functional test case.
        // Use XCTAssert and related functions to verify your tests produce the correct results.
        // Any test you write for XCTest can be annotated as throws and async.
        // Mark your test throws to produce an unexpected failure when your test encounters an uncaught error.
        // Mark your test async to allow awaiting for asynchronous code to complete. Check the results with assertions afterwards.
    }

    func testPerformanceExample() throws {
        // This is an example of a performance test case.
        self.measure {
            // Put the code you want to measure the time of here.
        }
    }
    
    func testGeneNetworkHasTopologicalOrdering() throws {
        XCTAssert(GeneNetwork.shared.isValidTopologicalOrdering())
    }
}
