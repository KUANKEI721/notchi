import SwiftUI

struct PomodoroView: View {
    var timer: PomodoroTimer = .shared
    @State private var selectedMinutes: Int = 25

    var body: some View {
        VStack(spacing: 10) {
            // Timer ring
            ZStack {
                Circle()
                    .stroke(TerminalColors.subtleBackground, lineWidth: 3)

                Circle()
                    .trim(from: 0, to: timer.phase == .idle ? 0 : timer.progress)
                    .stroke(phaseColor, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 1), value: timer.progress)

                VStack(spacing: 1) {
                    Text(timer.phase == .idle ? "\(selectedMinutes):00" : timer.formattedTime)
                        .font(.system(size: 22, weight: .light, design: .monospaced))
                        .foregroundColor(TerminalColors.primaryText)

                    Text(timer.phase.displayName)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(phaseColor)
                }
            }
            .frame(width: 76, height: 76)
            .padding(.top, 8)

            // Pomodoro count dots
            if timer.completedPomodoros > 0 {
                HStack(spacing: 4) {
                    ForEach(0..<min(timer.completedPomodoros, 8), id: \.self) { i in
                        Circle()
                            .fill(i < 4 ? TerminalColors.claudeOrange : TerminalColors.green)
                            .frame(width: 5, height: 5)
                    }
                }
            }

            // Controls
            controls
                .padding(.bottom, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var controls: some View {
        if timer.phase == .idle {
            // Idle: presets + start
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    presetPill("15m", minutes: 15)
                    presetPill("25m", minutes: 25)
                    presetPill("50m", minutes: 50)
                }

                Button(action: { timer.start(phase: .focus, customSeconds: selectedMinutes * 60) }) {
                    HStack(spacing: 5) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 11))
                        Text("Start Focus")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundColor(.black)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 7)
                    .background(TerminalColors.claudeOrange)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        } else if timer.remainingSeconds == 0 && !timer.isRunning {
            // Complete
            HStack(spacing: 10) {
                if timer.phase == .focus {
                    pillButton(symbol: "cup.and.saucer", label: "Break", color: TerminalColors.green) {
                        timer.startBreak()
                    }
                }
                pillButton(symbol: "arrow.clockwise", label: "Again", color: TerminalColors.claudeOrange) {
                    timer.startFocus()
                }
                pillButton(symbol: "stop.fill", label: "Done", color: TerminalColors.dimmedText) {
                    timer.stop()
                }
            }
        } else {
            // Running / Paused
            HStack(spacing: 14) {
                circleButton("arrow.counterclockwise", size: 11) { timer.reset() }

                Button(action: { timer.togglePause() }) {
                    Image(systemName: timer.isRunning ? "pause.fill" : "play.fill")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.black)
                        .frame(width: 34, height: 34)
                        .background(phaseColor)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)

                circleButton("stop.fill", size: 11) { timer.stop() }
            }
        }
    }

    private var phaseColor: Color {
        switch timer.phase {
        case .focus:                    return TerminalColors.claudeOrange
        case .shortBreak, .longBreak:   return TerminalColors.green
        case .idle:                     return TerminalColors.secondaryText
        }
    }

    private func presetPill(_ label: String, minutes: Int) -> some View {
        Button(action: { selectedMinutes = minutes }) {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(selectedMinutes == minutes ? TerminalColors.primaryText : TerminalColors.dimmedText)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(selectedMinutes == minutes ? TerminalColors.hoverBackground : TerminalColors.subtleBackground)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func pillButton(symbol: String, label: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 10))
                Text(label)
                    .font(.system(size: 11, weight: .medium))
            }
            .foregroundColor(color)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(color.opacity(0.15))
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func circleButton(_ symbol: String, size: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .medium))
                .foregroundColor(TerminalColors.primaryText)
                .frame(width: 28, height: 28)
                .background(TerminalColors.subtleBackground)
                .clipShape(Circle())
        }
        .buttonStyle(.plain)
    }
}
