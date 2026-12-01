//
//  StructureDetailsViewModel.swift
//  BeeKeeper
//
//  Created by Chaniel Abou-Ezzi on 6/17/25.
//

import Combine
import Foundation
import Observation

@MainActor
@Observable
final class StructureDetailsViewModel {
    let structure: Structure
    @ObservationIgnored let didBuildHoneycomb = PassthroughSubject<Void, Never>()
    @ObservationIgnored private let readApiaryID: () -> UUID
    @ObservationIgnored private let readBees: () -> [Bee]
    @ObservationIgnored private let readHoneycombCost: (Hive) -> Resources
    @ObservationIgnored private let readIncubationCost: () -> Resources
    @ObservationIgnored private let send: (GameEvent) throws -> Void
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let makeID: () -> UUID

    init(
        structure: Structure,
        apiaryID: @escaping () -> UUID,
        bees: @escaping () -> [Bee],
        honeycombCost: @escaping (Hive) -> Resources,
        incubationCost: @escaping () -> Resources,
        send: @escaping (GameEvent) throws -> Void,
        now: @escaping () -> Date = Date.init,
        makeID: @escaping () -> UUID = UUID.init
    ) {
        self.structure = structure
        readApiaryID = apiaryID
        readBees = bees
        readHoneycombCost = honeycombCost
        readIncubationCost = incubationCost
        self.send = send
        self.now = now
        self.makeID = makeID
    }

    var bees: [Bee] { readBees() }
    var incubationCost: Resources { readIncubationCost() }

    func honeycombCost(for hive: Hive) -> Resources { readHoneycombCost(hive) }

    func startHoneycomb(in hive: Hive) throws {
        try send(.startHoneycomb(apiaryID: readApiaryID(), hiveID: hive.id, honeycombID: makeID(), at: now()))
    }

    func claimHoneycomb(in hive: Hive) throws {
        try send(.claimHoneycomb(apiaryID: readApiaryID(), hiveID: hive.id, at: now()))
        didBuildHoneycomb.send(())
    }

    func startIncubation(in incubator: Incubator) throws {
        try send(.startIncubation(apiaryID: readApiaryID(), structureID: incubator.id, beeID: makeID(), at: now()))
    }

    func assign(_ bee: Bee) throws {
        try send(.assignBee(apiaryID: readApiaryID(), beeID: bee.id, structureID: structure.id))
    }

    func hatchBee(in incubator: Incubator, name: String) throws {
        try send(.hatchBee(apiaryID: readApiaryID(), structureID: incubator.id, name: name, at: now()))
    }
}
