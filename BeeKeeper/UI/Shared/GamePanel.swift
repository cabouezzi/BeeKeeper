import SwiftUI

struct GamePanel<Content: View>: View {
    var cornerRadius: CGFloat = 24
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .background { GameWoodPanel(cornerRadius: cornerRadius) }
    }
}

struct GameModal<Content: View>: View {
    let title: String
    let subtitle: String
    let icon: Image
    let dismiss: () -> Void
    var maxWidth: CGFloat = 640
    var maxHeight: CGFloat = 500
    @ViewBuilder var content: (CGFloat) -> Content

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                GameBackdrop(action: dismiss)
                GamePanel {
                    ScrollView {
                        VStack(spacing: 0) {
                            GamePanelHeader(title: title, subtitle: subtitle, icon: icon, dismiss: dismiss)
                            Rectangle().fill(GameColors.separator).frame(height: 1)
                            content(geometry.size.width)
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                }
                .frame(maxWidth: maxWidth, maxHeight: min(maxHeight, max(0, geometry.size.height - 32)))
                .padding(.horizontal, 20)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(GameColors.foreground)
            .font(.system(.subheadline, design: .rounded))
        }
    }
}

struct GamePanelHeader: View {
    let title: String
    let subtitle: String
    let icon: Image
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            icon.resizable().scaledToFit()
                .frame(width: 44, height: 44).padding(9)
                .background { GameInsetPanel(cornerRadius: 16, color: GameColors.focusedSurface.opacity(0.85)) }
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(.title2, design: .rounded, weight: .heavy))
                Text(subtitle).font(.caption).foregroundStyle(GameColors.secondaryForeground)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            GameCloseButton(action: dismiss)
        }
        .padding(.horizontal, 18).padding(.vertical, 14)
    }
}

struct GameWoodPanel: View {
    var cornerRadius: CGFloat = 24

    var body: some View {
        GameWoodSurface()
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
            .compositingGroup()
            .shadow(color: GameColors.panelShadow, radius: 6, y: 4)
            .overlay(RoundedRectangle(cornerRadius: cornerRadius).strokeBorder(GameColors.outline, lineWidth: 3))
    }
}

struct GameWoodSurface: View {
    var body: some View {
        GeometryReader { geometry in
            Image(.backgroundWood)
                .resizable().scaledToFill()
                .frame(width: geometry.size.width, height: geometry.size.height)
                .overlay(GameColors.background.opacity(0.3))
        }
        .clipped()
    }
}

struct GameInsetPanel: View {
    var cornerRadius: CGFloat = 18
    var color: Color = GameColors.panel

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius)
            .fill(color.gradient)
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius - 2)
                    .strokeBorder(GameColors.highlight.opacity(0.25), lineWidth: 2)
                    .padding(3)
            }
            .overlay(RoundedRectangle(cornerRadius: cornerRadius).strokeBorder(GameColors.insetOutline, lineWidth: 2))
    }
}

struct GameBackdrop: View {
    let action: () -> Void

    var body: some View {
        GameColors.backdrop
            .ignoresSafeArea()
            .contentShape(Rectangle())
            .onTapGesture(perform: action)
            .accessibilityLabel("Dismiss panel")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { action() }
            .accessibilityIdentifier("gamePanelBackdrop")
    }
}

struct GameActionButton: View {
    let title: String
    var enabled = true
    let action: () -> Void

    init(_ title: String, enabled: Bool = true, action: @escaping () -> Void) {
        self.title = title
        self.enabled = enabled
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title).font(.system(.subheadline, design: .rounded, weight: .bold))
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(GameBubbleButtonStyle())
        .disabled(!enabled)
    }
}

struct GameCloseButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark").font(.system(size: 15, weight: .heavy))
                .frame(width: 44)
        }
        .buttonStyle(GameBubbleButtonStyle(horizontalPadding: 0))
        .accessibilityLabel("Close")
        .accessibilityIdentifier("gamePanelClose")
    }
}

struct GameBubbleButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var horizontalPadding: CGFloat = 12

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed && isEnabled
        configuration.label
            .foregroundStyle(isEnabled ? GameColors.foreground : GameColors.disabledForeground)
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, 8)
            .frame(minHeight: 44)
            .background {
                Capsule()
                    .fill(LinearGradient(
                        colors: isEnabled
                            ? [GameColors.primaryButtonTop, GameColors.primaryButtonBottom]
                            : [GameColors.disabledButtonTop, GameColors.disabledSurface],
                        startPoint: .top, endPoint: .bottom
                    ))
                    .compositingGroup()
                    .shadow(
                        color: (isEnabled ? GameColors.primaryButtonShadow : GameColors.disabledButtonShadow).opacity(0.45),
                        radius: pressed ? 1 : 3, y: pressed ? 1 : 3
                    )
                    .overlay(alignment: .top) {
                        Capsule().fill(GameColors.highlight.opacity(isEnabled ? 0.35 : 0.15))
                            .frame(height: 12)
                            .padding(.horizontal, 9)
                            .padding(.top, 5)
                    }
                    .overlay(Capsule().strokeBorder(GameColors.outline, lineWidth: 2.5))
            }
            .offset(y: pressed ? 2 : 0)
            .padding(.bottom, 4)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct GameResourceCost: View {
    let resources: Resources
    var compact = false

    struct Item: Identifiable, Equatable {
        let name: String
        let iconName: String
        let amount: Float
        var id: String { name }
    }

    static func items(_ cost: Resources) -> [Item] {
        [
            Item(name: "Honey", iconName: "honeySymbol", amount: cost.honey),
            Item(name: "Pollen", iconName: "pollenSymbol", amount: cost.pollen),
            Item(name: "Bee bread", iconName: "beeBreadSymbol", amount: cost.beeBread),
            Item(name: "Money", iconName: "honeySymbol", amount: cost.money)
        ].filter { $0.amount.isFinite && $0.amount > 0 }
    }

    static func amountText(_ amount: Float) -> String {
        guard amount.isFinite, amount >= 0,
              let decimal = Decimal(string: String(amount), locale: Locale(identifier: "en_US_POSIX")) else {
            return "Unavailable"
        }
        return decimal.formatted(.number.precision(.significantDigits(1...38)))
    }

    var body: some View {
        let costs = Self.items(resources)
        if compact {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 5) {
                    if costs.isEmpty {
                        Text("Free").font(.caption.bold())
                    } else {
                        ForEach(costs) { item in compactCostItem(item) }
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(costs) { item in compactCostItem(item) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    Text("Cost").font(.caption).foregroundStyle(GameColors.secondaryForeground).fixedSize()
                    Spacer(minLength: 0)
                    costItems(costs).fixedSize(horizontal: true, vertical: false)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Cost").font(.caption).foregroundStyle(GameColors.secondaryForeground)
                    ViewThatFits(in: .horizontal) {
                        costItems(costs).fixedSize(horizontal: true, vertical: false)
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(costs) { item in costItem(item) }
                        }
                    }
                }
            }
        }
    }

    private func compactCostItem(_ item: Item) -> some View {
        let amount = Self.amountText(item.amount)
        return HStack(spacing: 2) {
            Image(item.iconName).resizable().scaledToFit()
                .frame(width: 16, height: 16).accessibilityHidden(true)
            Text(amount).font(.caption2.bold()).monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(item.name), \(amount)")
    }

    private func costItems(_ items: [Item]) -> some View {
        HStack(spacing: 6) {
            if items.isEmpty {
                Text("Free").font(.caption.bold())
            } else {
                ForEach(items) { item in costItem(item) }
            }
        }
    }

    private func costItem(_ item: Item) -> some View {
        let amount = Self.amountText(item.amount)
        return HStack(spacing: 5) {
            Image(item.iconName).resizable().scaledToFit()
                .frame(width: 20, height: 20).accessibilityHidden(true)
            Text(amount).font(.caption.bold()).monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 6).padding(.vertical, 4)
        .background(GameColors.normalSurface, in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(GameColors.insetOutline, lineWidth: 1))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(item.name), \(amount)")
    }
}
