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

    /// Per-event theme color — each moment has its own palette
    var themeColor: Color {
        switch self {
        // Task events — warm, not clinical
        case .taskCompleted:        return Color(red: 0.95, green: 0.79, blue: 0.41) // warm gold
        case .allTodayDone:         return Color(red: 0.95, green: 0.79, blue: 0.41) // warm gold
        case .pomodoroStreak:       return Color(red: 1.00, green: 0.62, blue: 0.35) // tomato orange
        case .pomodoroComplete:     return Color(red: 1.00, green: 0.62, blue: 0.35) // tomato orange
        case .breakOver:            return Color(red: 0.45, green: 0.82, blue: 0.55) // fresh green
        case .overdueReminder:      return Color(red: 1.00, green: 0.56, blue: 0.48) // coral amber
        case .manyOverdue:          return Color(red: 1.00, green: 0.45, blue: 0.38) // stronger coral
        // Claude Code emotions
        case .userHappy:            return Color(red: 0.45, green: 0.82, blue: 0.55) // green
        case .userFrustrated:       return Color(red: 1.00, green: 0.72, blue: 0.30) // amber
        case .userSobbing:          return Color(red: 0.72, green: 0.50, blue: 0.90) // soft purple
        case .sessionComplete:      return Color(red: 0.45, green: 0.82, blue: 0.55) // green
        case .sessionError:         return Color(red: 1.00, green: 0.56, blue: 0.48) // coral
        case .permissionNeeded:     return Color(red: 0.20, green: 0.60, blue: 1.00) // blue
        case .longWorking:          return Color(red: 1.00, green: 0.62, blue: 0.35) // orange
        case .sessionSleeping:      return Color(red: 0.55, green: 0.60, blue: 0.70) // muted blue-grey
        }
    }

    var bubbleColor: Color { themeColor }

    var duration: TimeInterval {
        switch self {
        case .allTodayDone, .pomodoroStreak, .userHappy: return 6
        case .taskCompleted, .pomodoroComplete, .breakOver, .sessionComplete, .longWorking: return 5
        case .overdueReminder, .manyOverdue, .userFrustrated, .sessionError, .permissionNeeded: return 4
        case .userSobbing: return 6
        case .sessionSleeping: return 4
        }
    }

    /// Per-event notification sound — curated to match the emotional tone
    var notificationSound: NotificationSound {
        switch self {
        // Celebrations & completions
        case .allTodayDone, .pomodoroStreak:    return .hero      // triumphant
        case .taskCompleted, .sessionComplete:  return .ping      // clean, satisfying
        case .pomodoroComplete:                 return .tink      // gentle chime
        case .userHappy:                        return .pop       // light, cheerful
        // Neutral / informational
        case .breakOver, .longWorking:          return .glass     // clear attention
        case .permissionNeeded:                 return .morse     // alert-like
        case .sessionSleeping:                  return .purr      // soft, drowsy
        // Concern / urgency
        case .overdueReminder:                  return .bottle    // hollow, reminder
        case .manyOverdue, .sessionError:       return .basso     // low, serious
        // Emotional empathy
        case .userFrustrated:                   return .blow      // sighing
        case .userSobbing:                      return .funk      // deep, subdued
        }
    }

    var spriteFPS: Double {
        switch self {
        case .taskCompleted, .allTodayDone, .pomodoroStreak, .userHappy, .sessionComplete:
            return 6
        case .pomodoroComplete, .breakOver, .permissionNeeded, .longWorking:
            return 3
        case .overdueReminder, .userFrustrated, .sessionError:
            return 2
        case .manyOverdue, .userSobbing:
            return 3
        case .sessionSleeping:
            return 1.5
        }
    }

    /// Spring animation parameters tuned per event type
    var springParams: (response: Double, damping: Double) {
        switch self {
        case .allTodayDone, .pomodoroStreak:
            return (0.42, 0.52)  // celebratory bounce
        case .taskCompleted, .pomodoroComplete, .breakOver:
            return (0.40, 0.82)  // clean, gentle
        case .overdueReminder, .manyOverdue:
            return (0.28, 0.94)  // no bounce — weight without panic
        case .userHappy:
            return (0.32, 0.70)  // lively
        case .userFrustrated, .userSobbing:
            return (0.38, 0.88)  // subdued, empathetic
        default:
            return (0.38, 0.80)
        }
    }

    /// Short category label shown above message in prominent layout
    var categoryLabel: String {
        switch self {
        case .taskCompleted, .allTodayDone:                  return "Task"
        case .pomodoroStreak, .pomodoroComplete:              return "Focus"
        case .breakOver:                                      return "Break"
        case .overdueReminder, .manyOverdue:                  return "Reminder"
        case .sessionComplete:                                return "Claude"
        case .userHappy, .userFrustrated, .userSobbing:      return "Mood"
        default: return ""
        }
    }

    /// Presentation style — determines size, position, and visual weight
    enum PresentationStyle {
        /// Compact: small sprite, stays near notch, subtle — for Claude Code emotions
        case compact
        /// Prominent: large sprite, slides further down, centered — for Task/Focus events
        case prominent
    }

    var presentationStyle: PresentationStyle {
        switch self {
        case .taskCompleted, .allTodayDone, .pomodoroStreak,
             .pomodoroComplete, .breakOver, .overdueReminder, .manyOverdue:
            return .prominent
        case .userHappy, .userFrustrated, .userSobbing,
             .sessionComplete, .sessionError, .permissionNeeded,
             .longWorking, .sessionSleeping:
            return .compact
        }
    }
}

@MainActor
@Observable
final class NotchiAlertService {
    static let shared = NotchiAlertService()

    private(set) var isShowing = false
    private(set) var currentAlert: NotchiAlertType?
    private(set) var currentStyle: NotchiAlertType.PresentationStyle?

    private var alertPanel: NSPanel?
    private var dismissTask: Task<Void, Never>?
    private var overdueCheckTask: Task<Void, Never>?
    private var longWorkingCheckTask: Task<Void, Never>?
    private var longWorkingAlertedPromptTimes: [String: Date] = [:]
    private var lastCompletedPomodoroCount = 0

    private static let longWorkingThreshold: TimeInterval = 600 // 10 minutes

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
        startLongWorkingCheck()
        observePomodoroCompletion()
        observeTaskCompletion()
        observeNotifications()
    }

    // MARK: - Public API

    func show(_ type: NotchiAlertType, style: NotchiAlertType.PresentationStyle? = nil) {
        guard !isShowing, canShowAlert else { return }
        guard !AppSettings.isMuted else { return }
        performShow(type, style: style)
    }

    /// Force show (ignores mute + cooldown) — for testing
    func testShow(_ type: NotchiAlertType, style: NotchiAlertType.PresentationStyle? = nil) {
        guard !isShowing else { return }
        performShow(type, style: style)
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
            // High intensity → prominent celebration, otherwise compact
            show(.userHappy, style: intensity >= 0.8 ? .prominent : nil)
        case "sob":
            // Emotional support always deserves full attention
            show(.userSobbing, style: .prominent)
        case "sad" where intensity >= 0.5:
            show(.userFrustrated)
        default:
            break
        }
    }

    private static let prominentWorkThreshold: TimeInterval = 300 // 5 minutes

    private func handleSessionEvent(_ event: String) {
        guard canShowAlert else { return }

        switch event {
        case "Stop":
            // Long session (>5min working) → prominent celebration, otherwise compact
            let isLong = SessionStore.shared.effectiveSession.map { session in
                guard let promptTime = session.promptSubmitTime else { return false }
                return Date().timeIntervalSince(promptTime) >= Self.prominentWorkThreshold
            } ?? false
            show(.sessionComplete, style: isLong ? .prominent : nil)
        case "PermissionRequest": show(.permissionNeeded)
        case "Sleeping":          show(.sessionSleeping)
        case "Error":             show(.sessionError)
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

    private func performShow(_ type: NotchiAlertType, style: NotchiAlertType.PresentationStyle? = nil) {
        let effectiveStyle = style ?? type.presentationStyle
        currentAlert = type
        currentStyle = effectiveStyle
        isShowing = true
        lastAlertTime = Date()

        // Play per-emotion sound (bypasses terminal-focus gate — alerts are visual+audio)
        // Falls back to user's global setting if the event-specific sound is .none
        let sound = type.notificationSound
        if let soundName = sound.soundName {
            NSSound(named: NSSound.Name(soundName))?.play()
        } else if let fallback = AppSettings.notificationSound.soundName {
            NSSound(named: NSSound.Name(fallback))?.play()
        }

        showPanel(type, style: effectiveStyle)

        dismissTask?.cancel()
        dismissTask = Task {
            try? await Task.sleep(for: .seconds(type.duration))
            guard !Task.isCancelled else { return }
            dismiss()
        }

        logger.info("Alert: \(type.rawValue) — \(type.message)")
    }

    // MARK: - Panel Management

    private func showPanel(_ type: NotchiAlertType, style: NotchiAlertType.PresentationStyle) {
        alertPanel?.orderOut(nil)
        alertPanel = nil

        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }

        let screenFrame = screen.frame
        let notchRect = NotchPanelManager.shared.notchRect
        let spriteRightEdge = notchRect.maxX

        // Layout differs by presentation style
        let panelWidth: CGFloat
        let panelHeight: CGFloat
        let startX: CGFloat
        let startY: CGFloat
        let endX: CGFloat
        let endY: CGFloat

        switch style {
        case .compact:
            // Pill capsule, slides out from notch right edge
            panelWidth = 220; panelHeight = 54
            startX = spriteRightEdge - 30
            startY = screenFrame.maxY - notchRect.height - 10
            endX = spriteRightEdge + 8
            endY = screenFrame.maxY - notchRect.height - panelHeight + 8  // pill overlaps notch bottom by 8pt

        case .prominent:
            // Card with Notchi at top — spacer(68) + label(12) + gap(4) + msg(28) + pad(14) = ~126 + panel margin
            panelWidth = 240; panelHeight = 150
            let centerX = screenFrame.origin.x + (screenFrame.width / 2) - (panelWidth / 2)
            startX = centerX
            startY = screenFrame.maxY - notchRect.height - 10
            endX = centerX
            endY = screenFrame.maxY - notchRect.height - panelHeight - 1  // card top 1pt below notch
        }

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
            style: style,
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

    private func startLongWorkingCheck() {
        longWorkingCheckTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                guard !Task.isCancelled else { return }

                let store = SessionStore.shared
                for session in store.sessions.values {
                    guard session.task == .working,
                          let promptTime = session.promptSubmitTime else { continue }

                    // Only alert once per prompt submission
                    if longWorkingAlertedPromptTimes[session.id] == promptTime { continue }

                    if Date().timeIntervalSince(promptTime) >= Self.longWorkingThreshold {
                        longWorkingAlertedPromptTimes[session.id] = promptTime
                        show(.longWorking)
                        break
                    }
                }

                // Clean up entries for ended sessions
                let activeIds = Set(store.sessions.keys)
                longWorkingAlertedPromptTimes = longWorkingAlertedPromptTimes.filter { activeIds.contains($0.key) }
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
