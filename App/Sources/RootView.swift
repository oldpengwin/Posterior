import SwiftUI

enum AppTab: Hashable {
    case home
    case library
    case search
    case you
    case notes
}

struct RootView: View {
    @Environment(AppEnvironment.self) private var app
    @State private var selection: AppTab = .home
    @State private var showNarration = false

    var body: some View {
        tabsWithAccessory
            .fullScreenCover(isPresented: $showNarration) {
                NavigationStack {
                    NarrationView()
                }
            }
    }

    @ViewBuilder
    private var tabsWithAccessory: some View {
        if #available(iOS 26.1, *) {
            tabs.tabViewBottomAccessory(
                isEnabled: app.narration.isActive && !app.isPostDetailVisible
            ) {
                NarrationMiniPlayer { showNarration = true }
            }
        } else {
            tabs.safeAreaInset(edge: .bottom, spacing: 0) {
                if app.narration.isActive && !app.isPostDetailVisible {
                    NarrationMiniPlayer { showNarration = true }
                        .background(.bar)
                }
            }
        }
    }

    private var tabs: some View {
        TabView(selection: $selection) {
            Tab("Home", systemImage: "house", value: AppTab.home) {
                NavigationStack {
                    HomeView()
                }
            }

            Tab("Library", systemImage: "bookmark", value: AppTab.library) {
                NavigationStack {
                    LibraryView()
                }
            }

            Tab("Search", systemImage: "magnifyingglass", value: AppTab.search) {
                NavigationStack {
                    SearchView()
                }
            }

            Tab("You", systemImage: "person", value: AppTab.you) {
                NavigationStack {
                    YouView()
                }
            }

            Tab("Notes", systemImage: "note.text", value: AppTab.notes) {
                NavigationStack {
                    NotesTabView()
                }
            }
        }
        .tabViewStyle(.automatic)
        // Reading-face switches must reach the app chrome as well as the
        // WKWebView/narration surfaces. Rebuilding the tab content applies the
        // OpenDyslexic Font values throughout without touching the selection.
        .id(app.settings.dyslexiaMode)
    }
}
