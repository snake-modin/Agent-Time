import AppKit
import CoreServices

@main
struct UsageChecks {
    static func main() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        let midnight = calendar.date(from: DateComponents(year: 2026, month: 12, day: 5))!
        let yesterday = UsageDay(midnight.addingTimeInterval(-1), calendar: calendar)
        let today = UsageDay(midnight, calendar: calendar)
        precondition(yesterday.key == "2026-12-04")
        precondition(UsageDay(key: today.key, calendar: calendar) == today)
        precondition(UsageDay(key: "2026-02-30", calendar: calendar) == nil)

        var history = UsageHistory()
        history.add(.codex, from: midnight.addingTimeInterval(-2), to: midnight.addingTimeInterval(3), calendar: calendar)
        history.add(.port(3081), from: midnight, to: midnight.addingTimeInterval(7), calendar: calendar)
        precondition(history.total(on: yesterday) == 2)
        precondition(history.seconds(.codex, on: today) == 3)
        precondition(history.seconds(.port(3081), on: today) == 7)
        precondition(history.total(on: today) == 10)
        precondition(history.firstDay(through: today, calendar: calendar) == yesterday)
        let tomorrow = today.offset(1, calendar: calendar)
        let nextWeek = today.offset(7, calendar: calendar)
        precondition(history.total(on: tomorrow) == 0)
        precondition(history.firstDay(through: nextWeek, calendar: calendar) == yesterday)
        precondition(UsageHistory().firstDay(through: today, calendar: calendar) == today)
        let roundTrip = try JSONDecoder().decode(UsageHistory.self, from: JSONEncoder().encode(history))
        precondition(roundTrip.total(on: today) == 10)
        let legacyJSON = Data(#"{"days":{"2026-12-05":{"codex":5,"vscode":6,"antigravity":7,"3080":8,"3081":9}}}"#.utf8)
        let legacy = try JSONDecoder().decode(UsageHistory.self, from: legacyJSON)
        precondition(legacy.total(on: today) == 35)
        precondition(legacy.seconds(.port(3080), on: today) == 8)
        precondition(formattedDuration(0) == "00:00")
        precondition(formattedDuration(65) == "01:05")
        precondition(formattedDuration(3599) == "59:59")
        precondition(formattedDuration(3600) == "01:00:00")
        precondition(formattedDuration(3661) == "01:01:01")
        precondition(formattedDuration(360001) == "100:00:01")

        func sample(_ time: TimeInterval, idle: TimeInterval, source: UsageSource? = .codex) -> ActivitySample {
            ActivitySample(wallTime: midnight.addingTimeInterval(time), uptime: time,
                           idleTime: idle, source: source)
        }
        let cutoff = sample(100, idle: 59).usage(until: sample(102, idle: 61), idleLimit: 60)!
        precondition(cutoff.2.timeIntervalSince(cutoff.1) == 1)
        let resumed = sample(102, idle: 61).usage(until: sample(103, idle: 0.5), idleLimit: 60)!
        precondition(resumed.2.timeIntervalSince(resumed.1) == 0.5)
        precondition(sample(100, idle: 0).usage(until: sample(104, idle: 0), idleLimit: 60) == nil)
        precondition(sample(100, idle: 61).usage(until: sample(101, idle: 62), idleLimit: 60) == nil)
        let switchApps = sample(100, idle: 0).usage(until: sample(101, idle: 0, source: .vscode), idleLimit: 60)
        precondition(switchApps?.0 == .codex)
        var monitors = MonitoringRules()
        precondition(monitors.source(forApplication: "com.openai.codex") == .codex)
        precondition(monitors.source(forApplication: "com.microsoft.VSCode") == .vscode)
        precondition(monitors.source(forApplication: "com.microsoft.VSCodeInsiders") == .vscode)
        precondition(monitors.source(forApplication: "com.google.antigravity") == .antigravity)
        for source in UsageSource.defaults {
            precondition(ActivityTracker.Status.active(source).isTracking)
        }
        precondition(!ActivityTracker.Status.waiting.isTracking)
        precondition(!ActivityTracker.Status.idle.isTracking)
        precondition(!ActivityTracker.Status.permissionRequired(.chrome).isTracking)
        func browserSource(_ url: String) -> UsageSource? {
            monitors.source(forApplication: Browser.chrome.rawValue, browserPort: UsageSource.browserPort(url))
        }
        precondition(browserSource("http://127.0.0.1:3080/codex") == .port(3080))
        precondition(browserSource("http://[::1]:3081") == .port(3081))
        precondition(browserSource("https://dev.example.net:3081/path") == .port(3081))
        precondition(browserSource("https://example.net/localhost:3080") == nil)
        precondition(browserSource("https://localhost:3082/?port=3080") == nil)
        precondition(UsageSource.browserPort("file:///tmp/3080") == nil)
        precondition(UsageSource.browserPort("http://localhost:65536") == nil)
        precondition(UsageSource.portNumber(from: " 5173 ") == 5173)
        precondition(UsageSource.portNumber(from: "65535") == 65_535)
        for invalid in ["", "0", "65536", "3.5", "+443", "localhost:5173"] {
            precondition(UsageSource.portNumber(from: invalid) == nil)
        }

        let chrome = UsageSource.app(bundleIdentifier: Browser.chrome.rawValue, name: "Chrome")
        let customPort = UsageSource.port(5173)
        precondition(monitors.add(chrome) == .added)
        precondition(monitors.add(customPort) == .added)
        precondition(monitors.add(customPort) == .alreadyEnabled)
        precondition(monitors.add(.app(bundleIdentifier: "com.microsoft.VSCodeInsiders", name: "Insiders")) == .alreadyEnabled)
        precondition(browserSource("http://localhost:5173/") == customPort)
        precondition(browserSource("https://example.net/") == chrome)
        monitors.setEnabled(false, for: customPort)
        precondition(browserSource("http://localhost:5173/") == chrome)
        precondition(monitors.add(customPort) == .enabled)
        precondition(browserSource("http://localhost:5173/") == customPort)
        monitors.setEnabled(false, for: chrome)
        let savedRules = try JSONEncoder().encode(monitors)
        let restored = try JSONDecoder().decode(MonitoringRules.self, from: savedRules)
        precondition(restored == monitors && !restored.isEnabled(chrome))
        monitors.setEnabled(false, for: .port(3080))
        monitors.setEnabled(false, for: .port(3081))
        monitors.setEnabled(false, for: customPort)
        precondition(!monitors.hasEnabledPorts)
        precondition(monitors.add(.port(443)) == .added)
        precondition(browserSource("https://example.net/") == .port(443))
        history.add(chrome, from: midnight, to: midnight.addingTimeInterval(4), calendar: calendar)
        history.add(customPort, from: midnight, to: midnight.addingTimeInterval(9), calendar: calendar)
        precondition(history.seconds(chrome, on: today) == 4)
        precondition(history.seconds(customPort, on: today) == 9)
        precondition(history.total(on: today) == 23)

        let firefox = NSAppleEventDescriptor(bundleIdentifier: "org.mozilla.firefox")
        let chromeEvent = Browser.chrome.activeTabEvent(target: firefox)!
        let safariEvent = Browser.safari.activeTabEvent(target: firefox)!
        let direct = AEKeyword(keyDirectObject)
        let selection = AEKeyword(keyAEKeyData)
        let enclosing = AEKeyword(keyAEContainer)
        let chromeURL = chromeEvent.paramDescriptor(forKeyword: direct)!
        let safariURL = safariEvent.paramDescriptor(forKeyword: direct)!
        precondition(chromeURL.descriptorType == DescType(typeObjectSpecifier))
        precondition(chromeURL.forKeyword(selection)?.typeCodeValue == 0x55524c20) // URL
        precondition(chromeURL.forKeyword(enclosing)?.forKeyword(selection)?.typeCodeValue == 0x61635461) // acTa
        precondition(safariURL.forKeyword(selection)?.typeCodeValue == 0x7055524c) // pURL
        precondition(safariURL.forKeyword(enclosing)?.forKeyword(selection)?.typeCodeValue == 0x63546162) // cTab
        print("Usage, history compatibility, custom monitors, idle cutoff, and browser event checks passed.")
    }
}
