import SwiftUI

struct TaskRowView: View {
    let task: TaskItem
    let onToggle: () -> Void
    let onDelete: () -> Void
    @State private var isHovered = false

    private var priorityColor: Color {
        switch task.priority {
        case .mustToday: return TerminalColors.red
        case .wantToday: return TerminalColors.amber
        case .thisWeek:  return TerminalColors.green
        case .later:     return TerminalColors.dimmedText
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onToggle) {
                Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 14))
                    .foregroundColor(task.isCompleted ? TerminalColors.green : TerminalColors.secondaryText)
            }
            .buttonStyle(.plain)

            Circle()
                .fill(priorityColor)
                .frame(width: 6, height: 6)

            VStack(alignment: .leading, spacing: 2) {
                Text(task.title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(task.isCompleted ? TerminalColors.dimmedText : TerminalColors.primaryText)
                    .strikethrough(task.isCompleted)
                    .lineLimit(2)

                HStack(spacing: 6) {
                    Text(task.category.displayName)
                        .font(.system(size: 10))
                        .foregroundColor(TerminalColors.dimmedText)

                    if let estimate = task.estimate {
                        Text(estimate.displayName)
                            .font(.system(size: 10))
                            .foregroundColor(TerminalColors.dimmedText)
                    }

                    if let dateStr = task.dueDateDisplay {
                        HStack(spacing: 2) {
                            Image(systemName: "calendar")
                                .font(.system(size: 8))
                            Text(dateStr)
                                .font(.system(size: 10, weight: task.isOverdue ? .bold : .regular))
                        }
                        .foregroundColor(task.isOverdue ? TerminalColors.red : TerminalColors.dimmedText)
                    }
                }
            }

            Spacer()

            if isHovered {
                Button(action: onDelete) {
                    Image(systemName: "trash")
                        .font(.system(size: 11))
                        .foregroundColor(TerminalColors.red.opacity(0.7))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 6)
        .background(isHovered ? TerminalColors.hoverBackground : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .onHover { hovering in
            isHovered = hovering
        }
    }
}

struct TaskPanelView: View {
    var taskStore: TaskStore = .shared
    var notionSync: NotionSyncService = .shared
    var remindersSync: RemindersSyncService = .shared
    @State private var showCompleted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header
            HStack(spacing: 6) {
                Text("\(taskStore.pendingCount) tasks")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(TerminalColors.secondaryText)

                // Notion sync button
                Button {
                    Task { @MainActor in
                        await notionSync.sync()
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: notionSync.isSyncing ? "arrow.triangle.2.circlepath" : "arrow.clockwise")
                            .font(.system(size: 10))
                        if notionSync.isSyncing {
                            Text("Syncing...")
                                .font(.system(size: 9))
                        }
                    }
                    .foregroundColor(notionSync.isSyncing ? TerminalColors.amber : TerminalColors.secondaryText)
                    .frame(height: 20)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                // Reminders sync button
                Button {
                    Task { @MainActor in
                        if remindersSync.isAuthorized {
                            await remindersSync.syncToReminders()
                        } else {
                            await remindersSync.requestAccess()
                        }
                    }
                } label: {
                    Image(systemName: remindersSync.isAuthorized ? "checkmark.icloud" : "icloud.slash")
                        .font(.system(size: 11))
                        .foregroundColor(remindersSync.isAuthorized ? TerminalColors.green : TerminalColors.dimmedText)
                        .frame(width: 24, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Spacer()

                if !taskStore.completedTasks.isEmpty {
                    Button(action: { showCompleted.toggle() }) {
                        Text(showCompleted ? "Hide done" : "Show done")
                            .font(.system(size: 10))
                            .foregroundColor(TerminalColors.dimmedText)
                    }
                    .buttonStyle(.plain)
                }

                if showCompleted && !taskStore.completedTasks.isEmpty {
                    Button(action: { taskStore.clearCompleted() }) {
                        Text("Clear")
                            .font(.system(size: 10))
                            .foregroundColor(TerminalColors.red.opacity(0.7))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 6)

            // Task list
            if taskStore.tasks.isEmpty {
                emptyState
            } else {
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 2) {
                        ForEach(taskStore.pendingTasks) { task in
                            TaskRowView(
                                task: task,
                                onToggle: {
                                    taskStore.toggleComplete(task.id)
                                    // Sync status change to Notion
                                    if let updatedTask = taskStore.tasks.first(where: { $0.id == task.id }),
                                       updatedTask.notionPageId != nil {
                                        Task { await notionSync.updateTaskStatus(updatedTask) }
                                    }
                                },
                                onDelete: { taskStore.deleteTask(task.id) }
                            )
                        }

                        if showCompleted {
                            ForEach(taskStore.completedTasks) { task in
                                TaskRowView(
                                    task: task,
                                    onToggle: {
                                        taskStore.toggleComplete(task.id)
                                        if let updatedTask = taskStore.tasks.first(where: { $0.id == task.id }),
                                           updatedTask.notionPageId != nil {
                                            Task { await notionSync.updateTaskStatus(updatedTask) }
                                        }
                                    },
                                    onDelete: { taskStore.deleteTask(task.id) }
                                )
                            }
                        }
                    }
                }
                .frame(maxHeight: 160)
            }

            Spacer(minLength: 8)

            // Input
            TaskInputView { newTasks in
                taskStore.addTasks(newTasks)
                // Push new tasks to Notion
                for var task in newTasks {
                    Task {
                        if let pageId = await notionSync.createTask(task) {
                            task.notionPageId = pageId
                        }
                    }
                }
                // Sync to Reminders
                if remindersSync.isAuthorized {
                    Task { await remindersSync.syncToReminders() }
                }
            }
            .padding(.bottom, 4)
        }
        .onAppear {
            // Manual sync when user opens task list (in addition to background polling)
            if notionSync.isConfigured {
                Task { await notionSync.sync() }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 6) {
            Spacer()
            Text("No tasks yet")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(TerminalColors.secondaryText)
            Text(notionSync.isConfigured
                 ? "Tap sync or type below"
                 : "Set Notion key in settings, or type below")
                .font(.system(size: 11))
                .foregroundColor(TerminalColors.dimmedText)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}
