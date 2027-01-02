import Foundation

struct LWUser: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let displayName: String?
    let username: String?
    let slug: String?
    let pageUrl: String?
    let karma: Double?
    let postCount: Int?
    let bio: String?
    let createdAt: Date?
    let profileImageId: String?

    enum CodingKeys: String, CodingKey {
        case id = "_id"
        case displayName
        case username
        case slug
        case pageUrl
        case karma
        case postCount
        case bio
        case createdAt
        case profileImageId
    }

    init(
        id: String,
        displayName: String? = nil,
        username: String? = nil,
        slug: String? = nil,
        pageUrl: String? = nil,
        karma: Double? = nil,
        postCount: Int? = nil,
        bio: String? = nil,
        createdAt: Date? = nil,
        profileImageId: String? = nil
    ) {
        self.id = id
        self.displayName = displayName
        self.username = username
        self.slug = slug
        self.pageUrl = pageUrl
        self.karma = karma
        self.postCount = postCount
        self.bio = bio
        self.createdAt = createdAt
        self.profileImageId = profileImageId
    }

    var name: String {
        let display = displayName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !display.isEmpty { return display }
        if let username, !username.isEmpty { return username }
        return "Forum"
    }

    var handle: String {
        if let username, !username.isEmpty { return "@\(username)" }
        if let slug, !slug.isEmpty { return "@\(slug)" }
        return ""
    }

    var profileSlug: String? {
        if let slug, !slug.isEmpty { return slug }
        if let username, !username.isEmpty { return username }
        return nil
    }

    var initials: String {
        let parts = name.split(whereSeparator: \.isWhitespace)
        let first = parts.first?.first
        let second = parts.dropFirst().first?.first
        let characters = [first, second].compactMap { $0 }
        if characters.isEmpty { return "LW" }
        return String(characters).uppercased()
    }
}

struct LWTag: Codable, Hashable, Sendable {
    let name: String?
    let slug: String?
}

struct LWSocialPreview: Codable, Hashable, Sendable {
    let imageUrl: String?
}

struct LWOriginalContents: Codable, Hashable, Sendable {
    let type: String?
}

struct LWRevision: Codable, Hashable, Sendable {
    let html: String?
    let markdown: String?
    let originalContents: LWOriginalContents?
}

struct LWPost: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let title: String
    let slug: String?
    let pageUrl: String?
    let postedAt: Date?
    let modifiedAt: Date?
    let frontpageDate: Date?
    let curatedDate: Date?
    let baseScore: Double?
    let commentCount: Int?
    let wordCount: Int?
    let readTimeMinutes: Int?
    let voteCount: Double?
    let isBookmarked: Bool?
    let currentUserVote: String?
    let draft: Bool?
    let user: LWUser?
    let coauthors: [LWUser]?
    let tags: [LWTag]?
    let contents: LWRevision?
    let socialPreviewData: LWSocialPreview?

    enum CodingKeys: String, CodingKey {
        case id = "_id"
        case title
        case slug
        case pageUrl
        case postedAt
        case modifiedAt
        case frontpageDate
        case curatedDate
        case baseScore
        case commentCount
        case wordCount
        case readTimeMinutes
        case voteCount
        case isBookmarked
        case currentUserVote
        case draft
        case user
        case coauthors
        case tags
        case contents
        case socialPreviewData
    }

    var authorNames: [String] {
        var names: [String] = []
        if let user { names.append(user.name) }
        if let coauthors {
            for coauthor in coauthors where !names.contains(coauthor.name) {
                names.append(coauthor.name)
            }
        }
        return names.isEmpty ? ["Forum"] : names
    }

    var authorLine: String {
        let names = authorNames
        if names.count == 1 { return names[0] }
        if names.count == 2 { return names.joined(separator: " and ") }
        return "\(names[0]), \(names[1]), and \(names.count - 2) more"
    }

    var primaryAuthor: LWUser? {
        user ?? coauthors?.first
    }

    var readTimeMinutesValue: Int {
        if let readTimeMinutes, readTimeMinutes > 0 { return readTimeMinutes }
        let words = wordCount ?? 0
        return max(1, Int(ceil(Double(words) / 238.0)))
    }

    var readTimeText: String {
        "\(readTimeMinutesValue) min read"
    }

    var url: URL? {
        if let pageUrl, let url = URL(string: pageUrl) { return url }
        return URL(string: "https://www.lesswrong.com/posts/\(id)")
    }

    var imageURL: URL? {
        guard let raw = socialPreviewData?.imageUrl,
              let url = URL(string: raw),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return nil
        }
        return url
    }

    var scoreText: String {
        let value = baseScore ?? 0
        if abs(value.rounded() - value) < 0.01 {
            return String(Int(value.rounded()))
        }
        return String(format: "%.1f", value)
    }

    var tagLine: String {
        let names = (tags ?? []).compactMap(\.name).filter { !$0.isEmpty }
        return names.prefix(2).joined(separator: " · ")
    }

    func ageText(now: Date = Date()) -> String {
        LWPost.ageText(for: postedAt, now: now)
    }

    static func ageText(for date: Date?, now: Date = Date()) -> String {
        guard let date else { return "" }
        let seconds = max(0, now.timeIntervalSince(date))
        if seconds < 60 { return "now" }
        let minutes = Int(seconds / 60)
        if minutes < 60 { return "\(minutes)m" }
        let hours = minutes / 60
        if hours < 24 { return "\(hours)h" }
        let days = hours / 24
        if days < 30 { return "\(days)d" }
        let months = days / 30
        if months < 12 { return "\(months)mo" }
        return "\(max(1, days / 365))y"
    }

    var isEditableMarkdownDraft: Bool {
        draft == true && contents?.originalContents?.type == "markdown"
    }
}

struct LWComment: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let parentCommentId: String?
    let topLevelCommentId: String?
    let contents: LWRevision?
    let user: LWUser?
    let baseScore: Double?
    let currentUserVote: String?
    let postedAt: Date?

    enum CodingKeys: String, CodingKey {
        case id = "_id"
        case parentCommentId
        case topLevelCommentId
        case contents
        case user
        case baseScore
        case currentUserVote
        case postedAt
    }

    var authorName: String {
        user?.name ?? "Forum"
    }
}

enum FeedMode: String, CaseIterable, Hashable, Identifiable, Sendable {
    case recommended
    case recent
    case top

    var id: String { rawValue }

    var title: String {
        switch self {
        case .recommended: return "Recommended"
        case .recent: return "Recent"
        case .top: return "Top"
        }
    }

    func title(for forum: Forum) -> String {
        switch (self, forum) {
        case (.recommended, .eaForum):
            return "Featured"
        case (.recent, .eaForum):
            return "New & upvoted"
        default:
            return title
        }
    }

    var apiView: String {
        switch self {
        case .recommended: return "magic"
        case .recent: return "new"
        case .top: return "top"
        }
    }
}
