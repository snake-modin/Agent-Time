import Foundation

enum UsageSource: String, CaseIterable {
    case codex
    case vscode
    case antigravity
    case port3080 = "3080"
    case port3081 = "3081"

    var name: String {
        switch self {
        case .codex: return "Codex"
        case .vscode: return "VS Code"
        case .antigravity: return "Antigravity"
        case .port3080, .port3081: return "端口 \(rawValue)"
        }
    }

    static func application(_ bundleIdentifier: String) -> Self? {
        switch bundleIdentifier {
        case "com.openai.codex": return .codex
        case "com.microsoft.VSCode", "com.microsoft.VSCodeInsiders": return .vscode
        case "com.google.antigravity": return .antigravity
        default: return nil
        }
    }

    static func browserURL(_ url: String) -> Self? {
        guard let components = URLComponents(string: url),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host, !host.isEmpty,
              let port = components.port else { return nil }
        return Self(rawValue: String(port))
    }
}

struct UsageDay: Equatable {
    let start: Date
    let key: String

    init(_ date: Date, calendar: Calendar) {
        start = calendar.startOfDay(for: date)
        let components = calendar.dateComponents([.year, .month, .day], from: start)
        key = String(format: "%04d-%02d-%02d", components.year!, components.month!, components.day!)
    }

    init?(key: String, calendar: Calendar) {
        let components = key.split(separator: "-").compactMap { Int($0) }
        guard components.count == 3,
              let date = calendar.date(from: DateComponents(
                year: components[0], month: components[1], day: components[2]
              )) else { return nil }
        self.init(date, calendar: calendar)
        guard self.key == key else { return nil }
    }

    func offset(_ days: Int, calendar: Calendar) -> Self {
        Self(calendar.date(byAdding: .day, value: days, to: start) ?? start, calendar: calendar)
    }

    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .autoupdatingCurrent
        return calendar
    }
}

struct UsageHistory: Codable {
    private(set) var days: [String: [String: TimeInterval]] = [:]

    func seconds(_ source: UsageSource, on day: UsageDay) -> Int {
        Int((days[day.key]?[source.rawValue] ?? 0).rounded(.down))
    }

    func total(on day: UsageDay) -> Int {
        UsageSource.allCases.reduce(0) { $0 + seconds($1, on: day) }
    }

    func firstDay(through today: UsageDay, calendar: Calendar) -> UsageDay {
        guard let key = days.keys.min(), key < today.key,
              let day = UsageDay(key: key, calendar: calendar) else { return today }
        return day
    }

    mutating func add(_ source: UsageSource, from start: Date, to end: Date, calendar: Calendar) {
        var cursor = start
        while cursor < end {
            let day = UsageDay(cursor, calendar: calendar)
            let boundary = day.offset(1, calendar: calendar).start
            let segmentEnd = boundary > cursor ? min(end, boundary) : end
            days[day.key, default: [:]][source.rawValue, default: 0] += segmentEnd.timeIntervalSince(cursor)
            cursor = segmentEnd
        }
    }
}

struct ActivitySample {
    let wallTime: Date
    let uptime: TimeInterval
    let idleTime: TimeInterval
    let source: UsageSource?

    func usage(until next: Self, idleLimit: TimeInterval) -> (UsageSource, Date, Date)? {
        let elapsed = next.uptime - uptime
        guard let source, elapsed > 0, elapsed <= 3.5,
              abs(next.wallTime.timeIntervalSince(wallTime) - elapsed) < 1 else { return nil }

        var start = uptime
        if idleTime >= idleLimit {
            guard next.idleTime < idleLimit else { return nil }
            start = max(start, next.uptime - next.idleTime)
        }
        let end = next.uptime - max(0, next.idleTime - idleLimit)
        guard start < end else { return nil }
        return (source, next.wallTime.addingTimeInterval(start - next.uptime),
                next.wallTime.addingTimeInterval(end - next.uptime))
    }
}

func formattedDuration(_ seconds: Int) -> String {
    let hours = seconds / 3600
    let minutes = (seconds / 60) % 60
    let remainingSeconds = seconds % 60
    if hours == 0 {
        return String(format: "%02d:%02d", minutes, remainingSeconds)
    }
    return String(format: "%02d:%02d:%02d", hours, minutes, remainingSeconds)
}
