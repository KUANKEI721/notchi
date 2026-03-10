import SwiftUI

/// Alert test section for PanelSettingsView.
/// Extracted to its own file to minimize changes to upstream PanelSettingsView.
extension PanelSettingsView {
    var alertTestSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Notchi Alerts")
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(TerminalColors.secondaryText)

            Text("Tasks & Focus")
                .font(.system(size: 9))
                .foregroundColor(TerminalColors.dimmedText)
            HStack(spacing: 6) {
                alertTestButton("😊 Done", type: .taskCompleted)
                alertTestButton("🎉 All", type: .allTodayDone)
                alertTestButton("😐 Focus", type: .pomodoroComplete)
            }
            HStack(spacing: 6) {
                alertTestButton("😢 Late", type: .overdueReminder)
                alertTestButton("😭 Many", type: .manyOverdue)
                alertTestButton("🔥 Streak", type: .pomodoroStreak)
            }

            Text("Claude Code")
                .font(.system(size: 9))
                .foregroundColor(TerminalColors.dimmedText)
                .padding(.top, 4)
            HStack(spacing: 6) {
                alertTestButton("😊 Praised", type: .userHappy)
                alertTestButton("😢 Stuck", type: .userFrustrated)
                alertTestButton("😭 Upset", type: .userSobbing)
            }
            HStack(spacing: 6) {
                alertTestButton("✅ Done", type: .sessionComplete)
                alertTestButton("⚠️ Error", type: .sessionError)
                alertTestButton("🔒 Perm", type: .permissionNeeded)
            }
            HStack(spacing: 6) {
                alertTestButton("⏳ Long", type: .longWorking)
                alertTestButton("😴 Sleep", type: .sessionSleeping)
                alertTestButton("⬜", type: .breakOver)
            }
        }
    }

    func alertTestButton(_ label: String, type: NotchiAlertType) -> some View {
        Button(action: {
            NotchiAlertService.shared.testShow(type)
        }) {
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(TerminalColors.primaryText)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5)
                .background(TerminalColors.subtleBackground)
                .cornerRadius(6)
        }
        .buttonStyle(.plain)
    }
}
