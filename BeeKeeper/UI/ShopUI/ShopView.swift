import SwiftUI
import SceneKit

struct ShopView: View {
    @Environment(\.universalDismiss) private var universalDismiss
    @Environment(\.playPopSound) private var playPopSound
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let viewModel: ShopViewModel
    @State private var selectedIndex = 0
    @State private var previewScenes: [Int: SCNScene] = [:]

    var body: some View {
        GameModal(title: "Shop", subtitle: "Choose a structure for your apiary.", icon: Image("hive"), dismiss: universalDismiss) { width in
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                if viewModel.items.isEmpty {
                    Text("No structures available.")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(18)
                } else {
                    let wide = width > 600 && !dynamicTypeSize.isAccessibilitySize
                    content(wide: wide)
                        .padding(wide ? 10 : 18)
                }
            }
        }
        .accessibilityIdentifier("shopPanel")
        .onAppear { preparePreview(at: selectedIndex) }
        .onChange(of: viewModel.items.count) { _, count in
            if selectedIndex >= count { selectedIndex = max(0, count - 1) }
            previewScenes.removeAll()
            preparePreview(at: selectedIndex)
        }
    }

    private func content(wide: Bool) -> some View {
        VStack(alignment: .leading, spacing: wide ? 8 : 14) {
            horizontalItemList
            if viewModel.items.indices.contains(selectedIndex) {
                itemDetails(viewModel.items[selectedIndex], wide: wide)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
    }

    private var horizontalItemList: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(Array(viewModel.items.enumerated()), id: \.offset) { index, item in
                    itemButton(index, item: item)
                }
            }
        }
        .scrollIndicators(.visible)
    }

    private func itemButton(_ index: Int, item: ShopItem) -> some View {
        Button {
            selectedIndex = index
            preparePreview(at: index)
            playPopSound()
        } label: {
            HStack {
                Text(item.name).bold()
                Spacer(minLength: 4)
                if selectedIndex == index {
                    Image(systemName: "checkmark.circle.fill").accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .padding(.horizontal, 10)
            .background { GameInsetPanel(cornerRadius: 12, color: selectedIndex == index ? GameColors.focusedSurface : GameColors.normalSurface) }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("shopItem-\(index)")
        .accessibilityAddTraits(selectedIndex == index ? .isSelected : [])
    }

    private func itemDetails(_ item: ShopItem, wide: Bool) -> some View {
        let layout = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 12))
                          : AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
        return layout {
            if let scene = previewScenes[selectedIndex] {
                ShopPreview(scene: scene)
                    .frame(width: wide ? 150 : nil, height: wide ? 130 : 155)
                    .frame(maxWidth: wide ? nil : .infinity)
                    .background { GameInsetPanel(cornerRadius: 14, color: GameColors.normalSurface) }
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .accessibilityLabel("\(item.name) preview")
            }
            VStack(alignment: .leading, spacing: wide ? 5 : 10) {
                Text(item.name).font(.headline)
                Text(item.description)
                    .font(.caption).fixedSize(horizontal: false, vertical: true)
                GameResourceCost(resources: item.cost)
                if !viewModel.canSelect(item) {
                    Text("Not enough resources")
                        .font(.caption).foregroundStyle(GameColors.secondaryForeground)
                }
                GameActionButton("Buy", enabled: viewModel.canSelect(item)) {
                    if viewModel.selectItem(item) { universalDismiss() }
                }
                .accessibilityIdentifier("shopPurchaseButton")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(wide ? 10 : 13)
        .background { GameInsetPanel() }
    }

    private func preparePreview(at index: Int) {
        guard viewModel.items.indices.contains(index), previewScenes[index] == nil,
              let scene = SCNScene(named: "ModelBase.scn") else { return }
        scene.background.contents = UIColor.clear
        scene.rootNode.childNode(withName: "BeeReference", recursively: true)?.isHidden = true
        let model = viewModel.items[index].newProduct()
        let height = Float((model.boundingBox.max - model.boundingBox.min).y)
        guard height > 0 else { return }
        let scale = min(6 / height, min(4 / Float(model.area.width), 4 / Float(model.area.height)))
        model.scale *= scale
        model.position = .zero
        scene.rootNode.addChildNode(model)
        previewScenes[index] = scene
    }
}

private struct ShopPreview: UIViewRepresentable {
    let scene: SCNScene

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        view.isOpaque = false
        view.backgroundColor = .clear
        view.autoenablesDefaultLighting = true
        view.isPlaying = false
        view.rendersContinuously = false
        view.scene = scene
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {
        if view.scene !== scene {
            view.scene = scene
        }
    }
}

#Preview {
    ShopView(viewModel: .init(items: [
        ShopItem(cost: Resources(honey: 100), product: { Hive() }),
        ShopItem(cost: Resources(pollen: 100), product: { Hive() })
    ], availableResources: { Resources() }))
}
