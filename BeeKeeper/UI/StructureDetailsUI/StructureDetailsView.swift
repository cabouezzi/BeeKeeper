import SwiftUI

struct StructureDetailsView: View {
    @Environment(\.universalDismiss) private var universalDismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let viewModel: StructureDetailsViewModel

    @State private var showBeeList = false
    @State private var showNamingScreen = false
    @State private var selectedBee: Bee?
    @State private var newBeeName = ""

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                backdrop(action: universalDismiss)
                VStack(spacing: 0) {
                    if !dynamicTypeSize.isAccessibilitySize {
                        header
                        Rectangle().fill(GameColors.separator).frame(height: 1)
                    }
                    ScrollView {
                        VStack(spacing: 0) {
                            if dynamicTypeSize.isAccessibilitySize {
                                header
                                Rectangle().fill(GameColors.separator).frame(height: 1)
                            }
                            TimelineView(.periodic(from: .now, by: 1)) { _ in
                                content(wide: geometry.size.width > 600 && !dynamicTypeSize.isAccessibilitySize)
                            }
                            .padding(.horizontal, 18)
                            .padding(.vertical, 12)
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                }
                .frame(maxWidth: 640, maxHeight: min(450, max(180, geometry.size.height - 32)))
                .background { woodPanel(cornerRadius: 24) }
                .padding(.horizontal, 20)
                .accessibilityIdentifier("structureInfoCard")

                if showBeeList {
                    beePicker(maxHeight: geometry.size.height - 40)
                }
                if showNamingScreen {
                    namingCard(maxHeight: geometry.size.height - 32)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(GameColors.foreground)
            .font(.system(.subheadline, design: .rounded))
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(iconName)
                .resizable().scaledToFit()
                .frame(width: 44, height: 44)
                .padding(9)
                .background { insetPanel(cornerRadius: 16, color: GameColors.focusedSurface.opacity(0.85)) }
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(viewModel.structure.name ?? "Structure")
                    .font(.system(.title2, design: .rounded, weight: .heavy))
                Text(viewModel.structure.details)
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(GameColors.secondaryForeground)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            closeButton(action: universalDismiss)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }

    private var iconName: String {
        switch viewModel.structure {
        case is Hive: return "hive"
        case is Flower: return "flower"
        case is HoneyStorage: return "honeySymbol"
        case is PollenStorage: return "pollenSymbol"
        case is Incubator: return "bee"
        default: return "infoButton"
        }
    }

    @ViewBuilder
    private func content(wide: Bool) -> some View {
        let layout = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 14))
                          : AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
        layout {
            VStack(alignment: .leading, spacing: 14) {
                workers
                HStack {
                    Label("Footprint", systemImage: "square.grid.2x2")
                        .foregroundStyle(GameColors.secondaryForeground)
                    Spacer()
                    Text("\(viewModel.structure.area.width) × \(viewModel.structure.area.height)")
                        .bold().monospacedDigit()
                }
                .font(.caption)
                .padding(.horizontal, 4)
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            if viewModel.structure is Container || viewModel.structure is Incubator {
                VStack(spacing: 14) {
                    if let container = viewModel.structure as? Container {
                        storage(container)
                    }
                    if let hive = viewModel.structure as? Hive {
                        honeycombs(hive)
                    }
                    if let incubator = viewModel.structure as? Incubator {
                        incubation(incubator)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
    }

    private var workers: some View {
        section {
            HStack {
                Text("Worker bees").bold()
                Spacer()
                Text("\(viewModel.structure.assignedBees.count) / \(viewModel.structure.maximumAssignedBees)")
                    .font(.caption.bold()).monospacedDigit()
            }
            if viewModel.structure.maximumAssignedBees == 0 {
                Text("No workers needed here.")
                    .font(.caption).foregroundStyle(GameColors.secondaryForeground)
            } else {
                let bees = viewModel.structure.assignedBees.sorted { $0.id.uuidString < $1.id.uuidString }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 66), spacing: 8)], spacing: 8) {
                    ForEach(0..<viewModel.structure.maximumAssignedBees, id: \.self) { index in
                        if index < bees.count {
                            workerTile(name: bees[index].nickname, filled: true)
                        } else {
                            Button {
                                selectedBee = nil
                                showBeeList = true
                            } label: {
                                workerTile(name: "Assign", filled: false)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Assign a worker bee")
                        }
                    }
                }
            }
        }
    }

    private func workerTile(name: String, filled: Bool) -> some View {
        VStack(spacing: 5) {
            if filled {
                Image("bee").resizable().scaledToFit().frame(width: 28, height: 28)
            } else {
                Image(systemName: "plus").font(.system(size: 20, weight: .bold))
                    .frame(width: 28, height: 28)
            }
            Text(name).font(.caption2.bold()).lineLimit(1)
        }
        .frame(maxWidth: .infinity, minHeight: 64)
        .background { insetPanel(cornerRadius: 14, color: filled ? GameColors.focusedSurface.opacity(0.8) : GameColors.normalSurface) }
    }

    private func storage(_ container: Container) -> some View {
        section {
            Text("Storage").bold()
            if container.maximum.isEmpty() && container.containing.isEmpty() {
                Text("Build a honeycomb to add storage.")
                    .font(.caption).foregroundStyle(GameColors.secondaryForeground)
            } else {
                resourceRow("Honey", icon: "honeySymbol", amount: container.containing.honey, capacity: container.maximum.honey, color: GameColors.honey)
                resourceRow("Pollen", icon: "pollenSymbol", amount: container.containing.pollen, capacity: container.maximum.pollen, color: GameColors.pollen)
                resourceRow("Bee bread", icon: "beeBreadSymbol", amount: container.containing.beeBread, capacity: container.maximum.beeBread, color: GameColors.beeBread)
                resourceRow("Money", icon: "honeySymbol", amount: container.containing.money, capacity: container.maximum.money, color: GameColors.progress)
            }
        }
    }

    @ViewBuilder
    private func resourceRow(_ name: String, icon: String, amount: Float, capacity: Float, color: Color) -> some View {
        if capacity > 0 || amount > 0 {
            HStack(spacing: 9) {
                Image(icon).resizable().scaledToFit().frame(width: 30, height: 30)
                    .accessibilityHidden(true)
                VStack(spacing: 5) {
                    HStack {
                        Text(name).font(.caption)
                        Spacer()
                        Text("\(amount.formatted(.number.precision(.fractionLength(0)))) / \(capacity.formatted(.number.precision(.fractionLength(0))))")
                            .font(.caption.bold()).monospacedDigit()
                    }
                    ProgressView(value: min(max(Double(amount), 0), max(Double(capacity), 1)), total: max(Double(capacity), 1))
                        .tint(color)
                        .padding(2)
                        .background(GameColors.progressTrack, in: Capsule())
                        .overlay(Capsule().strokeBorder(GameColors.outline, lineWidth: 1.5))
                        .accessibilityLabel("\(name) storage")
                }
            }
        }
    }

    private func honeycombs(_ hive: Hive) -> some View {
        section {
            HStack {
                Text("Honeycombs").bold()
                Spacer()
                Text("\(hive.honeycombs.count) / 3").font(.caption.bold())
            }
            switch hive.constructionState {
            case .idle:
                if hive.honeycombs.count >= 3 {
                    Text("All honeycombs built.").font(.caption)
                } else if let offer = viewModel.honeycombOffer(for: hive) {
                    cost(offer.cost)
                    countdown("Time", time: offer.duration)
                    actionButton("Build honeycomb") { perform { try viewModel.startHoneycomb(in: hive) } }
                } else {
                    Text("Capacity reached").font(.caption)
                    actionButton("Build honeycomb", enabled: false) {}
                }
            case .building:
                countdown("Time left", time: hive.currentConstruction?.timeRemaining ?? 0)
                actionButton("Building…", enabled: false) {}
            case .finished:
                Text("Your honeycomb is ready!").font(.caption)
                actionButton("Finish honeycomb") {
                    perform {
                        try viewModel.claimHoneycomb(in: hive)
                        universalDismiss()
                    }
                }
            }
        }
    }

    private func incubation(_ incubator: Incubator) -> some View {
        section {
            Text("Incubation").bold()
            switch incubator.state {
            case .idle:
                if let offer = viewModel.incubationOffer {
                    cost(offer.cost)
                    countdown("Time", time: offer.duration)
                    actionButton("Incubate a bee") { perform { try viewModel.startIncubation(in: incubator) } }
                } else {
                    Text("Capacity reached").font(.caption)
                    actionButton("Incubate a bee", enabled: false) {}
                }
            case .incubating:
                countdown("Time left", time: incubator.currentIncubation?.timeRemaining ?? 0)
                actionButton("Incubating…", enabled: false) {}
            case .finished:
                Text("A new bee is ready to hatch!").font(.caption)
                actionButton("Hatch bee") { showNamingScreen = true }
            }
        }
    }

    private func cost(_ resources: Resources) -> some View {
        let items = StructureDetailsViewModel.costItems(resources)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                Text("Cost").font(.caption).foregroundStyle(GameColors.secondaryForeground).fixedSize()
                Spacer(minLength: 0)
                costItems(items)
                    .fixedSize(horizontal: true, vertical: false)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Cost").font(.caption).foregroundStyle(GameColors.secondaryForeground).fixedSize()
                ViewThatFits(in: .horizontal) {
                    costItems(items)
                        .fixedSize(horizontal: true, vertical: false)
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(items) { item in costItem(item) }
                    }
                }
            }
        }
    }

    private func costItems(_ items: [StructureDetailsViewModel.CostItem]) -> some View {
        HStack(spacing: 6) {
            if items.isEmpty {
                Text("Free").font(.caption.bold())
            } else {
                ForEach(items) { item in costItem(item) }
            }
        }
    }

    private func costItem(_ item: StructureDetailsViewModel.CostItem) -> some View {
        let amount = StructureDetailsViewModel.costAmountText(item.amount)
        return HStack(spacing: 5) {
            Image(item.iconName).resizable().scaledToFit()
                .frame(width: 20, height: 20)
                .accessibilityHidden(true)
            Text(amount).font(.caption.bold()).monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(GameColors.normalSurface, in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(GameColors.insetOutline, lineWidth: 1))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(item.name), \(amount)")
    }

    private func countdown(_ title: String, time: TimeInterval) -> some View {
        HStack(alignment: .top) {
            Text(title).font(.caption).foregroundStyle(GameColors.secondaryForeground)
            Spacer(minLength: 8)
            Text(StructureDetailsViewModel.durationText(time))
                .font(.caption.bold()).monospacedDigit()
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func beePicker(maxHeight: CGFloat) -> some View {
        ZStack {
            backdrop { showBeeList = false }
            VStack(spacing: 14) {
                HStack {
                    Text("Choose a worker").font(.headline)
                    Spacer()
                    closeButton { showBeeList = false }
                }
                if viewModel.bees.isEmpty {
                    Text("No bees yet. Hatch a bee in the incubator first.")
                        .font(.subheadline)
                } else {
                    ScrollView {
                        VStack(spacing: 8) {
                            ForEach(viewModel.bees, id: \.id) { bee in
                                Button { selectedBee = bee } label: {
                                    HStack {
                                        Image("bee").resizable().scaledToFit().frame(width: 28, height: 28)
                                        VStack(alignment: .leading) {
                                            Text(bee.nickname).bold()
                                            Text(bee.producerAssignment?.name ?? "Available")
                                                .font(.caption)
                                        }
                                        Spacer()
                                        if selectedBee?.id == bee.id { Image(systemName: "checkmark.circle.fill") }
                                    }
                                    .padding(10)
                                    .background { insetPanel(cornerRadius: 12, color: selectedBee?.id == bee.id ? GameColors.focusedSurface : GameColors.normalSurface) }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    actionButton("Assign bee", enabled: selectedBee != nil) {
                        guard let selectedBee else { return }
                        perform {
                            try viewModel.assign(selectedBee)
                            showBeeList = false
                        }
                    }
                }
            }
            .padding(18)
            .frame(maxWidth: 350, maxHeight: max(180, min(360, maxHeight)))
            .background { woodPanel(cornerRadius: 22) }
            .padding(20)
        }
    }

    private func namingCard(maxHeight: CGFloat) -> some View {
        ZStack {
            backdrop { showNamingScreen = false }
            ScrollView {
                VStack(spacing: 16) {
                    HStack {
                        Text("Meet your new bee!").font(.headline)
                        Spacer()
                        closeButton { showNamingScreen = false }
                    }
                    TextField("Name your new bee", text: $newBeeName)
                        .textFieldStyle(.plain)
                        .padding(12)
                        .background { insetPanel(cornerRadius: 12, color: GameColors.background) }
                    actionButton("Welcome to the apiary") {
                        guard let incubator = viewModel.structure as? Incubator else { return }
                        perform {
                            try viewModel.hatchBee(in: incubator, name: newBeeName)
                            showNamingScreen = false
                            universalDismiss()
                        }
                    }
                }
                .padding(20)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            .frame(maxWidth: 380, maxHeight: max(0, min(dynamicTypeSize.isAccessibilitySize ? 450 : 260, maxHeight)))
            .background { woodPanel(cornerRadius: 22) }
            .padding(20)
        }
    }

    private func section<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10, content: content)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 13)
            .padding(.vertical, 10)
            .background { insetPanel(cornerRadius: 18, color: GameColors.panel) }
    }

    private func woodPanel(cornerRadius: CGFloat) -> some View {
        GeometryReader { geometry in
            Image(.backgroundWood)
                .resizable().scaledToFill()
                .frame(width: geometry.size.width, height: geometry.size.height)
                .overlay(GameColors.background.opacity(0.3))
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
        .compositingGroup()
        .shadow(color: GameColors.panelShadow, radius: 6, y: 4)
        .overlay(RoundedRectangle(cornerRadius: cornerRadius).strokeBorder(GameColors.outline, lineWidth: 3))
    }

    private func insetPanel(cornerRadius: CGFloat, color: Color) -> some View {
        RoundedRectangle(cornerRadius: cornerRadius)
            .fill(color.gradient)
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius - 2)
                    .strokeBorder(GameColors.highlight.opacity(0.25), lineWidth: 2)
                    .padding(3)
            }
            .overlay(RoundedRectangle(cornerRadius: cornerRadius).strokeBorder(GameColors.insetOutline, lineWidth: 2))
    }

    private func actionButton(_ title: String, enabled: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(.subheadline, design: .rounded, weight: .bold))
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(StructureBubbleButtonStyle())
        .disabled(!enabled)
    }

    private func closeButton(action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "xmark").font(.system(size: 15, weight: .heavy))
                .frame(width: 44)
        }
        .buttonStyle(StructureBubbleButtonStyle(horizontalPadding: 0))
        .accessibilityLabel("Close")
    }

    private func backdrop(action: @escaping () -> Void) -> some View {
        GameColors.backdrop
            .ignoresSafeArea()
            .contentShape(Rectangle())
            .onTapGesture(perform: action)
            .accessibilityHidden(true)
    }

    private func perform(_ action: () throws -> Void) {
        do { try action() } catch { ErrorReporter.show(error) }
    }
}

private struct StructureBubbleButtonStyle: ButtonStyle {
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

#Preview {
    StructureDetailsView(viewModel: StructureDetailsViewModel(
        structure: Hive(), apiaryID: UUID.init, bees: { [] },
        honeycombCost: { _ in Resources() }, incubationCost: { Resources() },
        honeycombDuration: { _ in 5 }, incubationDuration: { 15 }, send: { _ in }
    ))
}
