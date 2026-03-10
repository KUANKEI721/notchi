import Foundation
import os.log

private let logger = Logger(subsystem: "com.ruban.notchi", category: "PomodoroTimer")

enum PomodoroPhase: String {
    case focus, shortBreak, longBreak, idle

    var displayName: String {
        switch self {
        case .focus: return "Focus"
        case .shortBreak: return "Break"
        case .longBreak: return "Long Break"
        case .idle: return "Ready"
        }
    }

    var defaultDuration: Int {
        switch self {
        case .focus: return 25 * 60
        case .shortBreak: return 5 * 60
        case .longBreak: return 15 * 60
        case .idle: return 0
        }
    }
}

@MainActor
@Observable
final class PomodoroTimer {
    static let shared = PomodoroTimer()

    private(set) var phase: PomodoroPhase = .idle
    private(set) var remainingSeconds: Int = 0
    private(set) var totalSeconds: Int = 0
    private(set) var isRunning: Bool = false
    private(set) var completedPomodoros: Int = 0

    private var timerTask: Task<Void, Never>?

    var progress: Double {
        guard totalSeconds > 0 else { return 0 }
        return Double(totalSeconds - remainingSeconds) / Double(totalSeconds)
    }

    var formattedTime: String {
        let minutes = remainingSeconds / 60
        let seconds = remainingSeconds % 60
        return String(format: "%02d:%02d", minutes, seconds)
    }

    var compactTime: String {
        let minutes = remainingSeconds / 60
        let seconds = remainingSeconds % 60
        if minutes > 0 {
            return "\(minutes)m"
        }
        return "\(seconds)s"
    }

    private init() {}

    func startFocus() {
        start(phase: .focus)
    }

    func startBreak() {
        let breakPhase: PomodoroPhase = (completedPomodoros > 0 && completedPomodoros % 4 == 0)
            ? .longBreak : .shortBreak
        start(phase: breakPhase)
    }

    func start(phase: PomodoroPhase, customSeconds: Int? = nil) {
        stop()
        self.phase = phase
        let duration = customSeconds ?? phase.defaultDuration
        self.totalSeconds = duration
        self.remainingSeconds = duration
        self.isRunning = true

        logger.info("Started \(phase.rawValue) timer: \(duration)s")

        timerTask = Task {
            while !Task.isCancelled && remainingSeconds > 0 {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                remainingSeconds -= 1
            }

            guard !Task.isCancelled else { return }
            onTimerComplete()
        }
    }

    func togglePause() {
        if isRunning {
            pause()
        } else if phase != .idle {
            resume()
        }
    }

    func stop() {
        timerTask?.cancel()
        timerTask = nil
        isRunning = false
        phase = .idle
        remainingSeconds = 0
        totalSeconds = 0
    }

    func reset() {
        let currentPhase = phase
        stop()
        if currentPhase != .idle {
            start(phase: currentPhase)
        }
    }

    private func pause() {
        timerTask?.cancel()
        timerTask = nil
        isRunning = false
        logger.info("Paused at \(self.remainingSeconds)s")
    }

    private func resume() {
        guard phase != .idle, remainingSeconds > 0 else { return }
        isRunning = true

        timerTask = Task {
            while !Task.isCancelled && remainingSeconds > 0 {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                remainingSeconds -= 1
            }

            guard !Task.isCancelled else { return }
            onTimerComplete()
        }
    }

    private func onTimerComplete() {
        isRunning = false

        if phase == .focus {
            completedPomodoros += 1
            logger.info("Focus complete! Total pomodoros: \(self.completedPomodoros)")
        }

        SoundService.shared.playNotificationSound()
        logger.info("\(self.phase.rawValue) timer complete")
    }
}
