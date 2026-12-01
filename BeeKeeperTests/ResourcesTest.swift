//
//  ResourcesTest.swift
//  BeeKeeperTests
//
//  Created by Chaniel Ezzi on 9/15/23.
//

import XCTest
@testable import BeeKeeper

final class ResourcesTest: XCTestCase {
    @MainActor
    func testShopCatalogCostsMatchPurchaseRules() {
        let model = ShopViewModel(availableResources: { Resources() })
        let kinds: [StructureKind] = [.hive, .incubator, .honeyStorage, .pollenStorage, .daisy, .lavender, .rose]
        XCTAssertEqual(model.items.count, kinds.count)
        guard model.items.count == kinds.count else { return }
        for (item, kind) in zip(model.items, kinds) {
            let cost = GameRules.structureCost(kind)
            XCTAssertEqual(item.cost, Resources(money: cost.money, honey: cost.honey, pollen: cost.pollen, beeBread: cost.beeBread))
        }
        XCTAssertTrue(model.items[0].newProduct() is Hive)
        XCTAssertTrue(model.items[1].newProduct() is Incubator)
        XCTAssertTrue(model.items[2].newProduct() is HoneyStorage)
        XCTAssertTrue(model.items[3].newProduct() is PollenStorage)
        XCTAssertTrue(model.items[4].newProduct() is Daisy)
        XCTAssertTrue(model.items[5].newProduct() is Lavender)
        XCTAssertTrue(model.items[6].newProduct() is Rose)
    }

    @MainActor
    func testShopUsesCurrentInjectedResources() {
        var resources = Resources(honey: 99, pollen: 50)
        let item = ShopItem(cost: Resources(honey: 100, pollen: 50), product: { Hive() })
        let model = ShopViewModel(items: [item], availableResources: { resources })

        XCTAssertFalse(model.canSelect(item))
        resources.honey = 100
        XCTAssertTrue(model.canSelect(item))
    }

    func testAdd() {
        
    }
    
    func testSubtract() {
        
    }
    
    func testCanAfford() {
        
    }
    
    func testIsEmpty() {
        
    }
    
    func testFill() {
        
    }
}
