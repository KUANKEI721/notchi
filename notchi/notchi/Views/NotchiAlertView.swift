import SwiftUI

struct NotchiAlertView: View {
    let alertType: NotchiAlertType
    let onTap: () -> Void

    @State private var appeared = false

    var body: some View {
        HStack(spacing: 8) {
            // Notchi sprite with emotion-appropriate animation
            SpriteSheetView(
                spriteSheet: alertType.spriteSheet,
                frameCount: 6,
                columns: 6,
                fps: alertType.spriteFPS,
                isAnimating: true
            )
            .frame(width: 32, height: 32)

            // Speech bubble
            Text(alertType.message)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.white.opacity(0.9))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color.black.opacity(0.85))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(alertType.bubbleColor.opacity(0.4), lineWidth: 1)
                        )
                )
        }
        .opacity(appeared ? 1 : 0)
        .offset(y: appeared ? 0 : -20)
        .onAppear {
            withAnimation(.spring(response: 0.5, dampingFraction: 0.7)) {
                appeared = true
            }
        }
        .onTapGesture {
            onTap()
        }
    }
}
