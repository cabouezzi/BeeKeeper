import SwiftUI

struct SettingsView: View {
    @Environment(\.universalDismiss) private var universalDismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Binding var musicVolume: Float
    @Binding var soundEffectsVolume: Float
    @Binding var beeEffectsVolume: Float

    var body: some View {
        GameModal(title: "Settings", subtitle: "Adjust your sound.", icon: Image(systemName: "gearshape.fill"), dismiss: universalDismiss, maxWidth: 520) { width in
            let wide = width > 600 && !dynamicTypeSize.isAccessibilitySize
            VStack(spacing: wide ? 6 : 12) {
                volumeControl("Music Volume", icon: "music.note", value: $musicVolume, id: "musicVolumeSlider", wide: wide)
                volumeControl("Sound Effects", icon: "speaker.wave.2.fill", value: $soundEffectsVolume, id: "soundEffectsVolumeSlider", wide: wide)
                volumeControl("Buzzing", icon: "waveform.path", value: $beeEffectsVolume, id: "beeEffectsVolumeSlider", wide: wide)
            }
            .padding(wide ? 10 : 18)
        }
        .accessibilityIdentifier("settingsPanel")
    }

    private func volumeControl(_ title: String, icon: String, value: Binding<Float>, id: String, wide: Bool) -> some View {
        let layout = wide ? AnyLayout(HStackLayout(spacing: 10)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
        return layout {
            Label(title, systemImage: icon)
                .bold()
                .frame(maxWidth: wide ? 155 : .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            Slider(value: value)
                .tint(GameColors.primaryButton)
                .frame(minHeight: 44)
                .accessibilityLabel(title)
                .accessibilityIdentifier(id)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, wide ? 10 : 13)
        .padding(.vertical, wide ? 2 : 10)
        .background { GameInsetPanel() }
    }
}

#Preview {
    SettingsView(musicVolume: .constant(0.4), soundEffectsVolume: .constant(0.5), beeEffectsVolume: .constant(0.5))
}
