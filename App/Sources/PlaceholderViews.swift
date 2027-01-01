import SwiftUI

struct LibraryView: View {
    var body: some View {
        ContentUnavailableView(
            "No saved posts",
            systemImage: "bookmark",
            description: Text("Posts you save for offline reading will appear here for three days.")
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.lwPage.ignoresSafeArea())
        .navigationTitle("Library")
    }
}

struct SearchView: View {
    var body: some View {
        ContentUnavailableView(
            "Find readers",
            systemImage: "magnifyingglass",
            description: Text("Search LessWrong profiles by name.")
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.lwPage.ignoresSafeArea())
        .navigationTitle("Search")
    }
}
