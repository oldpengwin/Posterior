import SwiftUI

/// A one-line reading window. Two dimmed regions leave the current text line
/// untouched; the up/down controls move the window by one measured line so it
/// snaps rather than sliding freely.
struct FocusLineOverlay: View {
    let bandTop: CGFloat
    let lineHeight: CGFloat
    let theme: ForumTheme
    /// +1 moves to the next real rendered text line, -1 to the previous one.
    let onStep: (Int) -> Void

    private let dimOpacity = 0.46

    var body: some View {
        GeometryReader { proxy in
            let band = min(max(lineHeight, 18), max(proxy.size.height - 1, 18))
            let maximumTop = max(0, proxy.size.height - band)
            let top = min(max(bandTop, 0), maximumTop)

            ZStack {
                VStack(spacing: 0) {
                    Color.black.opacity(dimOpacity)
                        .frame(height: top)
                    Color.clear
                        .frame(height: band)
                    Color.black.opacity(dimOpacity)
                        .frame(maxHeight: .infinity)
                }
                .allowsHitTesting(false)

                VStack {
                    Spacer()
                    HStack(spacing: 4) {
                        // Leading controls keep the trailing scrollbar and
                        // its chapter scrubbing free of overlap.
                        Button {
                            onStep(-1)
                        } label: {
                            Image(systemName: "chevron.up")
                                .frame(width: 44, height: 44)
                        }
                        .accessibilityLabel("Move focus line up")
                        Button {
                            onStep(1)
                        } label: {
                            Image(systemName: "chevron.down")
                                .frame(width: 44, height: 44)
                        }
                        .accessibilityLabel("Move focus line down")
                        Spacer()
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.white)
                    .buttonStyle(.plain)
                    .padding(.leading, 8)
                    .padding(.bottom, 12)
                }
            }
        }
        .accessibilityElement(children: .contain)
    }
}
