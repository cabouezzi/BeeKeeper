//
//  EvolutionGeneDataSource.swift
//  BeeKeeper
//
//  Created by Chaniel Ezzi on 1/27/24.
//

import Foundation

final class EvolutionResearchManager {
    enum ResearchState {
        case idle
        case researching(_ research: TimedReward<Gene>)
        case completed(_ research: TimedReward<Gene>)
    }
    
    static let shared = EvolutionResearchManager()

    var researchState: ResearchState {
        if let research = currentResearch {
            return research.isComplete ? .completed(research) : .researching(research)
        } else {
            return .idle
        }
    }
    
    var currentResearch: TimedReward<Gene>? {
        GameManager.shared.account.activeResearch
    }
    
    private init() {
        
    }
    
}
