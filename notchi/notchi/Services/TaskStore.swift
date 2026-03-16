import Foundation
import os.log

private let logger = Logger(subsystem: "com.ruban.notchi", category: "TaskStore")

@MainActor
@Observable
final class TaskStore {
    static let shared = TaskStore()

    private(set) var tasks: [TaskItem] = []

    private static let storageKey = "notchi.tasks"

    var pendingTasks: [TaskItem] {
        tasks.filter { !$0.isCompleted }
            .sorted { $0.priority.sortOrder < $1.priority.sortOrder }
    }

    var completedTasks: [TaskItem] {
        tasks.filter { $0.isCompleted }
            .sorted { ($0.completedAt ?? $0.createdAt) > ($1.completedAt ?? $1.createdAt) }
    }

    var pendingCount: Int { pendingTasks.count }

    // MARK: - Notch Badge State (psychological-aware)

    /// Tasks that are overdue (past due date and not completed)
    var hasOverdue: Bool {
        tasks.contains { $0.isOverdue }
    }

    /// Has pending "今日必完成" tasks
    var hasMustToday: Bool {
        pendingTasks.contains { $0.priority == .mustToday }
    }

    /// Has pending "今日想完成" tasks (but no mustToday)
    var hasWantTodayOnly: Bool {
        !hasMustToday && pendingTasks.contains { $0.priority == .wantToday }
    }

    /// All today-level tasks (must + want) are completed
    var todayAllDone: Bool {
        let todayTasks = tasks.filter { $0.priority == .mustToday || $0.priority == .wantToday }
        guard !todayTasks.isEmpty else { return false }
        return todayTasks.allSatisfy { $0.isCompleted }
    }

    private init() {
        loadTasks()
    }

    func addTask(_ task: TaskItem) {
        tasks.append(task)
        saveTasks()
        logger.info("Added task: \(task.title)")
    }

    func addTasks(_ newTasks: [TaskItem]) {
        tasks.append(contentsOf: newTasks)
        saveTasks()
        logger.info("Added \(newTasks.count) tasks")
    }

    func toggleComplete(_ taskId: UUID) {
        guard let index = tasks.firstIndex(where: { $0.id == taskId }) else { return }
        if tasks[index].status == .done {
            tasks[index].status = .todo
            tasks[index].completedAt = nil
        } else {
            tasks[index].status = .done
            tasks[index].completedAt = Date()
        }
        saveTasks()
    }

    func updateStatus(_ taskId: UUID, status: TaskStatus) {
        guard let index = tasks.firstIndex(where: { $0.id == taskId }) else { return }
        tasks[index].status = status
        if status.isCompleted {
            tasks[index].completedAt = Date()
        } else {
            tasks[index].completedAt = nil
        }
        saveTasks()
    }

    func deleteTask(_ taskId: UUID) {
        tasks.removeAll { $0.id == taskId }
        saveTasks()
    }

    func clearCompleted() {
        tasks.removeAll { $0.isCompleted }
        saveTasks()
    }

    /// Replace all tasks (used by Notion sync)
    func replaceTasks(_ newTasks: [TaskItem]) {
        tasks = newTasks
        saveTasks()
    }

    /// Merge Notion tasks with local tasks
    func mergeFromNotion(_ notionTasks: [TaskItem]) {
        var merged: [TaskItem] = []
        var notionById: [String: TaskItem] = [:]

        for task in notionTasks {
            if let pageId = task.notionPageId {
                notionById[pageId] = task
            }
        }

        // Update existing tasks that have Notion IDs
        for var task in tasks {
            if let pageId = task.notionPageId, let notionTask = notionById[pageId] {
                // Notion is source of truth
                task.title = notionTask.title
                task.status = notionTask.status
                task.priority = notionTask.priority
                task.category = notionTask.category
                task.estimate = notionTask.estimate
                task.dueDate = notionTask.dueDate
                task.firstAction = notionTask.firstAction
                task.chapter = notionTask.chapter
                task.completedAt = notionTask.completedAt
                merged.append(task)
                notionById.removeValue(forKey: pageId)
            } else if task.notionPageId == nil {
                // Local-only task, keep it
                merged.append(task)
            }
            // If task has notionPageId but not found in Notion, it was deleted there — drop it
        }

        // Add new tasks from Notion
        for (_, task) in notionById {
            merged.append(task)
        }

        tasks = merged
        saveTasks()
        logger.info("Merged: \(merged.count) tasks total")
    }

    // MARK: - Persistence

    private func saveTasks() {
        do {
            let data = try JSONEncoder().encode(tasks)
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        } catch {
            logger.error("Failed to save tasks: \(error.localizedDescription)")
        }
    }

    private func loadTasks() {
        guard let data = UserDefaults.standard.data(forKey: Self.storageKey) else { return }
        do {
            tasks = try JSONDecoder().decode([TaskItem].self, from: data)
            logger.info("Loaded \(self.tasks.count) tasks")
        } catch {
            logger.error("Failed to load tasks: \(error.localizedDescription)")
            // Schema might have changed, clear stale data
            UserDefaults.standard.removeObject(forKey: Self.storageKey)
        }
    }
}
