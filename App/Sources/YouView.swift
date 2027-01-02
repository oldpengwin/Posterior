import SwiftUI

struct YouView: View {
    @Environment(AppEnvironment.self) private var app
    @State private var showLogin = false
    @State private var showSignOut = false

    var body: some View {
        @Bindable var settings = app.settings

        Form {
            Section {
                HStack(spacing: 14) {
                    Image("PosteriorMark")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 56, height: 56)
                        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                        .accessibilityLabel("Posterior")
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Posterior")
                            .font(.lwDisplay(.title2, bold: true))
                            .foregroundStyle(Color.lwTextPrimary)
                        Text("Private forum reader")
                            .font(.footnote)
                            .foregroundStyle(Color.lwTextSecondary)
                    }
                }
                .padding(.vertical, 4)
            }
            .listRowBackground(Color.lwPaper)

            if let user = app.currentUser {
                Section {
                    HStack(spacing: 14) {
                        LWMonogram(user: user, size: 56)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(user.name)
                                .font(.headline)
                                .foregroundStyle(Color.lwTextPrimary)
                            if !user.handle.isEmpty {
                                Text(user.handle)
                                    .font(.subheadline)
                                    .foregroundStyle(Color.lwTextSecondary)
                            }
                        }
                    }
                    .padding(.vertical, 4)

                    LabeledContent("Karma", value: user.karma.map { String(format: "%.0f", $0) } ?? "—")
                    LabeledContent("Posts", value: user.postCount.map(String.init) ?? "—")

                    NavigationLink {
                        ProfileView(seed: user)
                    } label: {
                        Label("View Profile", systemImage: "person.crop.circle")
                    }
                }
                .listRowBackground(Color.lwPaper)

                Section {
                    Button("Sign Out", role: .destructive) {
                        showSignOut = true
                    }
                    .disabled(app.isSigningIn)
                }
                .listRowBackground(Color.lwPaper)
            } else if app.isRestoringSession {
                Section {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Checking your \(app.selectedForum.accountName) session")
                            .foregroundStyle(Color.lwTextSecondary)
                    }
                }
                .listRowBackground(Color.lwPaper)
            } else {
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Your \(app.selectedForum.accountName) account")
                            .font(.headline)
                            .foregroundStyle(Color.lwTextPrimary)
                        Text("Read \(app.selectedForum.accountName) without an account. Sign in to write drafts in your own \(app.selectedForum.accountName) account.")
                            .font(.subheadline)
                            .foregroundStyle(Color.lwTextSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Button {
                            showLogin = true
                        } label: {
                            Text("Sign In")
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 2)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(app.selectedForum.theme.primary)
                    }
                    .padding(.vertical, 6)
                }
                .listRowBackground(Color.lwPaper)
            }

            if !app.isSignedIn, let notice = app.signOutNotice {
                Section {
                    Text(notice)
                        .font(.footnote)
                        .foregroundStyle(Color.lwTextSecondary)
                }
                .listRowBackground(Color.lwPaper)
            }

            Section {
                Picker("Theme", selection: $settings.appearance) {
                    ForEach(SettingsStore.Appearance.allCases) { appearance in
                        Text(appearance.title).tag(appearance)
                    }
                }
            } header: {
                Text("Appearance")
            } footer: {
                Text("Uses each forum’s light and dark palette.")
            }
            .listRowBackground(Color.lwPaper)

            Section {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Text Size")
                        Spacer()
                        Text("\(Int(settings.readerFontSize)) pt")
                            .foregroundStyle(Color.lwTextSecondary)
                            .monospacedDigit()
                    }
                    Slider(value: $settings.readerFontSize, in: 15...26, step: 1)
                        .tint(app.selectedForum.theme.primary)
                        .accessibilityLabel("Reading text size")
                        .accessibilityValue("\(Int(settings.readerFontSize)) points")
                    Text("Reading shapes attention. Make the type comfortable for you.")
                        .font(settings.dyslexiaMode
                            ? .custom("OpenDyslexic-Regular", size: settings.readerFontSize)
                            : .system(size: settings.readerFontSize, design: .serif))
                        .lineSpacing(max(0, (settings.readerLineSpacing - 1.65) * settings.readerFontSize))
                        .foregroundStyle(Color.lwTextPrimary)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 4)

                Toggle("Dyslexia mode", isOn: $settings.dyslexiaMode)
                    .tint(app.selectedForum.theme.primary)
                    .accessibilityHint("Uses the OpenDyslexic typeface for reading")

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Line spacing")
                        Spacer()
                        Text(String(format: "%.2g×", settings.readerLineSpacing))
                            .foregroundStyle(Color.lwTextSecondary)
                            .monospacedDigit()
                    }
                    Slider(value: $settings.readerLineSpacing, in: 1.3...2.3, step: 0.05)
                        .tint(app.selectedForum.theme.primary)
                        .accessibilityLabel("Line spacing")
                        .accessibilityValue(String(format: "%.2g times", settings.readerLineSpacing))
                }
                .padding(.vertical, 4)

                Toggle("Focus line", isOn: $settings.focusLineEnabled)
                    .tint(app.selectedForum.theme.primary)
                    .accessibilityHint("Dims everything except one line of the article")

            } header: {
                Text("Reading")
            } footer: {
                Text("Applies to articles, comments, narration, and notes. Dyslexia mode uses OpenDyslexic; line spacing and the focus line shape the reading view.")
            }
            .listRowBackground(Color.lwPaper)

            Section {
                NavigationLink {
                    NarrationSettingsView()
                } label: {
                    Label("Narration", systemImage: "waveform")
                }
            } header: {
                Text("Listening")
            } footer: {
                Text("Choose the installed Apple voice and its reading speed and pitch.")
            }
            .listRowBackground(Color.lwPaper)

            Section {
                Link("Source Code", destination: URL(string: "https://github.com/oldpengwin/Posterior")!)
                Text("Version 1.0")
                    .foregroundStyle(Color.lwTextSecondary)
                Text("Made by Frost. Independent of LessWrong, EA Forum, Alignment Forum, and Hacker News.")
                    .font(.footnote)
                    .foregroundStyle(Color.lwTextSecondary)
            } header: {
                Text("About")
            }
            .listRowBackground(Color.lwPaper)
        }
        .scrollContentBackground(.hidden)
        .background(Color.lwPage.ignoresSafeArea())
        .navigationTitle("You")
        .sheet(isPresented: $showLogin) {
            NavigationStack {
                LoginView()
            }
        }
        .confirmationDialog(
            "Sign out of \(app.selectedForum.accountName)?",
            isPresented: $showSignOut,
            titleVisibility: .visible
        ) {
            Button("Sign Out", role: .destructive) {
                Task { await app.signOut() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes the saved session from this device.")
        }
        .alert(
            "Couldn’t remove the session",
            isPresented: Binding(
                get: { app.authError != nil && !showLogin },
                set: { if !$0 { app.clearAuthError() } }
            )
        ) {
            Button("OK", role: .cancel) {
                app.clearAuthError()
            }
        } message: {
            Text(app.authError ?? "")
        }
    }
}

struct LWMonogram: View {
    let user: LWUser
    var size: CGFloat = 44

    var body: some View {
        Text(user.initials)
            .font(.system(size: size * 0.34, weight: .semibold, design: .serif))
            .foregroundStyle(Color.lwMoss)
            .frame(width: size, height: size)
            .background(Color.lwHighlight)
            .clipShape(Circle())
            .accessibilityHidden(true)
    }
}
