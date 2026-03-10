import Foundation
import os.log

private let logger = Logger(subsystem: "com.ruban.notchi", category: "TaskAIService")

private struct TaskAIResponse: Decodable {
    let tasks: [ParsedTask]

    struct ParsedTask: Decodable {
        let title: String
        let priority: String
        let category: String
        let estimatedMinutes: Int?

        enum CodingKeys: String, CodingKey {
            case title, priority, category
            case estimatedMinutes = "estimated_minutes"
        }
    }
}

private struct HaikuAPIResponse: Decodable {
    let content: [ContentBlock]

    struct ContentBlock: Decodable {
        let text: String?
    }
}

@MainActor
final class TaskAIService {
    static let shared = TaskAIService()

    private static let apiURL = URL(string: "https://api.anthropic.com/v1/messages")!
    private static let model = "claude-haiku-4-5-20251001"

    private static let systemPrompt = """
        You are a task parser. The user will send you a natural language message containing one or more tasks.
        Split the input into individual tasks and classify each one.

        For each task, provide:
        - title: A clear, concise task title (under 60 chars)
        - priority: "must_today", "want_today", "this_week", or "later"
        - category: "thesis" (論文/paper), "code" (程式/coding), "trading" (交易), or "other"
        - estimated_minutes: estimated time in minutes (integer, null if unclear)

        Priority guide:
        - must_today: deadlines today, urgent, time-sensitive, blockers
        - want_today: important but flexible within today
        - this_week: should be done this week
        - later: nice-to-have, can be deferred

        Reply with ONLY valid JSON: {"tasks": [...]}
        """

    private init() {}

    func parseTasks(from input: String) async -> [TaskItem] {
        guard let apiKey = AppSettings.anthropicApiKey, !apiKey.isEmpty else {
            logger.info("No API key, creating single task from input")
            return [TaskItem(title: input.trimmingCharacters(in: .whitespacesAndNewlines))]
        }

        do {
            let parsed = try await callHaiku(input: input, apiKey: apiKey)
            return parsed.tasks.map { parsedTask in
                let priority: TaskPriority = {
                    switch parsedTask.priority {
                    case "must_today": return .mustToday
                    case "want_today": return .wantToday
                    case "this_week": return .thisWeek
                    default: return .later
                    }
                }()

                let category: TaskCategory = {
                    switch parsedTask.category {
                    case "thesis": return .thesis
                    case "code": return .code
                    case "trading": return .trading
                    default: return .other
                    }
                }()

                let estimate = parsedTask.estimatedMinutes.map { TaskEstimate.fromMinutes($0) }

                return TaskItem(
                    title: parsedTask.title,
                    priority: priority,
                    category: category,
                    estimate: estimate
                )
            }
        } catch {
            logger.error("Task parsing failed: \(error.localizedDescription)")
            return [TaskItem(title: input.trimmingCharacters(in: .whitespacesAndNewlines))]
        }
    }

    private func callHaiku(input: String, apiKey: String) async throws -> TaskAIResponse {
        var request = URLRequest(url: Self.apiURL)
        request.httpMethod = "POST"
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.setValue("application/json", forHTTPHeaderField: "content-type")

        let body: [String: Any] = [
            "model": Self.model,
            "max_tokens": 500,
            "system": Self.systemPrompt,
            "messages": [
                ["role": "user", "content": input]
            ]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse,
              httpResponse.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }

        let haikuResponse = try JSONDecoder().decode(HaikuAPIResponse.self, from: data)

        guard let text = haikuResponse.content.first?.text else {
            throw URLError(.cannotParseResponse)
        }

        logger.debug("Task AI raw response: \(text, privacy: .public)")

        let jsonString = extractJSON(from: text)
        return try JSONDecoder().decode(TaskAIResponse.self, from: Data(jsonString.utf8))
    }

    private func extractJSON(from text: String) -> String {
        var cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)

        if cleaned.hasPrefix("```") {
            if let firstNewline = cleaned.firstIndex(of: "\n") {
                cleaned = String(cleaned[cleaned.index(after: firstNewline)...])
            }
            if cleaned.hasSuffix("```") {
                cleaned = String(cleaned.dropLast(3))
            }
            cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        if let start = cleaned.firstIndex(of: "{"),
           let end = cleaned.lastIndex(of: "}") {
            cleaned = String(cleaned[start...end])
        }

        return cleaned
    }
}
