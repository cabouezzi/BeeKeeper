//
//  ConfirmableButton.swift
//  BeeKeeper
//
//  Created by Chaniel Abou-Ezzi on 6/20/25.
//

import SwiftUI

private struct PlayPopSoundKey: EnvironmentKey {
    static let defaultValue: () -> Void = {}
}

extension EnvironmentValues {
    var playPopSound: () -> Void {
        get { self[PlayPopSoundKey.self] }
        set { self[PlayPopSoundKey.self] = newValue }
    }
}

struct ConfirmableButton<
    Label: View,
    OkLabel: View,
    CancelLabel: View
>: View {
    @Environment(\.playPopSound) private var playPopSound
    let action: () -> Void
    let label: () -> Label
    let okLabel: () -> OkLabel
    let cancelLabel: () -> CancelLabel
    
    @State private var isConfirming = false
    
    init(action: @escaping () -> Void,
         @ViewBuilder label: @escaping () -> Label,
         @ViewBuilder okLabel: @escaping () -> OkLabel,
         @ViewBuilder cancelLabel: @escaping () -> CancelLabel) {
        self.action = action
        self.label = label
        self.okLabel = okLabel
        self.cancelLabel = cancelLabel
    }
    
    // Convenience init with title and optional OK/Cancel button text strings
    init(
        _ title: String,
        okText: String = "OK",
        cancelText: String = "Cancel",
        action: @escaping () -> Void
    ) where Label == Text, OkLabel == Text, CancelLabel == Text {
        self.init(
            action: action,
            label: { Text(title) },
            okLabel: { Text(okText) },
            cancelLabel: { Text(cancelText) }
        )
    }
    
    var body: some View {
        if isConfirming {
            HStack(spacing: 12) {
                Button(action: {
                    action()
                    isConfirming = false
                    playPopSound()
                }) {
                    okLabel()
                }
                
                Button(action: {
                    isConfirming = false
                    playPopSound()
                }) {
                    cancelLabel()
                }
            }
        } else {
            Button(action: {
                isConfirming = true
                playPopSound()
            }) {
                label()
            }
        }
    }
}
