import AVFoundation
import SwiftUI

struct NarrationSettingsView: View {
    @Environment(AppEnvironment.self) private var app

    var body: some View {
        @Bindable var settings = app.settings
        let voices = NarrationVoiceCatalog.englishVoices()
        let theme = app.selectedForum.theme

        Form {
            Section {
                Picker("Voice", selection: $settings.speechVoiceIdentifier) {
                    Text("Best Available").tag(String?.none)
                    ForEach(voices, id: \.identifier) { voice in
                        Text(NarrationVoiceCatalog.displayName(for: voice))
                            .tag(Optional(voice.identifier))
                    }
                }
            } header: {
                Text("Voice")
            } footer: {
                Text("Posterior uses the voices installed on this device and chooses the highest-quality English voice by default. Enhanced and Premium voices sound more natural; install them in Settings > Accessibility > Spoken Content > Voices.")
            }
            .listRowBackground(Color.lwPaper)

            Section {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Speed")
                        Spacer()
                        Text(String(format: "%.2f×", settings.speechSpeed))
                            .monospacedDigit()
                            .foregroundStyle(Color.lwTextSecondary)
                    }
                    Slider(
                        value: $settings.speechSpeed,
                        in: 0.5...2.0,
                        step: 0.05,
                        onEditingChanged: { editing in
                            if !editing { app.narration.reconfigureIfNeeded() }
                        }
                    )
                    .tint(theme.primary)
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Pitch")
                        Spacer()
                        Text(String(format: "%.2f", settings.speechPitch))
                            .monospacedDigit()
                            .foregroundStyle(Color.lwTextSecondary)
                    }
                    Slider(
                        value: $settings.speechPitch,
                        in: 0.85...1.15,
                        step: 0.05,
                        onEditingChanged: { editing in
                            if !editing { app.narration.reconfigureIfNeeded() }
                        }
                    )
                    .tint(theme.primary)
                }
            } header: {
                Text("Delivery")
            } footer: {
                Text("Speed and pitch are applied when narration is prepared. Changing them restarts the current narration at the same sentence.")
            }
            .listRowBackground(Color.lwPaper)

            Section {
                Label("Narration continues while your phone is locked.", systemImage: "lock")
                    .font(.footnote)
                    .foregroundStyle(Color.lwTextSecondary)
                Label("Text, Focus, and Captions share the same transport.", systemImage: "captions.bubble")
                    .font(.footnote)
                    .foregroundStyle(Color.lwTextSecondary)
            }
            .listRowBackground(Color.lwPaper)
        }
        .scrollContentBackground(.hidden)
        .background(Color.lwPage.ignoresSafeArea())
        .navigationTitle("Narration")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: settings.speechVoiceIdentifier) { _, _ in
            app.narration.reconfigureIfNeeded()
        }
    }
}
