import AppKit

enum NotchiTask: String, CaseIterable {
    case idle, working, sleeping, compacting, waiting
    case error              // Tool failed or session errored
    case permissionRequired // Needs user to Allow/Deny in terminal

    var animationFPS: Double {
        switch self {
        case .compacting: return 6.0
        case .sleeping: return 2.0
        case .idle, .waiting, .permissionRequired: return 3.0
        case .working: return 4.0
        case .error: return 2.0
        }
    }

    /// Maps to sprite sheet prefix. New states reuse existing sprites.
    var spritePrefix: String {
        switch self {
        case .error: return "working"
        case .permissionRequired: return "waiting"
        default: return rawValue
        }
    }

    var bobDuration: Double {
        switch self {
        case .sleeping:                    return 4.0
        case .idle, .waiting:              return 1.5
        case .permissionRequired:          return 0.8
        case .working:                     return 0.4
        case .compacting:                  return 0.5
        case .error:                       return 2.0
        }
    }

    var bobAmplitude: CGFloat {
        switch self {
        case .sleeping, .compacting, .error: return 0
        case .idle:                          return 1.5
        case .waiting:                       return 0.5
        case .permissionRequired:            return 1.0
        case .working:                       return 0.5
        }
    }

    var canWalk: Bool {
        switch self {
        case .sleeping, .compacting, .waiting, .permissionRequired, .error:
            return false
        case .idle, .working:
            return true
        }
    }

    var displayName: String {
        switch self {
        case .idle:                return "Idle"
        case .working:             return "Working..."
        case .sleeping:            return "Sleeping"
        case .compacting:          return "Compacting..."
        case .waiting:             return "Waiting..."
        case .error:               return "Error"
        case .permissionRequired:  return "Action needed"
        }
    }

    var walkFrequencyRange: ClosedRange<Double> {
        switch self {
        case .sleeping, .waiting, .permissionRequired, .error: return 30.0...60.0
        case .idle:               return 8.0...15.0
        case .working:            return 5.0...12.0
        case .compacting:         return 15.0...25.0
        }
    }

    var frameCount: Int {
        switch self {
        case .compacting: return 5
        default: return 6
        }
    }

    var columns: Int {
        switch self {
        case .compacting: return 5
        default: return 6
        }
    }
}

enum NotchiEmotion: String, CaseIterable {
    case neutral, happy, sad, sob

    var swayAmplitude: Double {
        switch self {
        case .neutral: return 0.5
        case .happy:   return 1.0
        case .sad:     return 0.25
        case .sob:     return 0.15
        }
    }
}

struct NotchiState: Equatable {
    var task: NotchiTask
    var emotion: NotchiEmotion = .neutral

    /// Resolves the sprite sheet name with fallback chain: exact emotion -> sad (for sob) -> neutral.
    var spriteSheetName: String {
        let name = "\(task.spritePrefix)_\(emotion.rawValue)"
        if NSImage(named: name) != nil { return name }
        if emotion == .sob {
            let sadName = "\(task.spritePrefix)_sad"
            if NSImage(named: sadName) != nil { return sadName }
        }
        return "\(task.spritePrefix)_neutral"
    }
    var animationFPS: Double { task.animationFPS }
    var bobDuration: Double { task.bobDuration }
    var bobAmplitude: CGFloat {
        switch emotion {
        case .sob: return 0
        case .sad: return task.bobAmplitude * 0.5
        default:   return task.bobAmplitude
        }
    }
    var swayAmplitude: Double { emotion.swayAmplitude }
    var canWalk: Bool { emotion == .sob ? false : task.canWalk }
    var displayName: String { task.displayName }
    var walkFrequencyRange: ClosedRange<Double> { task.walkFrequencyRange }
    var frameCount: Int { task.frameCount }
    var columns: Int { task.columns }

    static let idle = NotchiState(task: .idle)
    static let working = NotchiState(task: .working)
    static let sleeping = NotchiState(task: .sleeping)
    static let compacting = NotchiState(task: .compacting)
    static let waiting = NotchiState(task: .waiting)
    static let error = NotchiState(task: .error, emotion: .sad)
    static let permissionRequired = NotchiState(task: .permissionRequired)
}
