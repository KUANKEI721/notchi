import SwiftUI

struct NotchiAlertView: View {
    let alertType: NotchiAlertType
    let onTap: () -> Void

    @State private var appeared = false
    @State private var breatheScale: CGFloat = 1.0

    var body: some View {
        Group {
            if alertType.presentationStyle == .prominent {
                prominentLayout
            } else {
                compactLayout
            }
        }
        .opacity(appeared ? 1 : 0)
        .scaleEffect(
            appeared ? breatheScale : (alertType.presentationStyle == .prominent ? 0.65 : 0.88),
            anchor: alertType.presentationStyle == .prominent ? .top : .topLeading
        )
        .onAppear {
            let p = alertType.springParams
            withAnimation(.spring(response: p.response, dampingFraction: p.damping)) {
                appeared = true
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                startBreathing()
            }
        }
        .onTapGesture { onTap() }
    }

    private func startBreathing() {
        withAnimation(.easeInOut(duration: 2.8).repeatForever(autoreverses: true)) {
            breatheScale = 1.008
        }
    }

    // MARK: - Prominent Layout
    // Notchi sits at top-center of card, fully within panel bounds (no negative offset)

    private var prominentLayout: some View {
        ZStack(alignment: .top) {
            // Card body — top spacer accounts for Notchi (10pt padding + half Notchi height)
            VStack(spacing: 0) {
                Color.clear.frame(height: 36)

                VStack(spacing: 4) {
                    if !alertType.categoryLabel.isEmpty {
                        Text(alertType.categoryLabel)
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(alertType.themeColor)
                            .tracking(1.2)
                            .textCase(.uppercase)
                    }

                    Text(alertType.message)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(.white)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                }
                .padding(.bottom, 12)
                .padding(.horizontal, 16)
            }
            .frame(width: 240)
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: 28)
                        .fill(Color(red: 0.09, green: 0.10, blue: 0.12))
                    RoundedRectangle(cornerRadius: 28)
                        .fill(
                            RadialGradient(
                                colors: [alertType.themeColor.opacity(0.15), .clear],
                                center: .bottom,
                                startRadius: 10,
                                endRadius: 80
                            )
                        )
                }
            )
            .overlay(
                RoundedRectangle(cornerRadius: 28)
                    .stroke(alertType.themeColor.opacity(0.40), lineWidth: 1.2)
            )
            .shadow(color: alertType.themeColor.opacity(0.28), radius: 18, x: 0, y: 8)

            // Notchi — pushed 10pt down from panel top to avoid top-edge clipping
            ZStack {
                // Soft colored halo
                Circle()
                    .fill(alertType.themeColor.opacity(0.18))
                    .frame(width: 56, height: 56)
                    .blur(radius: 8)

                SpriteSheetView(
                    spriteSheet: alertType.spriteSheet,
                    frameCount: 6,
                    columns: 6,
                    fps: alertType.spriteFPS,
                    isAnimating: true
                )
                .frame(width: 52, height: 52)
            }
            .frame(width: 52, height: 52)
            .padding(.top, 10)
        }
        .frame(width: 240)
    }

    // MARK: - Compact Layout
    // Pill capsule: colored Notchi badge on left, message on right

    private var compactLayout: some View {
        HStack(spacing: 0) {
            // Notchi in a colored circle badge
            ZStack {
                Circle()
                    .fill(alertType.themeColor.opacity(0.22))
                    .frame(width: 36, height: 36)

                SpriteSheetView(
                    spriteSheet: alertType.spriteSheet,
                    frameCount: 6,
                    columns: 6,
                    fps: alertType.spriteFPS,
                    isAnimating: true
                )
                .frame(width: 26, height: 26)
            }
            .padding(.leading, 6)
            .padding(.trailing, 4)

            // Message
            Text(alertType.message)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.white.opacity(0.90))
                .lineLimit(1)
                .padding(.trailing, 14)
        }
        .frame(height: 44)
        .background(
            Capsule()
                .fill(Color(white: 0.14).opacity(0.95))
        )
        .overlay(
            Capsule()
                .stroke(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.12),
                            alertType.themeColor.opacity(0.28)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.8
                )
        )
        .shadow(color: Color.black.opacity(0.28), radius: 10, x: 0, y: 4)
    }
}
