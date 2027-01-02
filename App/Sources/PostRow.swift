import SwiftUI

struct PostRow: View {
    let post: LWPost
    var theme: ForumTheme = ForumTheme(forum: .lessWrong)

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            scoreRail
            VStack(alignment: .leading, spacing: 6) {
                Text(post.title)
                    .font(.lwDisplay(.title3, bold: true))
                    .foregroundStyle(theme.textPrimary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)

                metadata

                if !post.tagLine.isEmpty {
                    Text(post.tagLine)
                        .font(.caption)
                        .foregroundStyle(theme.textSecondary)
                        .lineLimit(1)
                }

                HStack(spacing: 5) {
                    Image(systemName: "bubble.right")
                        .imageScale(.small)
                    Text(commentText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                .font(.caption)
                .foregroundStyle(theme.textSecondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 15)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
    }

    private var scoreRail: some View {
        VStack(spacing: 2) {
            Text(post.scoreText)
                .font(.system(.footnote, design: .serif, weight: .semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .foregroundStyle(theme.primary)
                .frame(width: 32)
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .background(theme.highlight)
                .clipShape(Capsule())
            Text("pts")
                .font(.caption2)
                .foregroundStyle(theme.textSecondary)
                .lineLimit(1)
        }
        .frame(width: 46)
    }

    private var metadata: some View {
        (Text(post.authorLine)
            + Text("  ·  ")
            + Text(post.ageText())
            + Text("  ·  ")
            + Text(post.readTimeText))
            .font(.footnote)
            .foregroundStyle(theme.textSecondary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
    }

    private var commentText: String {
        guard let count = post.commentCount else { return "Comments" }
        if count == 0 { return "No comments" }
        if count == 1 { return "1 comment" }
        return "\(count) comments"
    }

    private var accessibilityLabel: String {
        "\(post.title). \(post.authorLine). \(post.ageText()). \(post.readTimeText). \(post.scoreText) points. \(commentText)."
    }
}
