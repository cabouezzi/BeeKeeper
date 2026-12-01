//
//  EvolutionDetailsViewModel.swift
//  BeeKeeper
//
//  Created by Chaniel Abou-Ezzi on 6/18/25.
//

import Foundation
import Observation

@MainActor
@Observable
final class EvolutionDetailsViewModel {
    var gene: Gene
    var unlockedGenes: Set<Gene>
    @ObservationIgnored private let readResearchState: () -> EvolutionResearchManager.ResearchState
    @ObservationIgnored private let sendEvent: (GameEvent) throws -> Void
    @ObservationIgnored private let now: () -> Date

    init(
        activeResearch: TimedReward<Gene>?,
        unlockedGenes: Set<Gene>,
        researchState: @escaping () -> EvolutionResearchManager.ResearchState,
        sendEvent: @escaping (GameEvent) throws -> Void,
        now: @escaping () -> Date = Date.init
    ) {
        gene = activeResearch?.reward ?? .furI
        self.unlockedGenes = unlockedGenes
        readResearchState = researchState
        self.sendEvent = sendEvent
        self.now = now
    }

    var researchState: EvolutionResearchManager.ResearchState { readResearchState() }
    var isOwned: Bool { unlockedGenes.contains(gene) }

    func startResearch() throws {
        try sendEvent(.startResearch(gene: GeneID(rawValue: gene.rawValue), at: now()))
    }

    func claimResearch(_ reward: Gene) throws {
        try sendEvent(.claimResearch(at: now()))
        unlockedGenes.insert(reward)
    }
}
