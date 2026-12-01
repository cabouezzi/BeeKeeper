import SwiftUI
import SceneKit
import simd

struct ShopView: View {
    @Environment(\.universalDismiss) private var universalDismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let viewModel: ShopViewModel
    @State private var shown = false
    @State private var closing = false
    @State private var closeTask: Task<Void, Never>?
    @State private var category: ShopCategory = .all
    @State private var previewScenes: [Int: SCNScene] = [:]
    @State private var visibleItems: Set<Int> = []
    @State private var recentItems: [Int] = []

    var body: some View {
        GeometryReader { geometry in
            let shelfHeight = geometry.size.height * (dynamicTypeSize.isAccessibilitySize ? 0.8 : 0.55)
            ZStack(alignment: .bottom) {
                GameBackdrop(action: close)
                keeper(shelfHeight: shelfHeight, containerHeight: geometry.size.height)
                shelf(height: shelfHeight)
                    .allowsHitTesting(!closing)
                    .offset(y: reduceMotion ? 0 : (shown ? 0 : shelfHeight + 60))
                    .opacity(shown ? 1 : 0)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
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

    private func keeper(shelfHeight: CGFloat, containerHeight: CGFloat) -> some View {
        let height = min(280, max(0, containerHeight - shelfHeight + 55))
        return VStack {
            Spacer()
            HStack {
                Spacer()
                Image("beekeeper").resizable().scaledToFit()
                    .frame(width: height * 0.9, height: height)
                    .rotationEffect(.degrees(shown && !reduceMotion ? -8 : 0), anchor: .bottom)
                    .offset(y: shown || reduceMotion ? 0 : 140)
                    .opacity(shown ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .padding(.trailing, 70)
            .padding(.bottom, max(0, shelfHeight - 45))
        }
        .allowsHitTesting(false)
    }

    private func shelf(height: CGFloat) -> some View {
        VStack(spacing: 0) {
            tabs
            shelfBody(height: height)
        }
    }

    private func shelfBody(height: CGFloat) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let products = viewModel.items(in: category)
            if products.isEmpty {
                Text("No items in this category.")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 8) {
                        ForEach(products, id: \.offset) { index, item in
                            productCard(item, index: index, height: max(0, height - 16))
                                .frame(width: dynamicTypeSize.isAccessibilitySize ? 250 : 180)
                                .onAppear { showPreview(at: index) }
                                .onDisappear { hidePreview(at: index) }
                        }
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                }
                .scrollIndicators(.visible)
                .clipped()
                .id(category)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .background { GameColors.background.ignoresSafeArea(edges: [.horizontal, .bottom]) }
        .overlay(alignment: .top) {
            Rectangle().fill(GameColors.insetOutline)
                .frame(height: 4).ignoresSafeArea(edges: .horizontal)
        }
    }

    private var tabs: some View {
        HStack(alignment: .bottom, spacing: 5) {
            ForEach(ShopCategory.allCases, id: \.self) { option in
                Button {
                    category = option
                } label: {
                    Text(option.rawValue)
                        .font(.system(.caption, design: .rounded, weight: .heavy))
                        .padding(.horizontal, 10)
                        .frame(minHeight: 44)
                        .background(category == option ? GameColors.background : GameColors.disabledSurface)
                        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 12, topTrailingRadius: 12))
                        .overlay {
                            UnevenRoundedRectangle(topLeadingRadius: 12, topTrailingRadius: 12)
                                .strokeBorder(GameColors.outline, lineWidth: 2)
                        }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(category == option ? .isSelected : [])
                .accessibilityIdentifier("shopCategory-\(option.rawValue.lowercased())")
            }
            Spacer(minLength: 0)
            Button(action: close) {
                Image(systemName: "xmark").font(.system(size: 18, weight: .heavy))
                    .frame(width: 44, height: 44)
                    .background(GameColors.primaryButton, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(GameColors.outline, lineWidth: 2))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
            .accessibilityIdentifier("gamePanelClose")
        }
        .padding(.horizontal, 12)
    }

    private func productCard(_ item: ShopItem, index: Int, height: CGFloat) -> some View {
        ShopProductCard(item: item, index: index, height: height,
                        scene: visibleItems.contains(index) ? previewScenes[index] : nil,
                        enabled: viewModel.canSelect(item)) {
            guard !closing else { return }
            if viewModel.selectItem(item) { close() }
        }
    }

    private func showPreview(at index: Int) {
        visibleItems.insert(index)
        recentItems.removeAll { $0 == index }
        recentItems.append(index)
        guard previewScenes[index] == nil, viewModel.items.indices.contains(index),
              let scene = SCNScene(named: "ModelBase.scn") else { return }
        scene.background.contents = UIColor.clear
        scene.rootNode.childNode(withName: "BeeReference", recursively: true)?.isHidden = true
        scene.rootNode.childNode(withName: "Island", recursively: true)?.isHidden = true
        let model = viewModel.items[index].newProduct()
        let height = Float((model.boundingBox.max - model.boundingBox.min).y)
        guard height > 0 else { return }
        let scale = min(6 / height, min(4 / Float(max(1, model.area.width)), 4 / Float(max(1, model.area.height))))
        model.scale *= scale
        model.name = "shopPreviewModel"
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
                ScrollView { contents.frame(minHeight: height) }
            } else {
                contents.frame(height: height)
            }
        }
        .frame(height: height)
        .background(GameColors.normalSurface)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(GameColors.insetOutline, lineWidth: 2))
        .accessibilityIdentifier("shopItem-\(index)")
    }

    private var needsExtraSpace: Bool {
        let costs = GameResourceCost.items(item.cost)
        return costs.count > 3 || costs.contains { GameResourceCost.amountText($0.amount).count > 12 }
    }

    private var contents: some View {
        VStack(spacing: 0) {
            Text(item.name).font(.system(.caption, design: .rounded, weight: .heavy))
                .frame(maxWidth: .infinity, minHeight: 26)
                .fixedSize(horizontal: false, vertical: true)
                .background(GameColors.primaryButtonTop)
            ZStack(alignment: .topTrailing) {
                Group {
                    if showDescription {
                        ScrollView {
                            Text(item.description).font(.caption)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(8)
                        }
                    } else if let scene {
                        ShopPreview(scene: scene).accessibilityLabel("\(item.name) preview")
                    } else {
                        Color.clear
                    }
                }
                Button { showDescription.toggle() } label: {
                    Image(systemName: showDescription ? "photo" : "info.circle")
                        .font(.system(size: 15, weight: .bold))
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(showDescription ? "Show preview" : "Show details")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .frame(minHeight: 45)
            .background(GameColors.highlight.opacity(0.22))
            Button(action: purchase) {
                GameResourceCost(resources: item.cost, compact: true)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .padding(.horizontal, 5)
                    .background(enabled ? GameColors.primaryButton : GameColors.disabledSurface)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!enabled)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(purchaseLabel)
            .accessibilityHint(enabled ? "" : "Not enough resources")
            .accessibilityIdentifier("shopPurchaseButton-\(index)")
        }
    }

    private var purchaseLabel: String {
        let costs = GameResourceCost.items(item.cost)
        let price = costs.isEmpty ? "Free" : costs.map { "\($0.name) \(GameResourceCost.amountText($0.amount))" }.joined(separator: ", ")
        return "Buy \(item.name), \(price)"
    }
}

private struct ShopPreview: UIViewRepresentable {
    let scene: SCNScene

    func makeUIView(context: Context) -> ShopPreviewView {
        let view = ShopPreviewView()
        view.isOpaque = false
        view.backgroundColor = .clear
        view.autoenablesDefaultLighting = true
        view.isPlaying = false
        view.rendersContinuously = false
        view.scene = scene
        return view
    }

    func updateUIView(_ view: ShopPreviewView, context: Context) {
        if view.scene !== scene { view.scene = scene }
        view.setNeedsLayout()
    }
}

private final class ShopPreviewView: SCNView {
    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0, let scene,
              let model = scene.rootNode.childNode(withName: "shopPreviewModel", recursively: true),
              let camera = scene.rootNode.childNode(withName: "camera", recursively: true),
              let lens = camera.camera else { return }
        let box = model.boundingBox
        var minimum = SIMD3<Double>(repeating: .greatestFiniteMagnitude)
        var maximum = SIMD3<Double>(repeating: -.greatestFiniteMagnitude)
        for x in [box.min.x, box.max.x] {
            for y in [box.min.y, box.max.y] {
                for z in [box.min.z, box.max.z] {
                    let point = model.convertPosition(SCNVector3(x, y, z), to: scene.rootNode)
                    let value = SIMD3(Double(point.x), Double(point.y), Double(point.z))
                    minimum = simd_min(minimum, value)
                    maximum = simd_max(maximum, value)
                }
            }
        }
        let center = (minimum + maximum) / 2
        let radius = max(simd_length(maximum - minimum) / 2, 0.01)
        let aspect = Double(bounds.width / bounds.height)
        lens.usesOrthographicProjection = true
        lens.orthographicScale = radius * 1.1 / min(1, aspect)
        lens.zFar = max(100, radius * 10)
        let distance = max(10, radius * 4)
        let direction = simd_normalize(SIMD3<Double>(-7.019, 5.995, 7.197))
        let position = center + direction * distance
        camera.position = SCNVector3(Float(position.x), Float(position.y), Float(position.z))
        camera.look(at: SCNVector3(Float(center.x), Float(center.y), Float(center.z)))
        pointOfView = camera
    }
}

#Preview {
    ShopView(viewModel: .init(items: [
        ShopItem(cost: Resources(honey: 100), product: { Hive() }),
        ShopItem(cost: Resources(pollen: 100), product: { Hive() })
    ], availableResources: { Resources() }))
}
