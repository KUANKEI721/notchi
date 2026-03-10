import EventKit
import Foundation
import os.log

private let logger = Logger(subsystem: "com.ruban.notchi", category: "RemindersSync")

@MainActor
@Observable
final class RemindersSyncService {
    static let shared = RemindersSyncService()

    private let store = EKEventStore()
    private(set) var isAuthorized = false
    private(set) var isSyncing = false
    private(set) var lastSyncError: String?

    private static let listName = "Notchi"
    private static let syncIntervalSeconds: TimeInterval = 60

    private var syncTimer: Task<Void, Never>?

    private init() {
        Task { await checkAuthorization() }
    }

    // MARK: - Authorization

    func requestAccess() async {
        do {
            let granted = try await store.requestFullAccessToReminders()
            isAuthorized = granted
            if granted {
                logger.info("Reminders access granted")
                await syncToReminders()
            } else {
                logger.warning("Reminders access denied")
            }
        } catch {
            logger.error("Reminders auth error: \(error.localizedDescription)")
            isAuthorized = false
        }
    }

    private func checkAuthorization() async {
        let status = EKEventStore.authorizationStatus(for: .reminder)
        switch status {
        case .fullAccess, .authorized:
            isAuthorized = true
        default:
            isAuthorized = false
        }
    }

    // MARK: - Sync

    func syncToReminders() async {
        guard isAuthorized else { return }
        guard !isSyncing else { return }

        isSyncing = true
        lastSyncError = nil

        do {
            let list = try getOrCreateList()
            let taskStore = TaskStore.shared

            // Fetch existing reminders in our list
            let predicate = store.predicateForReminders(in: [list])
            let existingReminders = try await withCheckedThrowingContinuation { (cont: CheckedContinuation<[EKReminder], Error>) in
                store.fetchReminders(matching: predicate) { reminders in
                    cont.resume(returning: reminders ?? [])
                }
            }

            // Build lookup by title for matching
            var remindersByTitle: [String: EKReminder] = [:]
            for reminder in existingReminders {
                if let title = reminder.title {
                    remindersByTitle[title] = reminder
                }
            }

            // Sync each task
            for task in taskStore.tasks {
                if let existing = remindersByTitle[task.title] {
                    // Update completion status
                    if existing.isCompleted != task.isCompleted {
                        existing.isCompleted = task.isCompleted
                        if task.isCompleted {
                            existing.completionDate = task.completedAt
                        }
                        try store.save(existing, commit: false)
                    }
                    remindersByTitle.removeValue(forKey: task.title)
                } else {
                    // Create new reminder
                    let reminder = EKReminder(eventStore: store)
                    reminder.title = task.title
                    reminder.calendar = list
                    reminder.isCompleted = task.isCompleted
                    if task.isCompleted {
                        reminder.completionDate = task.completedAt
                    }
                    reminder.priority = ekPriority(from: task.priority)
                    try store.save(reminder, commit: false)
                }
            }

            // Import reminders that exist in Apple Reminders but not in our store
            for (title, reminder) in remindersByTitle {
                if !title.isEmpty {
                    let newTask = TaskItem(
                        title: title,
                        status: reminder.isCompleted ? .done : .todo,
                        priority: taskPriority(from: reminder.priority),
                        completedAt: reminder.completionDate
                    )
                    taskStore.addTask(newTask)
                }
            }

            try store.commit()
            logger.info("Synced \(taskStore.tasks.count) tasks to Reminders")
        } catch {
            lastSyncError = error.localizedDescription
            logger.error("Sync failed: \(error.localizedDescription)")
        }

        isSyncing = false
    }

    func startAutoSync() {
        stopAutoSync()
        syncTimer = Task {
            while !Task.isCancelled {
                await syncToReminders()
                try? await Task.sleep(for: .seconds(Self.syncIntervalSeconds))
            }
        }
    }

    func stopAutoSync() {
        syncTimer?.cancel()
        syncTimer = nil
    }

    // MARK: - Helpers

    private func getOrCreateList() throws -> EKCalendar {
        // Look for existing list
        let calendars = store.calendars(for: .reminder)
        if let existing = calendars.first(where: { $0.title == Self.listName }) {
            return existing
        }

        // Create new list
        let newList = EKCalendar(for: .reminder, eventStore: store)
        newList.title = Self.listName

        // Use default source
        if let defaultSource = store.defaultCalendarForNewReminders()?.source {
            newList.source = defaultSource
        } else if let localSource = store.sources.first(where: { $0.sourceType == .local }) {
            newList.source = localSource
        } else {
            throw NSError(domain: "RemindersSyncService", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "No calendar source available"])
        }

        try store.saveCalendar(newList, commit: true)
        logger.info("Created Reminders list: \(Self.listName)")
        return newList
    }

    private func ekPriority(from priority: TaskPriority) -> Int {
        switch priority {
        case .mustToday: return 1
        case .wantToday: return 5
        case .thisWeek:  return 7
        case .later:     return 9
        }
    }

    private func taskPriority(from ekPriority: Int) -> TaskPriority {
        switch ekPriority {
        case 1...3: return .mustToday
        case 4...6: return .wantToday
        case 7...8: return .thisWeek
        default:    return .later
        }
    }
}
