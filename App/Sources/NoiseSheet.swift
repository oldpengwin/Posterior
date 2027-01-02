import SwiftUI

struct NoiseSheet: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var settings = app.settings
        let theme = app.selectedForum.theme

        Form {
            Section {
                Picker(
                    "Noise",
                    selection: Binding(
                        get: { app.noise.selectedType },
                        set: { type in
                            settings.noiseType = type.rawValue
                            if app.noise.isPlaying { app.noise.start() }
                        }
                    )
                ) {
                    ForEach(NoiseType.allCases) { type in
                        Text(type.title).tag(type)
                    }
                }
                .pickerStyle(.segmented)
            } header: {
                Text("Sound")
            } footer: {
                Text("White is flat. Grey follows an inverse A-weighting curve. Brown rolls off toward the low end.")
            }
            .listRowBackground(theme.paper)

            Section {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Volume")
                        Spacer()
                        Text("\(Int(settings.noiseVolume * 100))%")
                            .monospacedDigit()
                            .foregroundStyle(theme.textSecondary)
                    }
                    Slider(
                        value: Binding(
                            get: { settings.noiseVolume },
                            set: { app.noise.setVolume($0) }
                        ),
                        in: 0...1
                    )
                    .tint(theme.primary)
                }
            }
            .listRowBackground(theme.paper)

            Section {
                Picker("Timer", selection: $settings.noiseTimerMinutes) {
                    Text("Off").tag(0)
                    Text("15 minutes").tag(15)
                    Text("30 minutes").tag(30)
                    Text("60 minutes").tag(60)
                }
                .onChange(of: settings.noiseTimerMinutes) { _, _ in
                    app.noise.refreshTimer()
                }

                if let remaining = app.noise.remaining {
                    Label(timerText(remaining), systemImage: "timer")
                        .font(.footnote)
                        .foregroundStyle(theme.textSecondary)
                        .monospacedDigit()
                }
            } header: {
                Text("Timer")
            }
            .listRowBackground(theme.paper)

            Section {
                Button {
                    // Reading noise is independent of narration; the shared
                    // audio session keeps both alive.
                    app.noise.toggle()
                } label: {
                    Label(
                        app.noise.isPlaying ? "Stop Noise" : "Play Noise",
                        systemImage: app.noise.isPlaying ? "stop.fill" : "play.fill"
                    )
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(theme.primary)

                if let error = app.noise.errorMessage {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(Color.lwError)
                }
            } footer: {
                Text("Noise plays alongside narration and continues while your phone is locked.")
            }
            .listRowBackground(theme.paper)
        }
        .scrollContentBackground(.hidden)
        .background(theme.page.ignoresSafeArea())
        .navigationTitle("Reading Noise")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Done") { dismiss() }
            }
        }
    }

    private func timerText(_ remaining: TimeInterval) -> String {
        let total = Int(remaining.rounded(.up))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
