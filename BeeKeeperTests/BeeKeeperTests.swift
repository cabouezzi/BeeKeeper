import XCTest
@testable import BeeKeeper

final class BeeKeeperTests: XCTestCase {
    @MainActor
    func testApiaryNameplateFitsAfterRenaming() {
        let sign = ApiaryNameplate()
        sign.configure(name: "Clover", maxWidth: 200, height: 42)
        let shortWidth = sign.calculateAccumulatedFrame().width
        sign.configure(name: String(repeating: "Wildflower ", count: 12), maxWidth: 200, height: 42)
        let longWidth = sign.calculateAccumulatedFrame().width
        XCTAssertGreaterThan(longWidth, shortWidth)
        XCTAssertLessThanOrEqual(longWidth, 202)
        sign.configure(name: "Clover", maxWidth: 200, height: 42)
        XCTAssertEqual(sign.calculateAccumulatedFrame().width, shortWidth, accuracy: 1)
    }

    @MainActor
    func testHUDButtonsRemainTappableAfterSetup() throws {
        let overlay = ApiaryOverlay(size: .zero)
        let buttons = [overlay.shopButton, overlay.evolutionButton, overlay.settingsButton, overlay.beesButton]
        var activated: [Int] = []
        for (index, button) in buttons.enumerated() {
            button.onTap { activated.append(index) }
        }

        for size in [CGSize(width: 568, height: 320), CGSize(width: 667, height: 375), CGSize(width: 874, height: 402)] {
            overlay.size = size
            overlay.setup()
            let left = [overlay.achievementsButton, overlay.tasksButton, overlay.mapButton, overlay.shopButton]
            let right = [overlay.beesButton, overlay.settingsButton, overlay.evolutionButton]
            for column in [left, right] {
                let visible = column.filter { $0.parent != nil }
                for (upper, lower) in zip(visible, visible.dropFirst()) {
                    XCTAssertEqual(upper.frame.midX, lower.frame.midX, accuracy: 1)
                    XCTAssertGreaterThanOrEqual(upper.frame.minY - lower.frame.maxY, 4)
                }
            }
            XCTAssertEqual(overlay.shopButton.frame.minY, overlay.evolutionButton.frame.minY, accuracy: 1)
            XCTAssertGreaterThanOrEqual(overlay.resources.calculateAccumulatedFrame().minY - overlay.beesButton.frame.maxY, 4)
            activated.removeAll()
            for button in buttons {
                let center = button.convert(CGPoint.zero, to: overlay)
                let hit = try XCTUnwrap(overlay.nodes(at: center).first(where: { $0.isUserInteractionEnabled }) as? SKButton)
                XCTAssertTrue(hit === button)
                hit.activate()
            }
            XCTAssertEqual(activated, Array(buttons.indices))
        }
    }

    @MainActor
    func testShopCategoriesKeepCatalogIdentityAndSelectTheDisplayedItem() {
        let catalog = [
            ShopItem(cost: Resources(honey: 10), product: { Hive() }),
            ShopItem(cost: Resources(honey: 20), product: { Daisy() }),
            ShopItem(cost: Resources(honey: 30), product: { Incubator() }),
            ShopItem(cost: Resources(honey: 40, pollen: 5, beeBread: 2), product: { Rose() })
        ]
        var resources = Resources(honey: 40, pollen: 5, beeBread: 1)
        var selectedItems: [ShopItem] = []
        let model = ShopViewModel(items: catalog, availableResources: { resources }, onSelectItem: { selectedItems.append($0) })

        XCTAssertEqual(model.items(in: .all).map { $0.offset }, [0, 1, 2, 3])
        XCTAssertEqual(model.items(in: .structures).map { $0.offset }, [0, 2])
        let flowers = model.items(in: .flowers)
        XCTAssertEqual(flowers.map { $0.offset }, [1, 3])
        guard flowers.count == 2 else { return }
        let rose = flowers[1].element
        XCTAssertTrue(rose.newProduct() is Rose)
        XCTAssertFalse(model.selectItem(rose))
        XCTAssertTrue(selectedItems.isEmpty)

        resources.beeBread = 2
        XCTAssertTrue(model.selectItem(rose))
        XCTAssertEqual(selectedItems.count, 1)
        XCTAssertTrue(selectedItems.first?.newProduct() is Rose)
        XCTAssertEqual(selectedItems.first?.cost, Resources(honey: 40, pollen: 5, beeBread: 2))
    }

    @MainActor
    func testShopRejectsSelectionWhenAnyResourceIsInsufficient() {
        let item = ShopItem(cost: Resources(honey: 100, pollen: 50), product: { Hive() })
        var selectedItems: [ShopItem] = []
        let model = ShopViewModel(
            items: [item],
            availableResources: { Resources(honey: 99, pollen: 500) },
            onSelectItem: { selectedItems.append($0) }
        )

        XCTAssertFalse(model.canSelect(item))
        XCTAssertFalse(model.selectItem(item))
        XCTAssertTrue(selectedItems.isEmpty)
    }

    @MainActor
    func testShopSelectsTheRequestedItemWhenResourcesExactlyMatchCost() {
        let item = ShopItem(cost: Resources(honey: 100, pollen: 50), product: { Hive() })
        let otherItem = ShopItem(cost: Resources(honey: 25), product: { Daisy() })
        var selectedItems: [ShopItem] = []
        let model = ShopViewModel(
            items: [otherItem, item],
            availableResources: { Resources(honey: 100, pollen: 50) },
            onSelectItem: { selectedItems.append($0) }
        )

        XCTAssertTrue(model.canSelect(item))
        XCTAssertTrue(model.selectItem(item))
        XCTAssertEqual(selectedItems.count, 1)
        XCTAssertEqual(selectedItems.first?.cost, item.cost)
        XCTAssertTrue(selectedItems.first?.newProduct() is Hive)
    }

    @MainActor
    func testShopRechecksResourcesAtSelectionAndAllowsLaterRecovery() {
        let item = ShopItem(cost: Resources(honey: 100, pollen: 50), product: { Hive() })
        var resources = Resources(honey: 100, pollen: 50)
        var selectedItems: [ShopItem] = []
        let model = ShopViewModel(
            items: [item],
            availableResources: { resources },
            onSelectItem: { selectedItems.append($0) }
        )

        XCTAssertTrue(model.canSelect(item))
        resources.pollen = 49
        XCTAssertFalse(model.selectItem(item))
        XCTAssertTrue(selectedItems.isEmpty)

        resources.pollen = 50
        XCTAssertTrue(model.canSelect(item))
        XCTAssertTrue(model.selectItem(item))
        XCTAssertEqual(selectedItems.count, 1)
        XCTAssertEqual(selectedItems.first?.cost, item.cost)
    }
}
