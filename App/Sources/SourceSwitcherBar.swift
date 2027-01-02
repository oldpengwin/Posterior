import SwiftUI

struct SourceSwitcherBar: View {
    @Environment(AppEnvironment.self) private var app

    var body: some View {
        let theme = app.selectedForum.theme

        HStack(spacing: 0) {
            Spacer(minLength: 0)

            Menu {
                ForEach(Forum.allCases) { forum in
                    Button {
                        guard forum != app.selectedForum else { return }
                        Task { await app.selectForum(forum) }
                    } label: {
                        if forum == app.selectedForum {
                            Label(forum.menuTitle, systemImage: "checkmark")
                        } else {
                            Text(forum.menuTitle)
                        }
                    }
                    .accessibilityIdentifier("forum-option-\(forum.rawValue)")
                }
            } label: {
                HStack(spacing: 7) {
                    ForumBrand(forum: app.selectedForum)
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(theme.textSecondary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("forumMenu")
            .accessibilityLabel("Forum: \(app.selectedForum.title)")
            .fixedSize()

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 4)
        .background(theme.page)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(theme.hairline)
                .frame(height: 0.5)
        }
        .accessibilityIdentifier("sourceSwitcher")
    }
}

/// The brand marks are the sites' own assets: the LessWrong wordmark and the
/// EA Forum lightbulb are copied from the live sites/source, not redrawn.
struct ForumBrand: View {
    let forum: Forum
    var compact = false

    var body: some View {
        let theme = forum.theme
        switch forum {
        case .lessWrong:
            Image("LessWrongLogo")
                .resizable()
                .scaledToFit()
                .frame(height: compact ? 18 : 22)
                .accessibilityLabel("LessWrong")
        case .eaForum:
            HStack(spacing: compact ? 4 : 6) {
                Image("EAForumLogo")
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: compact ? 18 : 22, height: compact ? 18 : 22)
                    .foregroundStyle(theme.primary)
                Text("EA Forum")
                    .font(.system(size: compact ? 14 : 16, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(theme.textPrimary)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("EA Forum")
        case .alignmentForum:
            Text("AI Alignment Forum")
                .font(theme.serifHeadings
                    ? .lwDisplay(size: compact ? 12 : 13, bold: true)
                    : .system(size: compact ? 12 : 13, weight: .semibold))
                .tracking(compact ? 0.3 : 0.55)
                .textCase(.uppercase)
                .foregroundStyle(theme.textPrimary)
                .lineLimit(1)
                .accessibilityLabel("AI Alignment Forum")
        }
    }
}
