import SwiftUI

enum AppTab: Hashable {
    case home
    case library
    case search
    case you
}

struct RootView: View {
    @State private var selection: AppTab = .home

    var body: some View {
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
        }
        .tabViewStyle(.sidebarAdaptable)
    }
}
