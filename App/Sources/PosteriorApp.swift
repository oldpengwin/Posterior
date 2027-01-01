import SwiftUI

@main
@MainActor
struct PosteriorApp: App {
    @State private var app = AppEnvironment.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .preferredColorScheme(app.settings.colorScheme)
                .tint(app.selectedForum.theme.primary)
                .task { await app.bootstrap() }
        }
        .backgroundTask(.appRefresh("com.oxfrost.posterior.cleanup")) {
            await AppEnvironment.shared.backgroundCleanup()
        }
    }
}
