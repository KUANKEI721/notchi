import Foundation
import os.log

private let logger = Logger(subsystem: "com.ruban.notchi", category: "NotionSync")

@MainActor
@Observable
final class NotionSyncService {
    static let shared = NotionSyncService()

    private(set) var isSyncing = false
    private(set) var lastSyncTime: Date?
    private(set) var lastError: String?

    private static let databaseId = "ea4d85be-f8cf-47ad-9afb-d6de125c3cf7"
    private static let apiBase = "https://api.notion.com/v1"
    private static let apiVersion = "2022-06-28"
    private static let pollInterval: TimeInterval = 1800  // 30 minutes

    private var pollTimer: Task<Void, Never>?

    var isConfigured: Bool {
        AppSettings.notionApiKey != nil
    }

    private init() {}

    // MARK: - Polling

    func startPolling() {
        stopPolling()
        guard isConfigured else { return }

        pollTimer = Task { [weak self] in
            // Initial sync
            await self?.sync()

            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Self.pollInterval))
                guard !Task.isCancelled else { break }
                await self?.sync()
            }
        }
        logger.info("Started Notion polling (every \(Self.pollInterval)s)")
    }

    func stopPolling() {
        pollTimer?.cancel()
        pollTimer = nil
    }

    // MARK: - Fetch tasks from Notion

    func fetchTasks() async -> [TaskItem] {
        guard let apiKey = AppSettings.notionApiKey else {
            logger.info("No Notion API key configured")
            return []
        }

        do {
            let pages = try await queryDatabase(apiKey: apiKey)
            return pages.compactMap { parseTaskFromPage($0) }
        } catch {
            lastError = error.localizedDescription
            logger.error("Fetch failed: \(error.localizedDescription)")
            return []
        }
    }

    // MARK: - Sync (pull from Notion → merge into TaskStore)

    func sync() async {
        guard isConfigured else { return }
        guard !isSyncing else { return }

        isSyncing = true
        lastError = nil

        let notionTasks = await fetchTasks()

        if !notionTasks.isEmpty {
            TaskStore.shared.mergeFromNotion(notionTasks)
            lastSyncTime = Date()
            logger.info("Synced \(notionTasks.count) tasks from Notion")
        }

        isSyncing = false
    }

    // MARK: - Push a new task to Notion

    func createTask(_ task: TaskItem) async -> String? {
        guard let apiKey = AppSettings.notionApiKey else { return nil }

        do {
            let pageId = try await createPage(task: task, apiKey: apiKey)
            logger.info("Created Notion page: \(pageId)")
            return pageId
        } catch {
            lastError = error.localizedDescription
            logger.error("Create failed: \(error.localizedDescription)")
            return nil
        }
    }

    // MARK: - Update task status in Notion

    func updateTaskStatus(_ task: TaskItem) async {
        guard let apiKey = AppSettings.notionApiKey,
              let pageId = task.notionPageId else { return }

        do {
            try await updatePage(pageId: pageId, task: task, apiKey: apiKey)
            logger.info("Updated Notion page: \(pageId)")
        } catch {
            lastError = error.localizedDescription
            logger.error("Update failed: \(error.localizedDescription)")
        }
    }

    // MARK: - API calls

    private func queryDatabase(apiKey: String) async throws -> [[String: Any]] {
        let url = URL(string: "\(Self.apiBase)/databases/\(Self.databaseId)/query")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue(Self.apiVersion, forHTTPHeaderField: "Notion-Version")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        // Only fetch non-completed tasks by default
        let body: [String: Any] = [
            "filter": [
                "or": [
                    ["property": "Status", "select": ["equals": "🔲 待辦"]],
                    ["property": "Status", "select": ["equals": "🔄 進行中"]],
                    ["property": "Status", "select": ["equals": "⏸ 暫停"]]
                ]
            ],
            "sorts": [
                ["property": "Priority", "direction": "ascending"]
            ],
            "page_size": 50
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse,
              httpResponse.statusCode == 200 else {
            let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
            throw NSError(domain: "NotionSync", code: statusCode,
                          userInfo: [NSLocalizedDescriptionKey: "Notion API error: \(statusCode)"])
        }

        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        return json?["results"] as? [[String: Any]] ?? []
    }

    private func createPage(task: TaskItem, apiKey: String) async throws -> String {
        let url = URL(string: "\(Self.apiBase)/pages")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue(Self.apiVersion, forHTTPHeaderField: "Notion-Version")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        var properties: [String: Any] = [
            "Task": ["title": [["text": ["content": task.title]]]],
            "Status": ["select": ["name": task.status.notionValue]],
            "Priority": ["select": ["name": task.priority.notionValue]],
            "Category": ["select": ["name": task.category.notionValue]]
        ]

        if let estimate = task.estimate {
            properties["Estimated Time"] = ["select": ["name": estimate.notionValue]]
        }

        if let firstAction = task.firstAction, !firstAction.isEmpty {
            properties["First Action"] = ["rich_text": [["text": ["content": firstAction]]]]
        }

        let body: [String: Any] = [
            "parent": ["database_id": Self.databaseId],
            "properties": properties
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse,
              httpResponse.statusCode == 200 else {
            let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
            throw NSError(domain: "NotionSync", code: statusCode,
                          userInfo: [NSLocalizedDescriptionKey: "Create page error: \(statusCode)"])
        }

        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard let pageId = json?["id"] as? String else {
            throw NSError(domain: "NotionSync", code: -1,
                          userInfo: [NSLocalizedDescriptionKey: "No page ID in response"])
        }

        return pageId
    }

    private func updatePage(pageId: String, task: TaskItem, apiKey: String) async throws {
        let url = URL(string: "\(Self.apiBase)/pages/\(pageId)")!
        var request = URLRequest(url: url)
        request.httpMethod = "PATCH"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue(Self.apiVersion, forHTTPHeaderField: "Notion-Version")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let body: [String: Any] = [
            "properties": [
                "Status": ["select": ["name": task.status.notionValue]],
                "Priority": ["select": ["name": task.priority.notionValue]]
            ]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (_, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse,
              httpResponse.statusCode == 200 else {
            let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
            throw NSError(domain: "NotionSync", code: statusCode,
                          userInfo: [NSLocalizedDescriptionKey: "Update page error: \(statusCode)"])
        }
    }

    // MARK: - Parse Notion page → TaskItem

    private func parseTaskFromPage(_ page: [String: Any]) -> TaskItem? {
        guard let pageId = page["id"] as? String,
              let properties = page["properties"] as? [String: Any] else { return nil }

        // Title
        let titleProp = properties["Task"] as? [String: Any]
        let titleArray = titleProp?["title"] as? [[String: Any]]
        let title = titleArray?.compactMap { ($0["plain_text"] as? String) }.joined() ?? ""
        guard !title.isEmpty else { return nil }

        // Status
        let statusProp = properties["Status"] as? [String: Any]
        let statusSelect = statusProp?["select"] as? [String: Any]
        let statusName = statusSelect?["name"] as? String ?? ""
        let status = TaskStatus.fromNotion(statusName)

        // Priority
        let priorityProp = properties["Priority"] as? [String: Any]
        let prioritySelect = priorityProp?["select"] as? [String: Any]
        let priorityName = prioritySelect?["name"] as? String ?? ""
        let priority = TaskPriority.fromNotion(priorityName)

        // Category
        let categoryProp = properties["Category"] as? [String: Any]
        let categorySelect = categoryProp?["select"] as? [String: Any]
        let categoryName = categorySelect?["name"] as? String ?? ""
        let category = TaskCategory.fromNotion(categoryName)

        // Estimated Time
        let estProp = properties["Estimated Time"] as? [String: Any]
        let estSelect = estProp?["select"] as? [String: Any]
        let estName = estSelect?["name"] as? String
        let estimate = estName.flatMap { TaskEstimate.fromNotion($0) }

        // First Action
        let actionProp = properties["First Action"] as? [String: Any]
        let actionArray = actionProp?["rich_text"] as? [[String: Any]]
        let firstAction = actionArray?.compactMap { ($0["plain_text"] as? String) }.joined()

        // Chapter
        let chapterProp = properties["Chapter"] as? [String: Any]
        let chapterArray = chapterProp?["rich_text"] as? [[String: Any]]
        let chapter = chapterArray?.compactMap { ($0["plain_text"] as? String) }.joined()

        // Date
        let dateProp = properties["Date"] as? [String: Any]
        let dateValue = dateProp?["date"] as? [String: Any]
        let dateStart = dateValue?["start"] as? String
        var dueDate: Date? = nil
        if let dateStr = dateStart {
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd"
            dueDate = formatter.date(from: dateStr)
        }

        // Created time
        let createdTime = page["created_time"] as? String
        let createdAt = createdTime.flatMap { ISO8601DateFormatter().date(from: $0) } ?? Date()

        return TaskItem(
            notionPageId: pageId,
            title: title,
            status: status,
            priority: priority,
            category: category,
            estimate: estimate,
            dueDate: dueDate,
            firstAction: firstAction?.isEmpty == true ? nil : firstAction,
            chapter: chapter?.isEmpty == true ? nil : chapter,
            createdAt: createdAt,
            completedAt: status.isCompleted ? Date() : nil
        )
    }
}
