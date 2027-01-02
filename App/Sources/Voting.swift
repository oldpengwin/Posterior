import Foundation
import SwiftUI

enum VoteDirection: String, Sendable {
    case up
    case down

    var voteType: String {
        switch self {
        case .up: return "smallUpvote"
        case .down: return "smallDownvote"
        }
    }

    var activeSuffix: String {
        switch self {
        case .up: return "Upvote"
        case .down: return "Downvote"
        }
    }
}

struct PostVoteState: Equatable, Sendable {
    var score: Double
    var currentUserVote: String?

    init(score: Double, currentUserVote: String?) {
        self.score = score
        self.currentUserVote = currentUserVote
    }

    init(post: LWPost) {
        self.score = post.baseScore ?? 0
        self.currentUserVote = post.currentUserVote
    }

    init(scoreText: String?, currentUserVote: String?) {
        self.score = Double(scoreText ?? "") ?? 0
        self.currentUserVote = currentUserVote
    }

    var direction: VoteDirection? {
        guard let currentUserVote else { return nil }
        if currentUserVote.hasSuffix(VoteDirection.up.activeSuffix) { return .up }
        if currentUserVote.hasSuffix(VoteDirection.down.activeSuffix) { return .down }
        return nil
    }

    var scoreText: String {
        if abs(score.rounded() - score) < 0.01 {
            return String(Int(score.rounded()))
        }
        return String(format: "%.1f", score)
    }

    static func voteType(for direction: VoteDirection, currentVote: String?) -> String {
        let alreadyActive = currentVote?.hasSuffix(direction.activeSuffix) ?? false
        return alreadyActive ? "neutral" : direction.voteType
    }
}

struct PostVoteBar: View {
    let state: PostVoteState
    let isVoting: Bool
    let theme: ForumTheme
    let vote: (VoteDirection) -> Void

    var body: some View {
        HStack(spacing: 18) {
            voteButton(.up)
            Text("\(state.scoreText) points")
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(theme.textPrimary)
                .accessibilityLabel("\(state.scoreText) points")
            voteButton(.down)
            if isVoting {
                ProgressView()
                    .controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(theme.paper)
        .overlay(alignment: .top) {
            Rectangle().fill(theme.hairline).frame(height: 0.5)
        }
    }

    private func voteButton(_ direction: VoteDirection) -> some View {
        let active = state.direction == direction
        return Button {
            vote(direction)
        } label: {
            Image(systemName: direction == .up ? "arrowtriangle.up.fill" : "arrowtriangle.down.fill")
                .font(.title3)
                .foregroundStyle(active ? (direction == .up ? theme.primary : Color.lwError) : theme.textSecondary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(direction == .up ? "Upvote" : "Downvote")
        .accessibilityAddTraits(active ? .isSelected : AccessibilityTraits())
        .disabled(isVoting)
    }
}
