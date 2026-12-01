import SwiftUI
import SceneKit

struct ShopView: View {
    @Environment(\.universalDismiss) private var universalDismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let viewModel: ShopViewModel
    @State private var shown = false
    @State private var closing = false
    @State private var closeTask: Task<Void, Never>?
    @State private var previewScenes: [Int: SCNScene] = [:]
    @State private var visibleItems: Set<Int> = []
    @State private var recentItems: [Int] = []

    var body: some View {
        GeometryReader { geometry in
            let height = geometry.size.height * (dynamicTypeSize.isAccessibilitySize ? 0.9 : 0.75)
            ZStack(alignment: .bottom) {
                GameBackdrop(action: close)
                keeper(drawerHeight: height, containerHeight: geometry.size.height)
                drawer(height: height)
                    .allowsHitTesting(!closing)
                    .offset(y: reduceMotion ? 0 : (shown ? 0 : height + 24))
                    .opacity(shown ? 1 : 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(GameColors.foreground)
            .font(.system(.subheadline, design: .rounded))
            .accessibilityIdentifier("shopPanel")
            .onAppear {
                withAnimation(reduceMotion ? .easeOut(duration: 0.18) : .spring(response: 0.5, dampingFraction: 0.76)) {
                    shown = true
                }
            }
            .onDisappear { closeTask?.cancel() }
            .onChange(of: viewModel.items.count) { _, _ in
                previewScenes.removeAll()
                visibleItems.removeAll()
                recentItems.removeAll()
            }
        }
    }

    private func keeper(drawerHeight: CGFloat, containerHeight: CGFloat) -> some View {
        let keeperHeight = min(170, max(0, containerHeight - drawerHeight + 25))
        return VStack {
            Spacer()
            HStack {
                Spacer()
                Image("beekeeper")
                    .resizable().scaledToFit()
                    .frame(width: keeperHeight * 0.9, height: keeperHeight)
                    .rotationEffect(.degrees(shown && !reduceMotion ? -8 : 0), anchor: .bottom)
                    .offset(y: shown || reduceMotion ? 0 : 140)
                    .opacity(shown ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .padding(.trailing, 32)
            .padding(.bottom, max(0, drawerHeight - 35))
        }
        .allowsHitTesting(false)
    }

    private func drawer(height: CGFloat) -> some View {
        GamePanel(cornerRadius: 22) {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Image("hive").resizable().scaledToFit().frame(width: 28, height: 28)
                        .accessibilityHidden(true)
                    Text("Shop").font(.system(.headline, design: .rounded, weight: .heavy))
                    Spacer()
                    GameCloseButton(action: close)
                }
                .padding(.horizontal, 16).padding(.vertical, 3)
                Rectangle().fill(GameColors.separator).frame(height: 1)
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    if viewModel.items.isEmpty {
                        Text("No structures available.")
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        ScrollView(.horizontal) {
                            LazyHStack(alignment: .top, spacing: 10) {
                                ForEach(Array(viewModel.items.enumerated()), id: \.offset) { index, item in
                                    productCard(item, index: index, height: max(0, height - 70))
                                        .frame(width: dynamicTypeSize.isAccessibilitySize ? 280 : 205)
                                        .onAppear { showPreview(at: index) }
                                        .onDisappear { hidePreview(at: index) }
                                }
                            }
                            .padding(.horizontal, 12).padding(.vertical, 8)
                        }
                        .scrollIndicators(.visible)
                        .clipped()
                        .padding(.horizontal, 3)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(height: height)
    }

    private func productCard(_ item: ShopItem, index: Int, height: CGFloat) -> some View {
        ShopProductCard(
            item: item,
            index: index,
            height: height,
            scene: visibleItems.contains(index) ? previewScenes[index] : nil,
            enabled: viewModel.canSelect(item),
            purchase: {
                guard !closing else { return }
                if viewModel.selectItem(item) { close() }
            }
        )
    }

    private func showPreview(at index: Int) {
        visibleItems.insert(index)
        recentItems.removeAll { $0 == index }
        recentItems.append(index)
        guard previewScenes[index] == nil, viewModel.items.indices.contains(index),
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

    private func hidePreview(at index: Int) {
        visibleItems.remove(index)
        let retained = visibleItems.union(recentItems.suffix(2))
        previewScenes = previewScenes.filter { retained.contains($0.key) }
    }

    private func close() {
        guard !closing else { return }
        closing = true
        withAnimation(reduceMotion ? .easeIn(duration: 0.18) : .easeIn(duration: 0.32)) {
            shown = false
        }
        closeTask = Task { @MainActor in
            do { try await Task.sleep(nanoseconds: reduceMotion ? 180_000_000 : 320_000_000) }
            catch { return }
            guard !Task.isCancelled else { return }
            universalDismiss()
        }
    }
}

private struct ShopProductCard: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let item: ShopItem
    let index: Int
    let height: CGFloat
    let scene: SCNScene?
    let enabled: Bool
    let purchase: () -> Void
    @State private var showDescription = false

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize || needsExtraSpace {
                ScrollView { cardContents.frame(minHeight: height) }
            } else {
                cardContents.frame(height: height)
            }
        }
        .frame(height: height)
        .background { GameInsetPanel(cornerRadius: 16) }
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .accessibilityIdentifier("shopItem-\(index)")
    }

    private var needsExtraSpace: Bool {
        let costs = GameResourceCost.items(item.cost)
        return costs.count > 3 || costs.contains { GameResourceCost.amountText($0.amount).count > 12 }
    }

    private var cardContents: some View {
        VStack(spacing: 3) {
            HStack(spacing: 2) {
                Text(item.name).font(.system(.subheadline, design: .rounded, weight: .heavy))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button { showDescription.toggle() } label: {
                    Image(systemName: showDescription ? "photo" : "info.circle")
                        .font(.system(size: 16, weight: .bold))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(showDescription ? "Show preview" : "Show details")
            }
            Group {
                if showDescription {
                    ScrollView {
                        Text(item.description).font(.caption)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else if let scene {
                    ShopPreview(scene: scene)
                        .accessibilityLabel("\(item.name) preview")
                } else {
                    Color.clear
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .frame(minHeight: 35)
            .background { GameInsetPanel(cornerRadius: 10, color: GameColors.normalSurface) }
            .clipShape(RoundedRectangle(cornerRadius: 10))
            GameResourceCost(resources: item.cost, compact: true)
            GameActionButton("Buy", enabled: enabled, action: purchase)
                .accessibilityIdentifier("shopPurchaseButton-\(index)")
        }
        .padding(8)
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
        if view.scene !== scene { view.scene = scene }
    }
}

#Preview {
    ShopView(viewModel: .init(items: [
        ShopItem(cost: Resources(honey: 100), product: { Hive() }),
        ShopItem(cost: Resources(pollen: 100), product: { Hive() })
    ], availableResources: { Resources() }))
}
