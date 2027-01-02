import SwiftUI

/// A one-line reading window. Two dimmed regions leave the current text line
/// untouched; the up/down controls move the window by one measured line so it
/// snaps rather than sliding freely.
struct FocusLineOverlay: View {
    @Binding var bandTop: CGFloat
    let lineHeight: CGFloat
    let theme: ForumTheme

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
                    HStack(spacing: 8) {
                        Spacer()
                        Text("Focus line")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.85))
                            .padding(.horizontal, 10)
                            .frame(height: 36)
                            .background(.black.opacity(0.55), in: Capsule())
                        Button {
                            bandTop = max(0, top - band)
                        } label: {
                            Image(systemName: "chevron.up")
                                .frame(width: 44, height: 44)
                        }
                        .disabled(top <= 0)
                        .accessibilityLabel("Focus line up")
                        Button {
                            bandTop = min(maximumTop, top + band)
                        } label: {
                            Image(systemName: "chevron.down")
                                .frame(width: 44, height: 44)
                        }
                        .disabled(top >= maximumTop)
                        .accessibilityLabel("Focus line down")
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.white)
                    .buttonStyle(.plain)
                    .padding(.trailing, 12)
                    .padding(.bottom, 12)
                }
            }
        }
        .accessibilityElement(children: .contain)
    }
}
