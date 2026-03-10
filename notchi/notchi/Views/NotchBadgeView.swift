import SwiftUI

/// Collapsed notch left-side badge: shows Pomodoro timer or psychological-aware task indicator.
/// Extracted to its own file to minimize changes to upstream NotchContentView.
struct NotchBadgeView: View {
    var body: some View {
        let pomodoro = PomodoroTimer.shared
        let store = TaskStore.shared

        HStack(spacing: 4) {
            if pomodoro.phase != .idle {
                // Pomodoro countdown — highest priority display
                HStack(spacing: 3) {
                    Circle()
                        .fill(pomodoro.phase == .focus ? TerminalColors.claudeOrange : TerminalColors.green)
                        .frame(width: 5, height: 5)

                    Text(pomodoro.formattedTime)
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundColor(pomodoro.phase == .focus ? TerminalColors.claudeOrange : TerminalColors.green)
                }
            } else if store.todayAllDone {
                // All today tasks done — gentle positive feedback
                Image(systemName: "checkmark")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundColor(TerminalColors.green.opacity(0.7))
            } else if store.hasOverdue {
                // Overdue tasks — red dot (distinct from must-today)
                Circle()
                    .fill(TerminalColors.red.opacity(0.8))
                    .frame(width: 6, height: 6)
            } else if store.hasMustToday {
                // Has must-do today — warm orange dot
                Circle()
                    .fill(TerminalColors.claudeOrange.opacity(0.7))
                    .frame(width: 5, height: 5)
            }
            // wantToday / thisWeek / later only → show nothing (no pressure)
        }
    }
}
