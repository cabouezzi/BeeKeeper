import Foundation

enum NewGameState {
    static func make(at date: Date, makeID: () -> UUID) -> GameState {
        let accountID = makeID()
        let apiaryID = makeID()
        let hive = GameRules.makeStructure(kind: .hive, id: makeID(), area: GridRect(x: 0, y: 0, width: 2, height: 2), at: date)
        let honeyStorage = GameRules.makeStructure(kind: .honeyStorage, id: makeID(), area: GridRect(x: 2, y: 0, width: 3, height: 3), at: date)
        let pollenStorage = GameRules.makeStructure(kind: .pollenStorage, id: makeID(), area: GridRect(x: 2, y: 3, width: 3, height: 3), at: date)
        let incubator = GameRules.makeStructure(kind: .incubator, id: makeID(), area: GridRect(x: 0, y: 6, width: 4, height: 4), at: date)
        let flower = GameRules.makeStructure(kind: .daisy, id: makeID(), area: GridRect(x: -4, y: 0, width: 1, height: 1), at: date)
        let genetics = [
            ["stripesI"], ["stripesII"], ["stripesIII", "stripesII"],
            ["stingerII"], ["stingerIII"], ["furII", "stingerIII", "stripesII"]
        ]
        let bees = genetics.enumerated().map { index, genes in
            BeeState(id: makeID(), nickname: makeID().uuidString,
                     genes: Set(genes.map { GeneID(rawValue: $0) }),
                     assignedStructureID: index == 0 ? flower.id : nil)
        }
        let apiary = ApiaryState(id: apiaryID, lastSimulatedAt: date, wildBeeCount: 1000,
                                  wildGenePool: [:], bees: bees,
                                  structures: [hive, honeyStorage, pollenStorage, incubator, flower])
        let account = AccountState(id: accountID, name: "The Apiary", apiaries: [apiary],
                                   unlockedGenes: [], activeResearch: nil)
        return GameState(account: account, activeApiaryID: apiaryID)
    }
}
