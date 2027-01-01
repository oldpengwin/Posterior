import SwiftUI

@main
@MainActor
struct LessWrongReaderApp: App {
    @State private var app = AppEnvironment.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .preferredColorScheme(app.settings.colorScheme)
                .tint(Color.lwMoss)
                .task { await app.bootstrap() }
        }
    }
}
