//
//  ShopViewModel.swift
//  BeeKeeper
//
//  Created by Chaniel Abou-Ezzi on 6/21/25.
//

import Observation

@MainActor
@Observable
final class ShopViewModel {
    var items: [ShopItem]
    @ObservationIgnored private let availableResources: () -> Resources
    @ObservationIgnored var onSelectItem: (ShopItem) -> Void
    
    init(items: [ShopItem]? = nil, availableResources: @escaping () -> Resources, onSelectItem: @escaping (ShopItem) -> Void = { _ in }) {
        self.items = items
        ?? [
            ShopItem(kind: .hive),
            ShopItem(kind: .incubator),
            ShopItem(kind: .honeyStorage),
            ShopItem(kind: .pollenStorage),
            ShopItem(kind: .daisy),
            ShopItem(kind: .lavender),
            ShopItem(kind: .rose)
        ]
        self.availableResources = availableResources
        self.onSelectItem = onSelectItem
    }
    
    func items(in category: ShopCategory) -> [(offset: Int, element: ShopItem)] {
        Array(items.enumerated()).filter { category == .all || $0.element.category == category }
    }

    func canSelect(_ item: ShopItem) -> Bool {
        availableResources().canAfford(item.cost)
    }
    
    @discardableResult
    func selectItem(_ item: ShopItem) -> Bool {
        guard canSelect(item) else { return false }
        onSelectItem(item)
        return true
    }
}
