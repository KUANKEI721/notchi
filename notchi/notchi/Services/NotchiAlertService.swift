import AppKit
import SwiftUI
import os.log

private let logger = Logger(subsystem: "com.ruban.notchi", category: "NotchiAlert")

enum NotchiAlertType: String, CaseIterable {
    // --- Task & Pomodoro ---
    case taskCompleted
    case allTodayDone
    case pomodoroStreak
    case pomodoroComplete
    case breakOver
    case overdueReminder
    case manyOverdue

    // --- Claude Code Conversation Emotions ---
    case userHappy              // user praised Claude → Notchi beams
    case userFrustrated         // user frustrated → Notchi worried
    case userSobbing            // user very upset → Notchi cries with you
    case sessionComplete        // Claude finished a task
    case sessionError           // tool errors piling up
    case permissionNeeded       // Claude needs permission
    case longWorking            // Claude working for a long time
    case sessionSleeping        // gone quiet → Notchi yawns

    var message: String {
        switch self {
        case .taskCompleted:    return "Nice, one down!"
        case .allTodayDone:     return "Today's tasks done!"
        case .pomodoroStreak:   return "4 pomodoros! On fire!"
        case .pomodoroComplete: return "Focus done! Break time?"
        case .breakOver:        return "Break's over, ready?"
        case .overdueReminder:  return "Hey, got a sec?"
        case .manyOverdue:      return "Some tasks need you..."
        case .userHappy:        return "Yay! That makes me happy too!"
        case .userFrustrated:   return "Hang in there..."
        case .userSobbing:      return "I'm here with you..."
        case .sessionComplete:  return "Done! How'd I do?"
        case .sessionError:     return "Hmm, something's off..."
        case .permissionNeeded: return "Need your OK!"
        case .longWorking:      return "Still going, almost there!"
        case .sessionSleeping:  return "Zzz... wake me up?"
        }
    }

    var spriteSheet: String {
        switch self {
        case .taskCompleted, .allTodayDone, .pomodoroStreak, .userHappy, .sessionComplete:
            return "idle_happy"
        case .pomodoroComplete, .breakOver, .permissionNeeded, .longWorking:
            return "idle_neutral"
        case .overdueReminder, .userFrustrated, .sessionError:
            return "idle_sad"
        case .manyOverdue, .userSobbing:
            return "idle_sob"
        case .sessionSleeping:
            return "sleeping_neutral"
        }
    }

    var bubbleColor: Color {
        switch self {
        case .taskCompleted, .allTodayDone, .pomodoroStreak, .userHappy, .sessionComplete:
            return TerminalColors.green
        case .pomodoroComplete, .longWorking:
            return TerminalColors.claudeOrange
        case .breakOver:
            return TerminalColors.green
        case .overdueReminder, .userFrustrated, .permissionNeeded:
            return TerminalColors.amber
        case .manyOverdue, .userSobbing, .sessionError:
            return TerminalColors.red
        case .sessionSleeping:
            return TerminalColors.dimmedText
        }
    }

    var duration: TimeInterval {
        switch self {
        case .allTodayDone, .pomodoroStreak, .userHappy: return 6
        case .taskCompleted, .pomodoroComplete, .breakOver, .sessionComplete, .longWorking: return 5
        case .overdueReminder, .manyOverdue, .userFrustrated, .sessionError, .permissionNeeded: return 4
        case .userSobbing: return 6
        case .sessionSleeping: return 4
        }
    }

    var spriteFPS: Double {
        switch self {
        case .taskCompleted, .allTodayDone, .pomodoroStreak, .userHappy, .sessionComplete:
            return 6   // bouncy happy
        case .pomodoroComplete, .breakOver, .permissionNeeded, .longWorking:
            return 3   // calm
        case .overdueReminder, .userFrustrated, .sessionError:
            return 2   // slow sad
        case .manyOverdue, .userSobbing:
            return 3   // trembling sob
        case .sessionSleeping:
            return 1.5 // drowsy
        }
    }
}

@MainActor
@Observable
final class NotchiAlertService {
    static let shared = NotchiAlertService()

    private(set) var isShowing = false
    private(set) var currentAlert: NotchiAlertType?

    private var alertPanel: NSPanel?
    private var dismissTask: Task<Void, Never>?
    private var overdueCheckTask: Task<Void, Never>?
    private var lastCompletedPomodoroCount = 0

    /// Cooldown: minimum seconds between alerts to avoid spam
    private static let cooldownSeconds: TimeInterval = 15
    private var lastAlertTime: Date = .distantPast

    private var canShowAlert: Bool {
        Date().timeIntervalSince(lastAlertTime) >= Self.cooldownSeconds
    }

    private init() {
        setup()
    }

    private func setup() {
        startOverdueChecking()
        observePomodoroCompletion()
        observeTaskCompletion()
        observeNotifications()
    }

    // MARK: - Public API

    func show(_ type: NotchiAlertType) {
        guard !isShowing, canShowAlert else { return }
        guard !AppSettings.isMuted else { return }
        performShow(type)
    }

    /// Force show (ignores mute + cooldown) — for testing
    func testShow(_ type: NotchiAlertType) {
        guard !isShowing else { return }
        performShow(type)
    }

    // MARK: - NotificationCenter Observers (zero coupling to upstream files)

    private func observeNotifications() {
        let nc = NotificationCenter.default

        // Emotion changes (posted by EmotionState after recordEmotion)
        nc.addObserver(forName: .notchiEmotionAnalyzed, object: nil, queue: .main) { [weak self] notification in
            guard let self else { return }
            guard let emotion = notification.userInfo?["emotion"] as? String,
                  let intensity = notification.userInfo?["intensity"] as? Double else { return }
            Task { @MainActor in
                self.handleEmotionChange(emotion: emotion, intensity: intensity)
            }
        }

        // Session events (posted by existing NotchiStateMachine)
        nc.addObserver(forName: .notchiSessionEvent, object: nil, queue: .main) { [weak self] notification in
            guard let self else { return }
            guard let event = notification.userInfo?["event"] as? String else { return }
            Task { @MainActor in
                self.handleSessionEvent(event)
            }
        }
    }

    private func handleEmotionChange(emotion: String, intensity: Double) {
        guard canShowAlert else { return }

        switch emotion {
        case "happy" where intensity >= 0.6:
            show(.userHappy)
        case "sad" where intensity >= 0.5:
            show(.userFrustrated)
        case _ where emotion == "sob" || (emotion == "sad" && intensity >= 0.9):
            show(.userSobbing)
        default:
            break
        }
    }

    private func handleSessionEvent(_ event: String) {
        guard canShowAlert else { return }

        switch event {
        case "Stop":          show(.sessionComplete)
        case "PermissionRequest": show(.permissionNeeded)
        case "Sleeping":      show(.sessionSleeping)
        default: break
        }
    }

    func dismiss() {
        dismissTask?.cancel()
        dismissTask = nil
        isShowing = false

        Task {
            try? await Task.sleep(for: .milliseconds(350))
            self.alertPanel?.orderOut(nil)
            self.alertPanel = nil
            self.currentAlert = nil
        }
    }

    // MARK: - Internal

    private func performShow(_ type: NotchiAlertType) {
        currentAlert = type
        isShowing = true
        lastAlertTime = Date()

        showPanel(type)

        dismissTask?.cancel()
        dismissTask = Task {
            try? await Task.sleep(for: .seconds(type.duration))
            guard !Task.isCancelled else { return }
            dismiss()
        }

        logger.info("Alert: \(type.rawValue) — \(type.message)")
    }

    // MARK: - Panel Management

    private func showPanel(_ type: NotchiAlertType) {
        alertPanel?.orderOut(nil)
        alertPanel = nil

        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }

        let panelWidth: CGFloat = 240
        let panelHeight: CGFloat = 70
        let screenFrame = screen.frame

        let notchRect = NotchPanelManager.shared.notchRect
        let spriteRightEdge = notchRect.maxX

        let startX = spriteRightEdge - 30
        let startY = screenFrame.maxY - notchRect.height - 10
        let endX = spriteRightEdge + 10
        let endY = screenFrame.maxY - notchRect.height - 50

        let panelFrame = NSRect(x: startX, y: startY, width: panelWidth, height: panelHeight)

        let panel = NSPanel(
            contentRect: panelFrame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.level = .mainMenu + 4
        panel.collectionBehavior = [.fullScreenAuxiliary, .stationary, .canJoinAllSpaces, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isMovable = false

        let alertView = NotchiAlertView(
            alertType: type,
            onTap: { [weak self] in self?.dismiss() }
        )
        let hostingView = NSHostingView(rootView: alertView)
        panel.contentView = hostingView
        panel.orderFrontRegardless()

        self.alertPanel = panel

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.5
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().setFrame(
                NSRect(x: endX, y: endY, width: panelWidth, height: panelHeight),
                display: true
            )
        }
    }

    // MARK: - Timer-based Triggers

    private func observePomodoroCompletion() {
        Task {
            var lastRemaining = PomodoroTimer.shared.remainingSeconds

            while true {
                try? await Task.sleep(for: .seconds(1))
                let timer = PomodoroTimer.shared
                let currentRemaining = timer.remainingSeconds

                if lastRemaining > 0 && currentRemaining == 0 && !timer.isRunning && timer.phase != .idle {
                    if timer.phase == .focus {
                        if timer.completedPomodoros >= 4 && timer.completedPomodoros > lastCompletedPomodoroCount && timer.completedPomodoros % 4 == 0 {
                            show(.pomodoroStreak)
                        } else {
                            show(.pomodoroComplete)
                        }
                        lastCompletedPomodoroCount = timer.completedPomodoros
                    } else {
                        show(.breakOver)
                    }
                }

                lastRemaining = currentRemaining
            }
        }
    }

    private func observeTaskCompletion() {
        Task {
            var lastPendingCount = TaskStore.shared.pendingCount
            var lastTodayDone = TaskStore.shared.todayAllDone

            while true {
                try? await Task.sleep(for: .seconds(2))
                let store = TaskStore.shared
                let currentPendingCount = store.pendingCount
                let currentTodayDone = store.todayAllDone

                if currentPendingCount < lastPendingCount && lastPendingCount > 0 {
                    if currentTodayDone && !lastTodayDone {
                        show(.allTodayDone)
                    } else {
                        show(.taskCompleted)
                    }
                }

                lastPendingCount = currentPendingCount
                lastTodayDone = currentTodayDone
            }
        }
    }

    private func startOverdueChecking() {
        overdueCheckTask = Task {
            while true {
                try? await Task.sleep(for: .seconds(30 * 60))
                guard !Task.isCancelled else { return }

                let store = TaskStore.shared
                let overdueCount = store.tasks.filter { $0.isOverdue }.count

                if overdueCount >= 3 {
                    show(.manyOverdue)
                } else if store.hasOverdue {
                    show(.overdueReminder)
                }
            }
        }
    }
}

// MARK: - Notification Names (decoupled from upstream files)

extension Notification.Name {
    /// Posted by EmotionAnalyzer after analysis. userInfo: ["emotion": String, "intensity": Double]
    static let notchiEmotionAnalyzed = Notification.Name("notchiEmotionAnalyzed")

    /// Posted by NotchiStateMachine on session events. userInfo: ["event": String]
    static let notchiSessionEvent = Notification.Name("notchiSessionEvent")
}
