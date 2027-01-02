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

/// The app's own typography switch. The reader HTML has the same switch in
/// its CSS; this covers SwiftUI reading surfaces (feed titles, narration,
/// notes and settings previews) with the official OpenDyslexic faces.
enum AppTypography {
    static let dyslexiaDefaultsKey = "settings.dyslexiaMode"

    static var dyslexiaEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: dyslexiaDefaultsKey) }
        set { UserDefaults.standard.set(newValue, forKey: dyslexiaDefaultsKey) }
    }

    static func size(for style: Font.TextStyle) -> CGFloat {
        switch style {
        case .largeTitle: return 34
        case .title: return 28
        case .title2: return 22
        case .title3: return 20
        case .headline: return 17
        case .subheadline: return 15
        case .body: return 17
        case .callout: return 16
        case .footnote: return 13
        case .caption: return 12
        case .caption2: return 11
        @unknown default: return 17
        }
    }

    static func dyslexic(_ size: CGFloat, relativeTo style: Font.TextStyle, bold: Bool) -> Font {
        .custom(bold ? "OpenDyslexic-Bold" : "OpenDyslexic-Regular", size: size, relativeTo: style)
    }

    /// Long-form reading text. The serif is the readable default; OpenDyslexic
    /// replaces it when the reader has asked for it.
    static func ui(_ style: Font.TextStyle, weight: Font.Weight = .regular) -> Font {
        if dyslexiaEnabled {
            let bold = weight == .bold || weight == .semibold
            return .custom(
                bold ? "OpenDyslexic-Bold" : "OpenDyslexic-Regular",
                size: size(for: style),
                relativeTo: style
            )
        }
        return .system(style, weight: weight)
    }

    static func reading(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        if dyslexiaEnabled {
            let bold = weight == .bold || weight == .semibold
            return .custom(bold ? "OpenDyslexic-Bold" : "OpenDyslexic-Regular", size: size)
        }
        return .system(size: size, weight: weight, design: .serif)
    }
}

extension Font {
    static func lwSerif(_ style: Font.TextStyle, weight: Font.Weight = .regular) -> Font {
        if AppTypography.dyslexiaEnabled {
            let bold = weight == .bold || weight == .semibold
            return AppTypography.dyslexic(AppTypography.size(for: style), relativeTo: style, bold: bold)
        }
        return .system(style, design: .serif, weight: weight)
    }

    /// ET Book is LessWrong's header face. It is used for display moments
    /// (wordmark, feed titles, article headings, focus word), while New York
    /// carries long-form body text.
    static func lwDisplay(_ style: Font.TextStyle, bold: Bool = false) -> Font {
        let size = AppTypography.size(for: style)
        if AppTypography.dyslexiaEnabled {
            return AppTypography.dyslexic(size, relativeTo: style, bold: bold)
        }
        return .custom(bold ? "ETBembo-BoldLF" : "ETBembo-RomanLF", size: size, relativeTo: style)
    }

    static func lwDisplay(size: CGFloat, relativeTo style: Font.TextStyle = .largeTitle, bold: Bool = false) -> Font {
        if AppTypography.dyslexiaEnabled {
            return AppTypography.dyslexic(size, relativeTo: style, bold: bold)
        }
        return .custom(bold ? "ETBembo-BoldLF" : "ETBembo-RomanLF", size: size, relativeTo: style)
    }

    static var lwWordmark: Font {
        if AppTypography.dyslexiaEnabled {
            return AppTypography.dyslexic(23, relativeTo: .title2, bold: false)
        }
        return Font.custom("ETBembo-RomanLF", size: 23, relativeTo: .title2)
    }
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
