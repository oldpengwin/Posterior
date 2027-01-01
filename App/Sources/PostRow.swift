import SwiftUI

struct PostRow: View {
    let post: LWPost

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            scoreRail
            VStack(alignment: .leading, spacing: 6) {
                Text(post.title)
                    .font(.lwSerif(.title3, weight: .semibold))
                    .foregroundStyle(Color.lwTextPrimary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)

                metadata

                if !post.tagLine.isEmpty {
                    Text(post.tagLine)
                        .font(.caption)
                        .foregroundStyle(Color.lwTextSecondary)
                        .lineLimit(1)
                }

                HStack(spacing: 5) {
                    Image(systemName: "bubble.right")
                        .imageScale(.small)
                    Text(commentText)
                }
                .font(.caption)
                .foregroundStyle(Color.lwTextSecondary)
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
                .foregroundStyle(Color.lwMoss)
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(Color.lwHighlight)
                .clipShape(Capsule())
            Text("pts")
                .font(.caption2)
                .foregroundStyle(Color.lwTextSecondary)
        }
        .frame(width: 42)
    }

    private var metadata: some View {
        (Text(post.authorLine)
            + Text("  ·  ")
            + Text(post.ageText())
            + Text("  ·  ")
            + Text(post.readTimeText))
            .font(.footnote)
            .foregroundStyle(Color.lwTextSecondary)
            .lineLimit(2)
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
