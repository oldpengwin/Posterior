import SwiftUI
import UIKit

extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha
        )
    }

    static func lwDynamic(light: UInt32, dark: UInt32) -> UIColor {
        UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        }
    }

    static let lwPage = UIColor.lwDynamic(light: 0xF8F4EE, dark: 0x262626)
    static let lwPaper = UIColor.lwDynamic(light: 0xFFFFFF, dark: 0x000000)
    static let lwMoss = UIColor.lwDynamic(light: 0x426C46, dark: 0x869F8A)
    static let lwMossFill = UIColor.lwDynamic(light: 0x5F9B65, dark: 0x5F9B65)
    static let lwLink = UIColor.lwDynamic(light: 0x327E09, dark: 0x9DBE90)
    static let lwError = UIColor.lwDynamic(light: 0xBF360C, dark: 0xFF8A65)

    static let lwTextPrimary: UIColor = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(white: 1, alpha: 0.87)
            : UIColor(white: 0, alpha: 0.87)
    }

    static let lwTextSecondary: UIColor = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(white: 1, alpha: 0.60)
            : UIColor(white: 0, alpha: 0.60)
    }

    static let lwHairline: UIColor = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(white: 1, alpha: 0.12)
            : UIColor(white: 0, alpha: 0.10)
    }

    static let lwHighlight: UIColor = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 134 / 255, green: 159 / 255, blue: 138 / 255, alpha: 0.26)
            : UIColor(red: 95 / 255, green: 155 / 255, blue: 101 / 255, alpha: 0.18)
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(uiColor: UIColor(hex: hex))
    }

    static func forumDynamic(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }

    static let lwPage = Color(uiColor: .lwPage)
    static let lwPaper = Color(uiColor: .lwPaper)
    static let lwMoss = Color(uiColor: .lwMoss)
    static let lwMossFill = Color(uiColor: .lwMossFill)
    static let lwLink = Color(uiColor: .lwLink)
    static let lwError = Color(uiColor: .lwError)
    static let lwTextPrimary = Color(uiColor: .lwTextPrimary)
    static let lwTextSecondary = Color(uiColor: .lwTextSecondary)
    static let lwHairline = Color(uiColor: .lwHairline)
    static let lwHighlight = Color(uiColor: .lwHighlight)
}

extension Font {
    static func lwSerif(_ style: Font.TextStyle, weight: Font.Weight = .regular) -> Font {
        .system(style, design: .serif, weight: weight)
    }

    /// ET Book is LessWrong's header face. It is used for display moments
    /// (wordmark, feed titles, article headings, focus word), while New York
    /// carries long-form body text.
    static func lwDisplay(_ style: Font.TextStyle, bold: Bool = false) -> Font {
        let size: CGFloat
        switch style {
        case .largeTitle: size = 34
        case .title: size = 28
        case .title2: size = 22
        case .title3: size = 20
        case .headline: size = 17
        case .subheadline: size = 15
        case .body: size = 17
        case .callout: size = 16
        case .footnote: size = 13
        case .caption: size = 12
        case .caption2: size = 11
        @unknown default: size = 17
        }
        return .custom(bold ? "ETBembo-BoldLF" : "ETBembo-RomanLF", size: size, relativeTo: style)
    }

    static func lwDisplay(size: CGFloat, relativeTo style: Font.TextStyle = .largeTitle, bold: Bool = false) -> Font {
        .custom(bold ? "ETBembo-BoldLF" : "ETBembo-RomanLF", size: size, relativeTo: style)
    }

    static let lwWordmark = Font.custom("ETBembo-RomanLF", size: 23, relativeTo: .title2)
}

extension View {
    /// The site uses a paper panel on its page ground. Lists in this app keep
    /// the same relationship instead of turning every row into a rounded card.
    func lwPaperPanel() -> some View {
        self
            .background(Color.lwPaper)
            .overlay(alignment: .top) { Rectangle().fill(Color.lwHairline).frame(height: 0.5) }
            .overlay(alignment: .bottom) { Rectangle().fill(Color.lwHairline).frame(height: 0.5) }
    }
}
