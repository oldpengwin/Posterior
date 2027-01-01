import SwiftUI

enum Forum: String, Codable, CaseIterable, Hashable, Identifiable, Sendable {
    case lessWrong
    case eaForum
    case alignmentForum

    var id: String { rawValue }

    var title: String {
        switch self {
        case .lessWrong: return "LessWrong"
        case .eaForum: return "EA Forum"
        case .alignmentForum: return "Alignment Forum"
        }
    }

    var menuTitle: String {
        switch self {
        case .lessWrong: return "LessWrong"
        case .eaForum: return "Effective Altruism"
        case .alignmentForum: return "Alignment Forum"
        }
    }

    var tabTitle: String {
        switch self {
        case .lessWrong: return "LessWrong"
        case .eaForum: return "EA Forum"
        case .alignmentForum: return "Alignment"
        }
    }

    var accountName: String { title }

    var baseURL: URL {
        switch self {
        case .lessWrong: return URL(string: "https://www.lesswrong.com")!
        case .eaForum: return URL(string: "https://forum.effectivealtruism.org")!
        case .alignmentForum: return URL(string: "https://www.alignmentforum.org")!
        }
    }

    var graphQLURL: URL { baseURL.appendingPathComponent("graphql") }
    var searchURL: URL { baseURL.appendingPathComponent("api/search") }

    var supportsAccounts: Bool { true }
    var supportsDrafts: Bool { true }
    var supportsProfiles: Bool { true }

    var theme: ForumTheme { ForumTheme(forum: self) }
}

/// A source's live visual language. LessWrong and the Alignment Forum use the
/// editorial paper theme; the EA Forum uses its white/teal card world.
struct ForumTheme: Sendable {
    let forum: Forum

    var page: Color {
        switch forum {
        case .lessWrong: return .lwPage
        case .eaForum: return .forumDynamic(light: 0xF7F8FA, dark: 0x101416)
        case .alignmentForum: return .forumDynamic(light: 0xF8F5EE, dark: 0x191713)
        }
    }

    var paper: Color {
        switch forum {
        case .lessWrong: return .lwPaper
        case .eaForum: return .forumDynamic(light: 0xFFFFFF, dark: 0x191F21)
        case .alignmentForum: return .forumDynamic(light: 0xFFFFFF, dark: 0x24211B)
        }
    }

    var primary: Color {
        switch forum {
        case .lessWrong: return .lwMoss
        case .eaForum: return .forumDynamic(light: 0x0C8799, dark: 0x65C7D4)
        case .alignmentForum: return .forumDynamic(light: 0x4250B1, dark: 0xA6ABFF)
        }
    }

    var link: Color {
        switch forum {
        case .lessWrong: return .lwLink
        case .eaForum: return .forumDynamic(light: 0x0C8799, dark: 0x7CD9E5)
        case .alignmentForum: return .forumDynamic(light: 0x4250B1, dark: 0xA6ABFF)
        }
    }

    var textPrimary: Color {
        switch forum {
        case .lessWrong: return .lwTextPrimary
        case .eaForum: return .forumDynamic(light: 0x0B1D19, dark: 0xF1F5F4)
        case .alignmentForum: return .forumDynamic(light: 0x1A1A1A, dark: 0xF3EFE6)
        }
    }

    var textSecondary: Color {
        switch forum {
        case .lessWrong: return .lwTextSecondary
        case .eaForum: return .forumDynamic(light: 0x5A6A6D, dark: 0xAAB6B9)
        case .alignmentForum: return .forumDynamic(light: 0x5C5C5C, dark: 0xB0ACA3)
        }
    }

    var hairline: Color {
        switch forum {
        case .lessWrong: return .lwHairline
        case .eaForum: return .forumDynamic(light: 0xDDE2E6, dark: 0x2A3336)
        case .alignmentForum: return .forumDynamic(light: 0xE3DFD7, dark: 0x3A362F)
        }
    }

    var highlight: Color {
        switch forum {
        case .lessWrong: return .lwHighlight
        case .eaForum: return primary.opacity(0.16)
        case .alignmentForum: return primary.opacity(0.16)
        }
    }

    var serifHeadings: Bool {
        switch forum {
        case .lessWrong, .alignmentForum: return true
        case .eaForum: return false
        }
    }

    var usesCardGrid: Bool {
        forum == .eaForum
    }
}
