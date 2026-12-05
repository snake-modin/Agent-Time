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
        history.add(.port3081, from: midnight, to: midnight.addingTimeInterval(7), calendar: calendar)
        precondition(history.total(on: yesterday) == 2)
        precondition(history.seconds(.codex, on: today) == 3)
        precondition(history.seconds(.port3081, on: today) == 7)
        precondition(history.total(on: today) == 10)
        precondition(history.firstDay(through: today, calendar: calendar) == yesterday)
        let tomorrow = today.offset(1, calendar: calendar)
        let nextWeek = today.offset(7, calendar: calendar)
        precondition(history.total(on: tomorrow) == 0)
        precondition(history.firstDay(through: nextWeek, calendar: calendar) == yesterday)
        precondition(UsageHistory().firstDay(through: today, calendar: calendar) == today)
        let roundTrip = try JSONDecoder().decode(UsageHistory.self, from: JSONEncoder().encode(history))
        precondition(roundTrip.total(on: today) == 10)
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
        precondition(UsageSource.application("com.openai.codex") == .codex)
        precondition(UsageSource.application("com.microsoft.VSCode") == .vscode)
        precondition(UsageSource.application("com.google.antigravity") == .antigravity)
        precondition(UsageSource.browserURL("http://127.0.0.1:3080/codex") == .port3080)
        precondition(UsageSource.browserURL("http://[::1]:3081") == .port3081)
        precondition(UsageSource.browserURL("https://dev.example.net:3081/path") == .port3081)
        precondition(UsageSource.browserURL("https://example.net/localhost:3080") == nil)
        precondition(UsageSource.browserURL("https://localhost:3082/?port=3080") == nil)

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
        print("Usage, midnight rollover, idle cutoff, history encoding, and browser event checks passed.")
    }
}
