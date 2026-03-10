import Foundation
import os.log

private let logger = Logger(subsystem: "com.ruban.notchi", category: "EmotionAnalyzer")

private struct HaikuResponse: Decodable {
    let content: [ContentBlock]

    struct ContentBlock: Decodable {
        let text: String?
    }
}

private struct EmotionResponse: Decodable {
    let emotion: String
    let intensity: Double
}

@MainActor
final class EmotionAnalyzer {
    static let shared = EmotionAnalyzer()

    private static let apiURL = URL(string: "https://api.anthropic.com/v1/messages")!
    private static let model = "claude-haiku-4-5-20251001"
    private static let validEmotions: Set<String> = ["happy", "sad", "neutral"]

    private static let systemPrompt = """
        Classify the emotional tone of the user's message into exactly one emotion and an intensity score.
        Emotions: happy, sad, neutral.
        Happy: explicit praise ("great job", "thank you!"), gratitude, celebration, positive profanity ("LETS FUCKING GO").
        Sad: frustration, anger, insults, complaints, feeling stuck, disappointment, negative profanity.
        Neutral: instructions, requests, task descriptions, questions, enthusiasm about work, factual statements. Exclamation marks or urgency about a task do NOT make it happy — only genuine positive sentiment toward the AI or outcome does.
        Default to neutral when unsure. Most coding instructions are neutral regardless of tone.
        Intensity: 0.0 (barely noticeable) to 1.0 (very strong). ALL CAPS text indicates stronger emotion — increase intensity by 0.2-0.3 compared to the same message in lowercase.
        Reply with ONLY valid JSON: {"emotion": "...", "intensity": ...}
        """

    // MARK: - Rule-based keyword patterns

    private static let happyPatterns: [(pattern: String, intensity: Double)] = [
        // Chinese - strong
        ("太棒了", 0.9), ("好厲害", 0.85), ("太強了", 0.85), ("完美", 0.8), ("讚", 0.75),
        ("好棒", 0.8), ("太好了", 0.8), ("厲害", 0.7), ("漂亮", 0.7), ("優秀", 0.7),
        // Chinese - medium
        ("謝謝", 0.6), ("感謝", 0.6), ("不錯", 0.55), ("可以", 0.4), ("好的", 0.35),
        ("成功了", 0.75), ("做到了", 0.75), ("終於", 0.65), ("好用", 0.6), ("喜歡", 0.65),
        ("好可愛", 0.8), ("可愛", 0.7), ("哈哈", 0.6), ("開心", 0.7),
        // English - strong
        ("amazing", 0.9), ("awesome", 0.85), ("perfect", 0.85), ("incredible", 0.9),
        ("fantastic", 0.85), ("brilliant", 0.85), ("excellent", 0.8), ("wonderful", 0.8),
        ("love it", 0.85), ("love this", 0.85), ("lets go", 0.9), ("let's go", 0.9),
        // English - medium
        ("great", 0.7), ("nice", 0.6), ("good job", 0.7), ("well done", 0.7),
        ("thanks", 0.55), ("thank you", 0.6), ("cool", 0.5), ("works", 0.45),
        ("beautiful", 0.7), ("nailed it", 0.8), ("spot on", 0.7),
    ]

    private static let sadPatterns: [(pattern: String, intensity: Double)] = [
        // Chinese - strong
        ("怎麼又", 0.8), ("又錯了", 0.85), ("搞什麼", 0.8), ("什麼鬼", 0.8),
        ("爛透了", 0.9), ("垃圾", 0.9), ("廢物", 0.9), ("太爛了", 0.85),
        // Chinese - medium
        ("不對", 0.6), ("錯了", 0.6), ("有問題", 0.55), ("怎麼辦", 0.5),
        ("壞了", 0.6), ("失敗", 0.65), ("不行", 0.5), ("煩", 0.65), ("累了", 0.6),
        ("頭痛", 0.6), ("崩潰", 0.8), ("放棄", 0.75), ("不想", 0.6), ("受不了", 0.8),
        ("為什麼", 0.45), ("還是不", 0.6), ("沒用", 0.7), ("無法", 0.5),
        // English - strong
        ("wtf", 0.85), ("damn", 0.7), ("shit", 0.75), ("fuck", 0.85),
        ("terrible", 0.8), ("horrible", 0.8), ("awful", 0.8), ("worst", 0.85),
        ("hate", 0.8), ("useless", 0.75), ("broken", 0.65), ("stupid", 0.75),
        // English - medium
        ("bug", 0.5), ("error", 0.5), ("wrong", 0.55), ("fail", 0.6),
        ("frustrated", 0.7), ("annoying", 0.65), ("stuck", 0.6), ("confused", 0.55),
        ("doesn't work", 0.65), ("not working", 0.65), ("still broken", 0.7),
        ("give up", 0.75), ("tired", 0.55), ("ugh", 0.6),
    ]

    private init() {}

    func analyze(_ prompt: String) async -> (emotion: String, intensity: Double) {
        // Try API first if key exists
        if let apiKey = AppSettings.anthropicApiKey, !apiKey.isEmpty {
            let start = ContinuousClock.now
            do {
                let result = try await callHaiku(prompt: prompt, apiKey: apiKey)
                let elapsed = ContinuousClock.now - start
                logger.info("[API] Analysis took \(elapsed, privacy: .public)")
                return result
            } catch {
                let elapsed = ContinuousClock.now - start
                logger.error("[API] Haiku failed (\(elapsed, privacy: .public)): \(error.localizedDescription), falling back to rules")
            }
        }

        // Rule-based fallback (always available)
        let result = analyzeWithRules(prompt)
        logger.info("[Rules] \"\(prompt.prefix(40), privacy: .public)\" → \(result.emotion) (\(String(format: "%.2f", result.intensity)))")
        return result
    }

    // MARK: - Rule-based Analysis

    private func analyzeWithRules(_ prompt: String) -> (emotion: String, intensity: Double) {
        let lower = prompt.lowercased()
        let isAllCaps = prompt == prompt.uppercased() && prompt.count > 3
        let capsBoost: Double = isAllCaps ? 0.25 : 0

        // Score both emotions
        var happyScore: Double = 0
        var happyHits = 0
        for (pattern, intensity) in Self.happyPatterns {
            if lower.contains(pattern.lowercased()) {
                happyScore = max(happyScore, intensity)
                happyHits += 1
            }
        }

        var sadScore: Double = 0
        var sadHits = 0
        for (pattern, intensity) in Self.sadPatterns {
            if lower.contains(pattern.lowercased()) {
                sadScore = max(sadScore, intensity)
                sadHits += 1
            }
        }

        // Multiple hits slightly boost intensity
        if happyHits > 1 { happyScore = min(1.0, happyScore + 0.1) }
        if sadHits > 1 { sadScore = min(1.0, sadScore + 0.1) }

        // Exclamation marks boost
        let exclamationCount = prompt.filter { $0 == "!" || $0 == "！" }.count
        if exclamationCount >= 2 {
            if happyScore > sadScore { happyScore = min(1.0, happyScore + 0.1) }
            if sadScore > happyScore { sadScore = min(1.0, sadScore + 0.1) }
        }

        // Apply caps boost
        happyScore = min(1.0, happyScore + capsBoost)
        sadScore = min(1.0, sadScore + capsBoost)

        // Determine winner
        if happyScore > sadScore && happyScore >= 0.35 {
            return ("happy", happyScore)
        } else if sadScore > happyScore && sadScore >= 0.35 {
            return ("sad", sadScore)
        }

        return ("neutral", 0.0)
    }

    // MARK: - Haiku API (optional, higher accuracy)

    private static func extractJSON(from text: String) -> String {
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

    private func callHaiku(prompt: String, apiKey: String) async throws -> (emotion: String, intensity: Double) {
        var request = URLRequest(url: Self.apiURL)
        request.httpMethod = "POST"
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.setValue("application/json", forHTTPHeaderField: "content-type")

        let body: [String: Any] = [
            "model": Self.model,
            "max_tokens": 50,
            "system": Self.systemPrompt,
            "messages": [
                ["role": "user", "content": prompt]
            ]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }

        guard httpResponse.statusCode == 200 else {
            logger.warning("Haiku API returned HTTP \(httpResponse.statusCode)")
            throw URLError(.badServerResponse)
        }

        let haikuResponse = try JSONDecoder().decode(HaikuResponse.self, from: data)

        guard let text = haikuResponse.content.first?.text else {
            throw URLError(.cannotParseResponse)
        }

        logger.debug("Haiku raw response: \(text, privacy: .public)")

        let jsonString = Self.extractJSON(from: text)
        let emotionResponse = try JSONDecoder().decode(EmotionResponse.self, from: Data(jsonString.utf8))

        let emotion = Self.validEmotions.contains(emotionResponse.emotion) ? emotionResponse.emotion : "neutral"
        let intensity = min(max(emotionResponse.intensity, 0.0), 1.0)

        return (emotion, intensity)
    }
}
