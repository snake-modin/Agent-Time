import Foundation

enum UsageSource: Codable, Hashable, Identifiable {
    case codex
    case vscode
    case antigravity
    case app(bundleIdentifier: String, name: String)
    case port(Int)

    static let defaults: [Self] = [.codex, .vscode, .antigravity, .port(3080), .port(3081)]

    var id: String {
        switch self {
        case .codex: return "codex"
        case .vscode: return "vscode"
        case .antigravity: return "antigravity"
        case .app(let bundleIdentifier, _): return "app:\(bundleIdentifier)"
        case .port(let number): return String(number)
        }
    }

    var name: String {
        switch self {
        case .codex: return "Codex"
        case .vscode: return "VS Code"
        case .antigravity: return "Antigravity"
        case .app(_, let name): return name
        case .port(let number): return "端口 \(number)"
        }
    }

    var applicationIdentifiers: [String] {
        switch self {
        case .codex: return ["com.openai.codex"]
        case .vscode: return ["com.microsoft.VSCode", "com.microsoft.VSCodeInsiders"]
        case .antigravity: return ["com.google.antigravity"]
        case .app(let bundleIdentifier, _): return [bundleIdentifier]
        case .port: return []
        }
    }

    var portNumber: Int? {
        if case .port(let number) = self { return number }
        return nil
    }

    static func portNumber(from input: String) -> Int? {
        let digits = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard digits.utf8.allSatisfy({ (48...57).contains($0) }),
              let number = Int(digits), (1...65_535).contains(number) else { return nil }
        return number
    }

    static func browserPort(_ url: String) -> Int? {
        guard let components = URLComponents(string: url),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host, !host.isEmpty else { return nil }
        let port = components.port ?? (scheme == "https" ? 443 : 80)
        return (1...65_535).contains(port) ? port : nil
    }
}

struct MonitoringRules: Codable, Equatable {
    private(set) var customSources: [UsageSource] = []
    private(set) var disabledIDs: Set<String> = []

    enum Addition: Equatable {
        case added, enabled, alreadyEnabled
    }

    var sources: [UsageSource] { UsageSource.defaults + customSources }

    var hasEnabledPorts: Bool {
        sources.contains { $0.portNumber != nil && isEnabled($0) }
    }

    func isEnabled(_ source: UsageSource) -> Bool {
        !disabledIDs.contains(source.id)
    }

    func source(forApplication identifier: String, browserPort: Int? = nil) -> UsageSource? {
        let enabled = sources.filter(isEnabled)
        if let browserPort, let portSource = enabled.first(where: { $0.portNumber == browserPort }) {
            return portSource
        }
        return enabled.first { $0.applicationIdentifiers.contains(identifier) }
    }

    mutating func add(_ source: UsageSource) -> Addition {
        if let existing = sources.first(where: {
            $0.id == source.id || $0.applicationIdentifiers.contains(where: source.applicationIdentifiers.contains)
        }) {
            return disabledIDs.remove(existing.id) == nil ? .alreadyEnabled : .enabled
        }
        customSources.append(source)
        return .added
    }

    mutating func setEnabled(_ enabled: Bool, for source: UsageSource) {
        if enabled {
            disabledIDs.remove(source.id)
        } else {
            disabledIDs.insert(source.id)
        }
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
        Int((days[day.key]?[source.id] ?? 0).rounded(.down))
    }

    func total(on day: UsageDay) -> Int {
        days[day.key]?.values.reduce(0) { $0 + Int($1.rounded(.down)) } ?? 0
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
            days[day.key, default: [:]][source.id, default: 0] += segmentEnd.timeIntervalSince(cursor)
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
