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
                shelf(height: shelfHeight, safeAreaInsets: geometry.safeAreaInsets)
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
                    .scaleEffect(x: -1, y: 1)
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

    private func shelf(height: CGFloat, safeAreaInsets: EdgeInsets) -> some View {
        VStack(spacing: 0) {
            tabs
            shelfBody(height: height, safeAreaInsets: safeAreaInsets)
        }
        .backgroundPreferenceValue(ShopSelectedTabKey.self) { anchor in
            GeometryReader { geometry in
                if let anchor {
                    let selected = geometry[anchor]
                    GameWoodSurface()
                        .mask {
                            Path { path in
                                path.addPath(UnevenRoundedRectangle(topLeadingRadius: 14, topTrailingRadius: 14).path(in: selected))
                                path.addRect(CGRect(x: 0, y: selected.maxY,
                                                    width: geometry.size.width,
                                                    height: geometry.size.height - selected.maxY))
                            }
                        }
                }
            }
            .ignoresSafeArea(edges: [.horizontal, .bottom])
            .allowsHitTesting(false)
        }
        .overlayPreferenceValue(ShopSelectedTabKey.self) { anchor in
            GeometryReader { geometry in
                if let anchor {
                    let selected = geometry[anchor]
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: selected.maxY))
                        path.addLine(to: CGPoint(x: selected.minX + 1.25, y: selected.maxY))
                        path.move(to: CGPoint(x: selected.maxX - 1.25, y: selected.maxY))
                        path.addLine(to: CGPoint(x: geometry.size.width, y: selected.maxY))
                    }
                    .stroke(GameColors.insetOutline, lineWidth: 4)
                }
            }
            .ignoresSafeArea(edges: .horizontal)
            .allowsHitTesting(false)
        }
    }

    private func shelfBody(height: CGFloat, safeAreaInsets: EdgeInsets) -> some View {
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
                                .frame(width: dynamicTypeSize.isAccessibilitySize ? 250 : 200)
                                .onAppear { showPreview(at: index) }
                                .onDisappear { hidePreview(at: index) }
                        }
                    }
                    .padding(.leading, safeAreaInsets.leading + 12)
                    .padding(.trailing, safeAreaInsets.trailing + 12)
                    .padding(.vertical, 8)
                }
                .scrollIndicators(.visible)
                .clipped()
                .padding(.leading, -safeAreaInsets.leading)
                .padding(.trailing, -safeAreaInsets.trailing)
                .id(category)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
    }

    private var tabs: some View {
        HStack(alignment: .bottom, spacing: 5) {
            ForEach(ShopCategory.allCases, id: \.self) { option in
                Button {
                    category = option
                } label: {
                    categoryIcon(option)
                        .renderingMode(.template)
                        .resizable().scaledToFit()
                        .frame(width: 24, height: 24)
                        .frame(width: 44, height: 44)
                        .foregroundStyle(category == option ? GameColors.foreground : GameColors.secondaryForeground)
                        .background {
                            UnevenRoundedRectangle(topLeadingRadius: 14, topTrailingRadius: 14)
                                .fill(.clear)
                                .background {
                                    if category != option {
                                        GameWoodSurface()
                                            .overlay(GameColors.normalSurface.opacity(0.5))
                                            .clipShape(UnevenRoundedRectangle(topLeadingRadius: 14, topTrailingRadius: 14))
                                    }
                                }
                                .overlay {
                                    if category == option {
                                        ShopOpenTabOutline().stroke(GameColors.outline, lineWidth: 2.5)
                                    } else {
                                        UnevenRoundedRectangle(topLeadingRadius: 14, topTrailingRadius: 14)
                                            .strokeBorder(GameColors.outline, lineWidth: 2.5)
                                    }
                                }
                        }
                        .accessibilityHidden(true)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(option.rawValue)
                .accessibilityAddTraits(category == option ? .isSelected : [])
                .accessibilityIdentifier("shopCategory-\(option.rawValue.lowercased())")
                .anchorPreference(key: ShopSelectedTabKey.self, value: .bounds) { bounds in
                    category == option ? bounds : nil
                }
            }
            Spacer(minLength: 0)
            GameCloseButton(action: close)
                .frame(width: 44, height: 44, alignment: .top)
        }
        .padding(.horizontal, 12)
    }

    private func categoryIcon(_ option: ShopCategory) -> Image {
        switch option {
        case .all: return Image(systemName: "square.grid.2x2.fill")
        case .structures: return Image("hive")
        case .flowers: return Image("flower")
        }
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

private struct ShopSelectedTabKey: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? { nil }

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        if let next = nextValue() { value = next }
    }
}

private struct ShopOpenTabOutline: Shape {
    func path(in rect: CGRect) -> Path {
        let inset: CGFloat = 1.25
        let radius: CGFloat = 14
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + inset, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + inset, y: rect.minY + radius))
        path.addQuadCurve(to: CGPoint(x: rect.minX + radius, y: rect.minY + inset),
                          control: CGPoint(x: rect.minX + inset, y: rect.minY + inset))
        path.addLine(to: CGPoint(x: rect.maxX - radius, y: rect.minY + inset))
        path.addQuadCurve(to: CGPoint(x: rect.maxX - inset, y: rect.minY + radius),
                          control: CGPoint(x: rect.maxX - inset, y: rect.minY + inset))
        path.addLine(to: CGPoint(x: rect.maxX - inset, y: rect.maxY))
        return path
    }
}

private struct ShopProductCard: View {
    let item: ShopItem
    let index: Int
    let height: CGFloat
    let scene: SCNScene?
    let enabled: Bool
    let purchase: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showDescription = false
    @State private var isFlipping = false
    @State private var flipID = UUID()
    @State private var flipAngle: Double = 0
    @State private var flipOpacity: Double = 1
    @State private var headerHeight: CGFloat = 44
    @State private var priceHeight: CGFloat = 48

    var body: some View {
        face
            .rotation3DEffect(.degrees(flipAngle), axis: (x: 0, y: 1, z: 0), perspective: 0.1)
            .opacity(flipOpacity)
            .allowsHitTesting(!isFlipping)
            .accessibilityHidden(isFlipping)
            .onDisappear {
                flipID = UUID()
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    isFlipping = false
                    flipAngle = 0
                    flipOpacity = 1
                }
            }
            .accessibilityIdentifier("shopItem-\(index)")
    }

    private var face: some View {
        Group {
            if showDescription {
                descriptionFace
            } else {
                ViewThatFits(in: .vertical) {
                    contents.fixedSize(horizontal: false, vertical: true)
                    ScrollView { contents.fixedSize(horizontal: false, vertical: true) }
                }
            }
        }
        .frame(height: height)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .background {
            RoundedRectangle(cornerRadius: 18)
                .fill(GameColors.normalSurface)
                .shadow(color: GameColors.panelShadow, radius: 3, y: 3)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(GameColors.outline, lineWidth: 2.5)
                .allowsHitTesting(false)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(GameColors.highlight.opacity(0.3), lineWidth: 1.5)
                .padding(4)
                .allowsHitTesting(false)
        }
        .onPreferenceChange(ShopHeaderHeightKey.self) { if $0 > 0 { headerHeight = $0 } }
        .onPreferenceChange(ShopPriceHeightKey.self) { if $0 > 0 { priceHeight = $0 } }
        .accessibilityIdentifier("shopCardFace-\(showDescription ? "back" : "front")-\(index)")
    }

    private var contents: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Text(item.name)
                    .font(.system(.caption, design: .rounded, weight: .heavy))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                Button(action: flip) {
                    Image(systemName: "info.circle")
                        .font(.system(size: 15, weight: .bold))
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Show details")
                .accessibilityIdentifier("shopInfoButton-\(index)")
            }
            .padding(.leading, 6)
            .background {
                GeometryReader { geometry in
                    Color.clear.preference(key: ShopHeaderHeightKey.self, value: geometry.size.height)
                }
            }
            Spacer(minLength: 45)
            Button {
                guard !isFlipping else { return }
                purchase()
            } label: {
                ShopPrice(resources: item.cost)
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
            }
            .buttonStyle(GameBubbleButtonStyle(horizontalPadding: 5))
            .disabled(!enabled)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(purchaseLabel)
            .accessibilityHint(enabled ? "" : "Not enough resources")
            .accessibilityIdentifier("shopPurchaseButton-\(index)")
            .background {
                GeometryReader { geometry in
                    Color.clear.preference(key: ShopPriceHeightKey.self, value: geometry.size.height)
                }
            }
        }
        .padding(6)
        .frame(minHeight: height, alignment: .top)
        .background {
            if let scene {
                ShopPreview(scene: scene, topInset: headerHeight + 10, bottomInset: priceHeight + 10)
                    .accessibilityLabel("\(item.name) preview")
            }
        }
    }

    private var descriptionFace: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Text(item.name)
                    .font(.system(.caption, design: .rounded, weight: .heavy))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                Button(action: flip) {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 15, weight: .bold))
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back to preview")
                .accessibilityIdentifier("shopBackButton-\(index)")
            }
            .padding(.leading, 6)
            ScrollView {
                Text(item.description)
                    .font(.caption)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("shopDescription-\(index)")
            }
            .scrollIndicators(.visible)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.horizontal, 6)
            .padding(.bottom, 6)
        }
        .padding(6)
    }

    private func flip() {
        guard !isFlipping else { return }
        isFlipping = true
        let id = UUID()
        flipID = id
        let useFade = reduceMotion
        withAnimation(.easeIn(duration: 0.2), completionCriteria: .logicallyComplete) {
            if useFade { flipOpacity = 0 } else { flipAngle = 90 }
        } completion: {
            guard flipID == id, isFlipping else { return }
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                showDescription.toggle()
                if !useFade { flipAngle = -90 }
            }
            withAnimation(.easeOut(duration: 0.2), completionCriteria: .logicallyComplete) {
                if useFade { flipOpacity = 1 } else { flipAngle = 0 }
            } completion: {
                guard flipID == id else { return }
                isFlipping = false
            }
        }
    }

    private var purchaseLabel: String {
        let costs = GameResourceCost.items(item.cost)
        let price = costs.isEmpty ? "Free" : costs.map { "\($0.name) \(GameResourceCost.amountText($0.amount))" }.joined(separator: ", ")
        return "Buy \(item.name), \(price)"
    }
}

private struct ShopHeaderHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

private struct ShopPriceHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

private struct ShopPrice: View {
    let resources: Resources

    var body: some View {
        let costs = GameResourceCost.items(resources)
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 4) {
                if costs.isEmpty {
                    Text("Free").font(.system(.footnote, design: .rounded, weight: .bold))
                } else {
                    ForEach(costs) { item in priceItem(item) }
                }
            }
            .fixedSize(horizontal: true, vertical: false)
            VStack(alignment: .center, spacing: 1) {
                ForEach(costs) { item in priceItem(item) }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func priceItem(_ item: GameResourceCost.Item) -> some View {
        HStack(spacing: 2) {
            Image(item.iconName).resizable().scaledToFit()
                .frame(width: 18, height: 18).accessibilityHidden(true)
            Text(GameResourceCost.amountText(item.amount))
                .font(.system(.footnote, design: .rounded, weight: .bold))
                .monospacedDigit().fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct ShopPreview: UIViewRepresentable {
    let scene: SCNScene
    let topInset: CGFloat
    let bottomInset: CGFloat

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
        view.topInset = topInset
        view.bottomInset = bottomInset
        view.setNeedsLayout()
    }
}

private final class ShopPreviewView: SCNView {
    var topInset: CGFloat = 0
    var bottomInset: CGFloat = 0

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0, let scene,
              let model = scene.rootNode.childNode(withName: "shopPreviewModel", recursively: true),
              let camera = scene.rootNode.childNode(withName: "camera", recursively: true),
              let lens = camera.camera else { return }
        let box = model.boundingBox
        var minimum = SIMD3<Double>(repeating: .greatestFiniteMagnitude)
        var maximum = SIMD3<Double>(repeating: -.greatestFiniteMagnitude)
        var corners: [SIMD3<Double>] = []
        for x in [box.min.x, box.max.x] {
            for y in [box.min.y, box.max.y] {
                for z in [box.min.z, box.max.z] {
                    let point = model.convertPosition(SCNVector3(x, y, z), to: scene.rootNode)
                    let value = SIMD3(Double(point.x), Double(point.y), Double(point.z))
                    corners.append(value)
                    minimum = simd_min(minimum, value)
                    maximum = simd_max(maximum, value)
                }
            }
        }
        let center = (minimum + maximum) / 2
        let radius = max(simd_length(maximum - minimum) / 2, 0.01)
        let distance = max(10, radius * 4)
        let direction = simd_normalize(SIMD3<Double>(-7.019, 5.995, 7.197))
        let position = center + direction * distance
        camera.position = SCNVector3(Float(position.x), Float(position.y), Float(position.z))
        camera.look(at: SCNVector3(Float(center.x), Float(center.y), Float(center.z)))
        let up = camera.simdWorldUp
        let right = camera.simdWorldRight
        let worldUp = SIMD3(Double(up.x), Double(up.y), Double(up.z))
        let worldRight = SIMD3(Double(right.x), Double(right.y), Double(right.z))
        let halfWidth = corners.map { abs(simd_dot($0 - center, worldRight)) }.max() ?? 0.01
        let halfHeight = corners.map { abs(simd_dot($0 - center, worldUp)) }.max() ?? 0.01
        let aspect = Double(bounds.width / bounds.height)
        let visibleHeight = max(1, bounds.height - topInset - bottomInset)
        lens.usesOrthographicProjection = true
        lens.orthographicScale = 1.1 * max(halfWidth / aspect, halfHeight * Double(bounds.height / visibleHeight), 0.01)
        lens.zFar = max(100, radius * 10)
        let verticalOffset = Double((topInset - bottomInset) / bounds.height) * lens.orthographicScale
        camera.simdPosition += up * Float(verticalOffset)
        pointOfView = camera
    }
}

#Preview {
    ShopView(viewModel: .init(items: [
        ShopItem(cost: Resources(honey: 100), product: { Hive() }),
        ShopItem(cost: Resources(pollen: 100), product: { Hive() })
    ], availableResources: { Resources() }))
}
