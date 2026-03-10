import Foundation

// Maps exactly to Notion Task Master's Priority select
enum TaskPriority: String, Codable, CaseIterable {
    case mustToday    // 🔴 今日必完成
    case wantToday    // 🟡 今日想完成
    case thisWeek     // 🟢 本週
    case later        // ⚪ 之後

    var displayName: String {
        switch self {
        case .mustToday: return "🔴 Must"
        case .wantToday: return "🟡 Want"
        case .thisWeek:  return "🟢 Week"
        case .later:     return "⚪ Later"
        }
    }

    var notionValue: String {
        switch self {
        case .mustToday: return "🔴 今日必完成"
        case .wantToday: return "🟡 今日想完成"
        case .thisWeek:  return "🟢 本週"
        case .later:     return "⚪ 之後"
        }
    }

    var sortOrder: Int {
        switch self {
        case .mustToday: return 0
        case .wantToday: return 1
        case .thisWeek:  return 2
        case .later:     return 3
        }
    }

    static func fromNotion(_ value: String) -> TaskPriority {
        switch value {
        case "🔴 今日必完成": return .mustToday
        case "🟡 今日想完成": return .wantToday
        case "🟢 本週":      return .thisWeek
        case "⚪ 之後":      return .later
        default:             return .later
        }
    }
}

// Maps exactly to Notion Task Master's Category select
enum TaskCategory: String, Codable, CaseIterable {
    case thesis, code, trading, other

    var displayName: String {
        switch self {
        case .thesis:  return "📝 論文"
        case .code:    return "💻 程式"
        case .trading: return "📈 交易"
        case .other:   return "🗂 其他"
        }
    }

    var notionValue: String {
        switch self {
        case .thesis:  return "📝 論文"
        case .code:    return "💻 程式"
        case .trading: return "📈 交易"
        case .other:   return "🗂 其他"
        }
    }

    var sfSymbol: String {
        switch self {
        case .thesis:  return "pencil"
        case .code:    return "chevron.left.forwardslash.chevron.right"
        case .trading: return "chart.line.uptrend.xyaxis"
        case .other:   return "square.grid.2x2"
        }
    }

    static func fromNotion(_ value: String) -> TaskCategory {
        switch value {
        case "📝 論文": return .thesis
        case "💻 程式": return .code
        case "📈 交易": return .trading
        case "🗂 其他": return .other
        default:       return .other
        }
    }
}

// Maps exactly to Notion Task Master's Status select
enum TaskStatus: String, Codable, CaseIterable {
    case todo, inProgress, done, paused, cancelled

    var displayName: String {
        switch self {
        case .todo:       return "🔲 待辦"
        case .inProgress: return "🔄 進行中"
        case .done:       return "✅ 完成"
        case .paused:     return "⏸ 暫停"
        case .cancelled:  return "❌ 放棄"
        }
    }

    var notionValue: String {
        switch self {
        case .todo:       return "🔲 待辦"
        case .inProgress: return "🔄 進行中"
        case .done:       return "✅ 完成"
        case .paused:     return "⏸ 暫停"
        case .cancelled:  return "❌ 放棄"
        }
    }

    var isCompleted: Bool {
        self == .done || self == .cancelled
    }

    static func fromNotion(_ value: String) -> TaskStatus {
        switch value {
        case "🔲 待辦":   return .todo
        case "🔄 進行中": return .inProgress
        case "✅ 完成":   return .done
        case "⏸ 暫停":   return .paused
        case "❌ 放棄":   return .cancelled
        default:         return .todo
        }
    }
}

// Maps to Notion Task Master's Estimated Time select
enum TaskEstimate: String, Codable, CaseIterable {
    case quick, half, hour, long

    var displayName: String {
        switch self {
        case .quick: return "⚡ 15m"
        case .half:  return "🕐 30m"
        case .hour:  return "🕑 1hr"
        case .long:  return "🕒 2hr+"
        }
    }

    var notionValue: String {
        switch self {
        case .quick: return "⚡ 15min"
        case .half:  return "🕐 30min"
        case .hour:  return "🕑 1hr"
        case .long:  return "🕒 2hr+"
        }
    }

    var minutes: Int {
        switch self {
        case .quick: return 15
        case .half:  return 30
        case .hour:  return 60
        case .long:  return 120
        }
    }

    static func fromNotion(_ value: String) -> TaskEstimate? {
        switch value {
        case "⚡ 15min": return .quick
        case "🕐 30min": return .half
        case "🕑 1hr":   return .hour
        case "🕒 2hr+":  return .long
        default:         return nil
        }
    }

    static func fromMinutes(_ minutes: Int) -> TaskEstimate {
        switch minutes {
        case ...15:  return .quick
        case ...30:  return .half
        case ...60:  return .hour
        default:     return .long
        }
    }
}

struct TaskItem: Identifiable, Codable, Equatable {
    let id: UUID
    var notionPageId: String?  // Notion page ID for sync
    var title: String
    var status: TaskStatus
    var priority: TaskPriority
    var category: TaskCategory
    var estimate: TaskEstimate?
    var dueDate: Date?         // Notion's Date field
    var firstAction: String?
    var chapter: String?
    var createdAt: Date
    var completedAt: Date?

    var isCompleted: Bool { status.isCompleted }

    var dueDateDisplay: String? {
        guard let date = dueDate else { return nil }
        let calendar = Calendar.current
        if calendar.isDateInToday(date) {
            return "Today"
        } else if calendar.isDateInTomorrow(date) {
            return "Tomorrow"
        } else if calendar.isDateInYesterday(date) {
            return "Yesterday"
        } else {
            let formatter = DateFormatter()
            formatter.dateFormat = "M/d"
            return formatter.string(from: date)
        }
    }

    var isOverdue: Bool {
        guard let date = dueDate, !isCompleted else { return false }
        return date < Calendar.current.startOfDay(for: Date())
    }

    init(
        id: UUID = UUID(),
        notionPageId: String? = nil,
        title: String,
        status: TaskStatus = .todo,
        priority: TaskPriority = .later,
        category: TaskCategory = .other,
        estimate: TaskEstimate? = nil,
        dueDate: Date? = nil,
        firstAction: String? = nil,
        chapter: String? = nil,
        createdAt: Date = Date(),
        completedAt: Date? = nil
    ) {
        self.id = id
        self.notionPageId = notionPageId
        self.title = title
        self.status = status
        self.priority = priority
        self.category = category
        self.estimate = estimate
        self.dueDate = dueDate
        self.firstAction = firstAction
        self.chapter = chapter
        self.createdAt = createdAt
        self.completedAt = completedAt
    }
}
