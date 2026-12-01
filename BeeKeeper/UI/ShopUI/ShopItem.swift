//
//  ShopItem.swift
//  BeeKeeper
//
//  Created by Chaniel Ezzi on 10/8/23.
//

import Foundation

struct ShopItem {
    let name: String
    let description: String
    let cost: Resources
    let newProduct: () -> Structure

    init(kind: StructureKind) {
        let product: () -> Structure
        switch kind {
        case .hive: product = { Hive() }
        case .incubator: product = { Incubator() }
        case .honeyStorage: product = { HoneyStorage() }
        case .pollenStorage: product = { PollenStorage() }
        case .daisy: product = { Daisy() }
        case .lavender: product = { Lavender() }
        case .rose: product = { Rose() }
        }
        let value = GameRules.structureCost(kind)
        self.init(cost: Resources(money: value.money, honey: value.honey, pollen: value.pollen, beeBread: value.beeBread), product: product)
    }
    
    init(cost: Resources, product: @escaping () -> Structure) {
        let test = product()
        self.name = test.name ?? "None"
        self.description = test.details
        self.cost = cost
        self.newProduct = product
    }
}
