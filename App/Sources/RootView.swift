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

    private var tabsWithAccessory: some View {
        // The five tabs are always the bottom-most fixed navigation. The
        // narration player is an inset *above* them, never the iOS 26
        // `tabViewBottomAccessory` which can replace/minimise the tab bar while
        // audio is running. On a post the post owns this slot (see PostDetail).
        tabs.safeAreaInset(edge: .bottom, spacing: 0) {
            if app.narration.isActive && !app.isPostDetailVisible {
                NarrationMiniPlayer { showNarration = true }
                    .background(Color.lwPage)
            }
        }
    }

    @ViewBuilder
    private var tabs: some View {
        if #available(iOS 26.0, *) {
            // The five tabs may never minimise/hide while reading or while
            // narration/noise plays; only the reading chrome collapses.
            tabContent.tabBarMinimizeBehavior(.never)
        } else {
            tabContent
        }
    }

    private var tabContent: some View {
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
