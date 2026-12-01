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
    @ObservationIgnored private let readHoneycombDuration: (Hive) -> TimeInterval
    @ObservationIgnored private let readIncubationDuration: () -> TimeInterval
    @ObservationIgnored private let send: (GameEvent) throws -> Void
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let makeID: () -> UUID

    init(
        structure: Structure,
        apiaryID: @escaping () -> UUID,
        bees: @escaping () -> [Bee],
        honeycombCost: @escaping (Hive) -> Resources,
        incubationCost: @escaping () -> Resources,
        honeycombDuration: @escaping (Hive) -> TimeInterval,
        incubationDuration: @escaping () -> TimeInterval,
        send: @escaping (GameEvent) throws -> Void,
        now: @escaping () -> Date = Date.init,
        makeID: @escaping () -> UUID = UUID.init
    ) {
        self.structure = structure
        readApiaryID = apiaryID
        readBees = bees
        readHoneycombCost = honeycombCost
        readIncubationCost = incubationCost
        readHoneycombDuration = honeycombDuration
        readIncubationDuration = incubationDuration
        self.send = send
        self.now = now
        self.makeID = makeID
    }

    var bees: [Bee] { readBees() }
    var incubationCost: Resources { readIncubationCost() }
    var incubationDuration: TimeInterval { readIncubationDuration() }
    var incubationOffer: JobOffer? { JobOffer(cost: incubationCost, duration: incubationDuration) }

    func honeycombCost(for hive: Hive) -> Resources { readHoneycombCost(hive) }
    func honeycombDuration(for hive: Hive) -> TimeInterval { readHoneycombDuration(hive) }
    func honeycombOffer(for hive: Hive) -> JobOffer? {
        JobOffer(cost: honeycombCost(for: hive), duration: honeycombDuration(for: hive))
    }

    struct JobOffer {
        let cost: Resources
        let duration: TimeInterval

        init?(cost: Resources, duration: TimeInterval) {
            let amounts = [cost.money, cost.honey, cost.pollen, cost.beeBread]
            guard amounts.allSatisfy({ $0.isFinite && $0 >= 0 }), duration.isFinite, duration >= 0 else { return nil }
            self.cost = cost
            self.duration = duration
        }
    }

    struct CostItem: Identifiable, Equatable {
        let name: String
        let iconName: String
        let amount: Float
        var id: String { name }
    }

    static func costItems(_ cost: Resources) -> [CostItem] {
        [
            CostItem(name: "Honey", iconName: "honeySymbol", amount: cost.honey),
            CostItem(name: "Pollen", iconName: "pollenSymbol", amount: cost.pollen),
            CostItem(name: "Bee bread", iconName: "beeBreadSymbol", amount: cost.beeBread),
            CostItem(name: "Money", iconName: "honeySymbol", amount: cost.money)
        ].filter { $0.amount.isFinite && $0.amount > 0 }
    }

    static func costAmountText(_ amount: Float) -> String {
        guard amount.isFinite, amount >= 0,
              let decimal = Decimal(string: String(amount), locale: Locale(identifier: "en_US_POSIX")) else {
            return "Unavailable"
        }
        return decimal.formatted(.number.precision(.significantDigits(1...38)))
    }

    static func durationText(_ duration: TimeInterval) -> String {
        guard duration.isFinite else { return "Unavailable" }
        var remaining = max(0, duration).rounded(.up)
        let units: [(TimeInterval, String)] = [(86400, "d"), (3600, "h"), (60, "m"), (1, "s")]
        var parts: [String] = []
        for (seconds, suffix) in units {
            let amount = floor(remaining / seconds)
            remaining = remaining.truncatingRemainder(dividingBy: seconds)
            if amount > 0 {
                parts.append(amount.formatted(.number.precision(.fractionLength(0))) + suffix)
            }
        }
        return parts.isEmpty ? "0s" : parts.joined(separator: " ")
    }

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
