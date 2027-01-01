import SwiftUI

struct LoginView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dismiss) private var dismiss

    @State private var username = ""
    @State private var password = ""
    @FocusState private var focusedField: Field?

    private enum Field {
        case username
        case password
    }

    var body: some View {
        Form {
            Section {
                TextField("Email or username", text: $username)
                    .textContentType(.username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($focusedField, equals: .username)
                    .submitLabel(.next)
                    .onSubmit { focusedField = .password }
                SecureField("Password", text: $password)
                    .textContentType(.password)
                    .focused($focusedField, equals: .password)
                    .submitLabel(.go)
                    .onSubmit { Task { await submit() } }
            } header: {
                Text("\(app.selectedForum.accountName) account")
            }
            .listRowBackground(Color.lwPaper)

            Section {
                Button {
                    Task { await submit() }
                } label: {
                    HStack(spacing: 8) {
                        Spacer()
                        if app.isSigningIn {
                            ProgressView()
                                .tint(.white)
                        }
                        Text(app.isSigningIn ? "Signing In" : "Sign In")
                            .fontWeight(.semibold)
                        Spacer()
                    }
                    .padding(.vertical, 3)
                }
                .buttonStyle(.borderedProminent)
                .tint(app.selectedForum.theme.primary)
                .disabled(app.isSigningIn || username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || password.isEmpty)
            }
            .listRowBackground(Color.lwPaper)

            if let error = app.authError {
                Section {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(Color.lwError)
                }
                .listRowBackground(Color.lwPaper)
            }

            Section {
                Text("Your password goes directly to \(app.selectedForum.accountName) over HTTPS. This app never stores it. Only the returned session token is kept in this device’s Keychain.")
                    .font(.footnote)
                    .foregroundStyle(Color.lwTextSecondary)
            } footer: {
                Link("Forgot your password?", destination: app.selectedForum.baseURL.appendingPathComponent("login"))
                    .font(.footnote)
            }
            .listRowBackground(Color.lwPaper)
        }
        .scrollContentBackground(.hidden)
        .background(Color.lwPage.ignoresSafeArea())
        .navigationTitle("Sign In")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }
        }
        .onAppear {
            app.clearAuthError()
        }
    }

    private func submit() async {
        guard !app.isSigningIn else { return }
        let succeeded = await app.signIn(username: username, password: password)
        if succeeded {
            dismiss()
        }
    }
}
