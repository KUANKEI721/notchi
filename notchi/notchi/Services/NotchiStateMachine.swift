import Foundation
import os.log

private let logger = Logger(subsystem: "com.ruban.notchi", category: "StateMachine")

@MainActor
@Observable
final class NotchiStateMachine {
    static let shared = NotchiStateMachine()

    let sessionStore = SessionStore.shared

    private var emotionDecayTimer: Task<Void, Never>?
    private var pendingSyncTasks: [String: Task<Void, Never>] = [:]
    private var pendingPositionMarks: [String: Task<Void, Never>] = [:]
    private var fileWatchers: [String: (source: DispatchSourceFileSystemObject, fd: Int32)] = [:]

    private static let syncDebounce: Duration = .milliseconds(100)
    private static let waitingClearGuard: TimeInterval = 2.0

    var currentState: NotchiState {
        sessionStore.effectiveSession?.state ?? .idle
    }

    private init() {
        startEmotionDecayTimer()
    }

    func handleEvent(_ event: HookEvent) {
        let session = sessionStore.process(event)
        let isDone = event.status == "waiting_for_input"

        switch event.event {
        case "UserPromptSubmit":
            pendingPositionMarks[event.sessionId] = Task {
                await ConversationParser.shared.markCurrentPosition(
                    sessionId: event.sessionId,
                    cwd: event.cwd
                )
            }
            startFileWatcher(sessionId: event.sessionId, cwd: event.cwd)

            if let prompt = event.userPrompt {
                Task {
                    let result = await EmotionAnalyzer.shared.analyze(prompt)
                    session.emotionState.recordEmotion(result.emotion, intensity: result.intensity, prompt: prompt)

                    // Post the COMPUTED emotion (not raw analyzer output) so sob state is detected.
                    // The analyzer only returns happy/sad/neutral; sob is derived from cumulative sad scores.
                    let computed = session.emotionState.currentEmotion
                    let score: Double
                    switch computed {
                    case .happy: score = session.emotionState.scores[.happy] ?? 0
                    case .sad, .sob: score = session.emotionState.scores[.sad] ?? 0
                    case .neutral: score = 0
                    }

                    NotificationCenter.default.post(
                        name: .notchiEmotionAnalyzed,
                        object: nil,
                        userInfo: ["emotion": computed.rawValue, "intensity": score]
                    )
                }
            }

        case "PreToolUse":
            // Only notify when Claude is genuinely done and waiting for user input,
            // not during rapid tool-use sequences.
            if isDone {
                SoundService.shared.playNotificationSound()
            }

        case "PermissionRequest":
            // High urgency: user must act (Allow/Deny) in terminal
            SoundService.shared.playNotificationSound()
            NotificationCenter.default.post(name: .notchiSessionEvent, object: nil, userInfo: ["event": "PermissionRequest"])

        case "PostToolUse":
            // Notify alert service on tool errors
            if event.status == "error" {
                NotificationCenter.default.post(name: .notchiSessionEvent, object: nil, userInfo: ["event": "Error"])
            }
            scheduleFileSync(sessionId: event.sessionId, cwd: event.cwd)

        case "Stop":
            // High urgency: Claude finished the task
            SoundService.shared.playNotificationSound()
            stopFileWatcher(sessionId: event.sessionId)
            scheduleFileSync(sessionId: event.sessionId, cwd: event.cwd)
            NotificationCenter.default.post(name: .notchiSessionEvent, object: nil, userInfo: ["event": "Stop"])

        case "SessionEnd":
            stopFileWatcher(sessionId: event.sessionId)
            pendingSyncTasks.removeValue(forKey: event.sessionId)?.cancel()
            pendingPositionMarks.removeValue(forKey: event.sessionId)?.cancel()
            Task { await ConversationParser.shared.resetState(for: event.sessionId) }
            if sessionStore.activeSessionCount == 0 {
                logger.info("Global state: idle")
            }
            return

        default:
            // Silent — no sound for unrecognized events.
            // Sprite state transitions already provide visual feedback.
            break
        }

        session.resetSleepTimer()
    }

    private func scheduleFileSync(sessionId: String, cwd: String) {
        pendingSyncTasks[sessionId]?.cancel()
        pendingSyncTasks[sessionId] = Task {
            // Wait for position marking to complete first
            await pendingPositionMarks[sessionId]?.value

            try? await Task.sleep(for: Self.syncDebounce)
            guard !Task.isCancelled else { return }

            let result = await ConversationParser.shared.parseIncremental(
                sessionId: sessionId,
                cwd: cwd
            )

            if !result.messages.isEmpty {
                sessionStore.recordAssistantMessages(result.messages, for: sessionId)
            }

            guard let session = sessionStore.sessions[sessionId] else {
                pendingSyncTasks.removeValue(forKey: sessionId)
                return
            }

            if result.interrupted && session.task == .working {
                session.updateTask(.idle)
                session.updateProcessingState(isProcessing: false)
            } else if session.task == .waiting,
                      Date().timeIntervalSince(session.lastActivity) > Self.waitingClearGuard {
                session.clearPendingQuestions()
                session.updateTask(.working)
            }

            pendingSyncTasks.removeValue(forKey: sessionId)
        }
    }

    private func startFileWatcher(sessionId: String, cwd: String) {
        stopFileWatcher(sessionId: sessionId)

        let sessionFile = ConversationParser.sessionFilePath(sessionId: sessionId, cwd: cwd)

        let fd = open(sessionFile, O_EVTONLY)
        guard fd >= 0 else {
            logger.warning("Could not open file for watching: \(sessionFile)")
            return
        }

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .extend],
            queue: .main
        )

        source.setEventHandler { [weak self] in
            self?.scheduleFileSync(sessionId: sessionId, cwd: cwd)
        }

        source.setCancelHandler {
            close(fd)
        }

        source.resume()
        fileWatchers[sessionId] = (source: source, fd: fd)
        logger.debug("Started file watcher for session \(sessionId)")
    }

    private func stopFileWatcher(sessionId: String) {
        guard let watcher = fileWatchers.removeValue(forKey: sessionId) else { return }
        watcher.source.cancel()
        logger.debug("Stopped file watcher for session \(sessionId)")
    }

    private func startEmotionDecayTimer() {
        emotionDecayTimer = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: EmotionState.decayInterval)
                guard !Task.isCancelled else { return }
                for session in sessionStore.sessions.values {
                    session.emotionState.decayAll()
                }
            }
        }
    }

}
