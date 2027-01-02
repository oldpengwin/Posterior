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
                        HStack(spacing: 10) {
                            ForumMark(forum: forum)
                                .frame(width: 26, height: 26)
                            ForumName(forum: forum, style: .menu)
                            Spacer(minLength: 8)
                            if forum == app.selectedForum {
                                Image(systemName: "checkmark")
                                    .font(.footnote.weight(.semibold))
                            }
                        }
                    }
                    .accessibilityIdentifier("forum-option-\(forum.rawValue)")
                }
            } label: {
                HStack(spacing: 10) {
                    // The site mark stays outside the selection box. It is the
                    // current official mark for the selected site.
                    ForumMark(forum: app.selectedForum)
                        .frame(width: 38, height: 38)

                    HStack(spacing: 8) {
                        ForumName(forum: app.selectedForum, style: .bar)
                        Image(systemName: "chevron.down")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(theme.textSecondary)
                    }
                    .padding(.leading, 12)
                    .padding(.trailing, 10)
                    .frame(height: 38)
                    .background(theme.paper, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(theme.hairline, lineWidth: 0.5)
                    }
                }
                .padding(.vertical, 4)
                .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .accessibilityIdentifier("forumMenu")
            .accessibilityLabel("Forum: \(app.selectedForum.title)")
            .fixedSize()
            // A SwiftUI Menu can keep its label control from the previous
            // source until the next presentation. Give it a new identity with
            // the selection so the visible brand is never one tap behind.
            .id(app.selectedForum)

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

/// The marks are the sites' own current assets: the LessWrong compass comes
/// from the live site favicon, the EA Forum lightbulb from the site/source,
/// and the Alignment Forum uses the compass its LessWrong-based site carries.
/// They are drawn outside the selection box and are large.
struct ForumMark: View {
    let forum: Forum

    var body: some View {
        let theme = forum.theme
        Group {
            switch forum {
            case .lessWrong, .alignmentForum:
                Image("LessWrongMark")
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(theme.textPrimary)
            case .eaForum:
                Image("EAForumLogo")
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(theme.primary)
            }
        }
        .accessibilityHidden(true)
    }
}

/// The site names are typeset in the companies' own display faces and casing:
/// LessWrong and the Alignment Forum use the site's ET Book caps, while the EA
/// Forum uses its sans.
struct ForumName: View {
    enum Style: Equatable {
        case bar
        case menu
    }

    let forum: Forum
    let style: Style

    var body: some View {
        let theme = forum.theme
        switch forum {
        case .lessWrong:
            Text("LESSWRONG")
                .font(displayFont(theme: theme, size: style == .bar ? 17 : 14))
                .tracking(style == .bar ? 0.4 : 0.3)
                .lineLimit(1)
                .foregroundStyle(theme.textPrimary)
        case .eaForum:
            Text("Effective Altruism Forum")
                .font(.system(size: style == .bar ? 16 : 13, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(style == .bar ? 0.78 : 0.9)
                .foregroundStyle(theme.textPrimary)
        case .alignmentForum:
            Text("AI ALIGNMENT FORUM")
                .font(displayFont(theme: theme, size: style == .bar ? 15 : 12))
                .tracking(style == .bar ? 0.5 : 0.35)
                .lineLimit(1)
                .minimumScaleFactor(style == .bar ? 0.8 : 0.9)
                .foregroundStyle(theme.textPrimary)
        }
    }

    private func displayFont(theme: ForumTheme, size: CGFloat) -> Font {
        theme.serifHeadings
            ? .lwDisplay(size: size, bold: true)
            : .system(size: size, weight: .semibold)
    }
}
