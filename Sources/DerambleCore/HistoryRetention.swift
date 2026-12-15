import Foundation

/// How long dictations are kept.
public enum HistoryRetention: Int, CaseIterable, Sendable {
    case none = 0
    case day = 1
    case week = 7
    case fortnight = 14
    case month = 30
    case quarter = 90
    case forever = -1

    public var label: String {
        switch self {
        case .none: "Don't keep history"
        case .day: "1 day"
        case .forever: "Forever"
        default: "\(rawValue) days"
        }
    }

    /// Entries older than this should be deleted. Nil means keep everything.
    public func cutoff(from now: Date = .now) -> Date? {
        switch self {
        case .forever: nil
        case .none: .distantFuture
        default: now.addingTimeInterval(-Double(rawValue) * 86_400)
        }
    }
}
