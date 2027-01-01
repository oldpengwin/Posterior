import SwiftUI

struct SourceSwitcherBar: View {
    @Environment(AppEnvironment.self) private var app

    var body: some View {
        let theme = app.selectedForum.theme

        HStack(spacing: 10) {
            Menu {
                ForEach(Forum.allCases) { forum in
                    Button {
                        Task { await app.selectForum(forum) }
                    } label: {
                        if forum == app.selectedForum {
                            Label(forum.menuTitle, systemImage: "checkmark")
                        } else {
                            Text(forum.menuTitle)
                        }
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    ForumWordmark(forum: app.selectedForum, compact: true)
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(theme.textSecondary)
                }
            }
            .fixedSize()
            .accessibilityLabel("Choose forum")

            Picker(
                "Forum",
                selection: Binding(
                    get: { app.selectedForum },
                    set: { forum in
                        guard forum != app.selectedForum else { return }
                        Task { await app.selectForum(forum) }
                    }
                )
            ) {
                ForEach(Forum.allCases) { forum in
                    Text(forum.tabTitle).tag(forum)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .tint(theme.primary)
            .accessibilityIdentifier("forumPicker")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(theme.page)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(theme.hairline)
                .frame(height: 0.5)
        }
        .accessibilityIdentifier("sourceSwitcher")
    }
}

struct ForumWordmark: View {
    let forum: Forum
    var compact = false

    var body: some View {
        let theme = forum.theme
        switch forum {
        case .lessWrong:
            Text("LessWrong")
                .font(.lwDisplay(compact ? .subheadline : .title3, bold: true))
                .foregroundStyle(theme.textPrimary)
                .lineLimit(1)
        case .eaForum:
            HStack(spacing: compact ? 4 : 6) {
                Image(systemName: "lightbulb.fill")
                    .font(compact ? .caption : .subheadline)
                Text("EA Forum")
                    .font(.system(compact ? .subheadline : .headline, weight: .bold))
                    .lineLimit(1)
            }
            .foregroundStyle(theme.primary)
        case .alignmentForum:
            Text(compact ? "AI Alignment" : "AI Alignment Forum")
                .font(.system(size: compact ? 12 : 14, weight: .semibold))
                .tracking(compact ? 0.2 : 0.5)
                .textCase(.uppercase)
                .foregroundStyle(theme.textPrimary)
                .lineLimit(1)
        }
    }
}
