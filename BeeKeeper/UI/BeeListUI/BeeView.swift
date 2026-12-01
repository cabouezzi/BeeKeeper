import SwiftUI

struct BeeView: View {
    @Environment(\.universalDismiss) private var universalDismiss
    @Environment(\.playPopSound) private var playPopSound
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let viewModel: BeeViewModel
    @State private var confirmingRelease = false

    @MainActor
    init(viewModel: BeeViewModel) {
        self.viewModel = viewModel
        if let selected = viewModel.selectedBee, viewModel.bees.contains(where: { $0.id == selected.id }) {
            self.viewModel.selectedBee = selected
        } else {
            self.viewModel.selectedBee = viewModel.bees.first
        }
    }

    var body: some View {
        GameModal(title: "Bees", subtitle: "Meet your apiary's bees.", icon: Image("bee"), dismiss: universalDismiss) { width in
            content(wide: width > 600 && !dynamicTypeSize.isAccessibilitySize)
                .padding(18)
        }
        .accessibilityIdentifier("beeListPanel")
        .onChange(of: viewModel.isPresented) { _, isPresented in
            if !isPresented { universalDismiss() }
        }
        .onChange(of: viewModel.bees.map(\.id)) { _, ids in
            if let selected = viewModel.selectedBee, ids.contains(selected.id) { return }
            viewModel.selectedBee = viewModel.bees.first
        }
    }

    private func content(wide: Bool) -> some View {
        let layout = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 14))
                          : AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
        return layout {
            if wide { beeList(bounded: true).frame(maxWidth: .infinity, alignment: .topLeading) }
            if let bee = viewModel.selectedBee {
                beeDetails(bee, wide: wide).frame(maxWidth: .infinity, alignment: .topLeading)
            }
            if !wide { beeList(bounded: false).frame(maxWidth: .infinity, alignment: .topLeading) }
        }
    }

    private func beeList(bounded: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Your bees").bold()
                Spacer()
                Text("\(viewModel.bees.count)").font(.caption.bold()).monospacedDigit()
            }
            if viewModel.bees.isEmpty {
                Text("The apiary is very quiet. Head to the incubator to hatch more bees.")
                    .font(.caption).foregroundStyle(GameColors.secondaryForeground)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                if bounded {
                    ScrollView {
                        beeRows
                    }
                    .frame(maxHeight: 220)
                } else {
                    beeRows
                }
            }
        }
        .padding(13)
        .background { GameInsetPanel() }
    }

    private var beeRows: some View {
        VStack(spacing: 8) {
            ForEach(viewModel.bees, id: \.id) { bee in
                Button {
                    viewModel.selectedBee = bee
                    confirmingRelease = false
                    playPopSound()
                } label: {
                    HStack(spacing: 9) {
                        Image("bee").resizable().scaledToFit().frame(width: 30, height: 30)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(bee.nickname).bold()
                            Text(bee.producerAssignment?.name ?? "Available")
                                .font(.caption).foregroundStyle(GameColors.secondaryForeground)
                        }
                        Spacer(minLength: 0)
                        if viewModel.selectedBee?.id == bee.id {
                            Image(systemName: "checkmark.circle.fill").accessibilityHidden(true)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .padding(8)
                    .background { GameInsetPanel(cornerRadius: 12, color: viewModel.selectedBee?.id == bee.id ? GameColors.focusedSurface : GameColors.normalSurface) }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("beeRow-\(bee.id.uuidString)")
                .accessibilityAddTraits(viewModel.selectedBee?.id == bee.id ? .isSelected : [])
            }
        }
    }

    private func beeDetails(_ bee: Bee, wide: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(bee.nickname).font(.headline)
            detailRow("Assignment", value: bee.producerAssignment?.name ?? "None")
            VStack(alignment: .leading, spacing: 6) {
                resourceRow("Production", value: bee.production)
                resourceRow("Consumption", value: bee.consumption)
                if wide {
                    HStack(alignment: .top, spacing: 8) {
                        stat("Intimidation", value: bee.intimidation)
                        stat("Stinger", value: bee.stingerDamage)
                        stat("Venom", value: bee.venomDamage)
                    }
                } else {
                    detailRow("Intimidation", value: String(format: "%.2f", bee.intimidation))
                    detailRow("Stinger", value: String(format: "%.2f", bee.stingerDamage))
                    detailRow("Venom", value: String(format: "%.2f", bee.venomDamage))
                }
            }
            .padding(10)
            .background { GameInsetPanel(cornerRadius: 14, color: GameColors.normalSurface) }
            let actionLayout = wide ? AnyLayout(HStackLayout(spacing: 8)) : AnyLayout(VStackLayout(spacing: 8))
            actionLayout {
                GameActionButton("Find bee", action: viewModel.onSelect)
                    .accessibilityIdentifier("beeFindButton")
                GameActionButton("Assign bee", action: viewModel.onAssign)
                    .accessibilityIdentifier("beeAssignButton")
            }
            if confirmingRelease {
                Text("Release all bees from this apiary?")
                    .font(.caption.bold()).fixedSize(horizontal: false, vertical: true)
                GameActionButton("Confirm release") {
                    confirmingRelease = false
                    viewModel.onRelease()
                    playPopSound()
                }
                .accessibilityIdentifier("beeReleaseConfirmButton")
                GameActionButton("Cancel") {
                    confirmingRelease = false
                    playPopSound()
                }
                .accessibilityIdentifier("beeReleaseCancelButton")
            } else {
                GameActionButton("Release bees") {
                    confirmingRelease = true
                    playPopSound()
                }
                .accessibilityIdentifier("beeReleaseButton")
            }
        }
        .padding(13)
        .background { GameInsetPanel() }
    }

    private func detailRow(_ title: String, value: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(title).bold()
            Spacer(minLength: 4)
            Text(value).multilineTextAlignment(.trailing)
        }
        .font(.caption)
    }

    private func stat(_ title: String, value: Float) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).bold()
            Text(String(format: "%.2f", value)).monospacedDigit()
        }
        .font(.caption)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func resourceRow(_ title: String, value: Resources) -> some View {
        let amounts = value.attributedString(font: .preferredFont(forTextStyle: .caption1), delimiter: " ")
        return HStack(alignment: .top, spacing: 6) {
            Text(title).font(.caption.bold())
            Spacer(minLength: 0)
            if amounts.length == 0 {
                Text("None").font(.caption)
            } else {
                ScrollView(.horizontal) {
                    AttributedStringView(attributedString: amounts).fixedSize()
                }
            }
        }
    }

}

#Preview {
    BeeView(viewModel: .init(bees: []))
}
