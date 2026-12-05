import AppKit
import CoreServices

enum Browser: String {
    case chrome = "com.google.Chrome"
    case edge = "com.microsoft.edgemac"
    case safari = "com.apple.Safari"
    case brave = "com.brave.Browser"

    var name: String {
        switch self {
        case .chrome: return "Chrome"
        case .edge: return "Edge"
        case .safari: return "Safari"
        case .brave: return "Brave"
        }
    }

    enum Reading {
        case tab(Int?)
        case permissionRequired
        case unavailable
    }

    func readActiveTab(processID: pid_t, requestPermission: Bool) -> Reading {
        let target = NSAppleEventDescriptor(processIdentifier: processID)
        guard let targetAddress = target.aeDesc else { return .unavailable }
        let eventClass = AEEventClass(kAECoreSuite)
        let eventID = AEEventID(kAEGetData)
        let permission = AEDeterminePermissionToAutomateTarget(
            targetAddress, eventClass, eventID, requestPermission
        )
        switch permission {
        case noErr: break
        case OSStatus(errAEEventNotPermitted), OSStatus(errAEEventWouldRequireUserConsent): return .permissionRequired
        default: return .unavailable
        }
        guard let event = activeTabEvent(target: target) else { return .unavailable }
        let options: NSAppleEventDescriptor.SendOptions = [
            .waitForReply, .neverInteract,
            .init(rawValue: UInt(kAEDoNotPromptForUserConsent))
        ]
        do {
            let reply = try event.sendEvent(options: options, timeout: 1.5)
            let error = reply.paramDescriptor(forKeyword: AEKeyword(keyErrorNumber))?.int32Value ?? 0
            if error == errAEEventNotPermitted { return .permissionRequired }
            let url = reply.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))?.stringValue
            return .tab(url.flatMap(UsageSource.browserPort))
        } catch {
            return (error as NSError).code == Int(errAEEventNotPermitted) ? .permissionRequired : .unavailable
        }
    }

    func activeTabEvent(target: NSAppleEventDescriptor) -> NSAppleEventDescriptor? {
        guard let window = Self.object("cwin", in: .null(), form: DescType(formAbsolutePosition),
                                       key: NSAppleEventDescriptor(int32: 1)),
              let tab = Self.property(self == .safari ? "cTab" : "acTa", in: window),
              let url = Self.property(self == .safari ? "pURL" : "URL ", in: tab) else { return nil }
        let event = NSAppleEventDescriptor(
            eventClass: AEEventClass(kAECoreSuite), eventID: AEEventID(kAEGetData),
            targetDescriptor: target, returnID: AEReturnID(kAutoGenerateReturnID),
            transactionID: AETransactionID(kAnyTransactionID)
        )
        event.setParam(url, forKeyword: AEKeyword(keyDirectObject))
        return event
    }

    private static func property(_ code: String, in container: NSAppleEventDescriptor) -> NSAppleEventDescriptor? {
        object("prop", in: container, form: DescType(formPropertyID),
               key: NSAppleEventDescriptor(typeCode: fourCC(code)))
    }

    private static func object(
        _ className: String, in container: NSAppleEventDescriptor,
        form: DescType, key: NSAppleEventDescriptor
    ) -> NSAppleEventDescriptor? {
        guard var containerDescriptor = container.aeDesc?.pointee,
              var keyDescriptor = key.aeDesc?.pointee else { return nil }
        var descriptor = AEDesc()
        let result = CreateObjSpecifier(
            fourCC(className), &containerDescriptor, form, &keyDescriptor, false, &descriptor
        )
        guard result == noErr else { return nil }
        return NSAppleEventDescriptor(aeDescNoCopy: &descriptor)
    }

    private static func fourCC(_ text: String) -> DescType {
        text.utf8.reduce(0) { ($0 << 8) | DescType($1) }
    }
}

@MainActor
final class ActivityTracker: ObservableObject {
    static let idleLimit: TimeInterval = 60

    @Published private(set) var history: UsageHistory
    @Published private(set) var today = UsageDay(Date(), calendar: UsageDay.calendar)
    @Published private(set) var status: Status = .waiting
    @Published private(set) var storageAvailable = true
    @Published private(set) var monitoring: MonitoringRules

    enum Status: Equatable {
        case active(UsageSource)
        case waiting
        case idle
        case permissionRequired(Browser)

        var isTracking: Bool {
            if case .active = self { return true }
            return false
        }

        var label: String {
            switch self {
            case .active(let source): return source.name
            case .waiting: return "等待使用"
            case .idle: return "已暂停计时"
            case .permissionRequired(let browser): return "\(browser.name) 待授权"
            }
        }
    }

    private let file: URL
    private let preferences: UserDefaults
    private static let monitoringKey = "monitoringRules"
    private let browserQueue = DispatchQueue(label: "local.ai-timer.browser")
    private var previous: ActivitySample?
    private var timer: Timer?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var distributedObservers: [NSObjectProtocol] = []
    private var suspended: Set<String> = []
    private var frontProcess: pid_t?
    private var frontGeneration = 0
    private var browserRequestInFlight = false
    private var browserReading: Browser.Reading = .unavailable
    private var browserReadTime: TimeInterval = -.infinity
    private var browserRequestTime: TimeInterval = -.infinity
    private var promptedBrowsers: Set<Browser> = []
    private var lastSavedTime: TimeInterval = 0
    private var unsaved = false

    init(preferences: UserDefaults = .standard) {
        self.preferences = preferences
        monitoring = preferences.data(forKey: Self.monitoringKey)
            .flatMap { try? JSONDecoder().decode(MonitoringRules.self, from: $0) } ?? MonitoringRules()
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        file = support.appendingPathComponent("AI Usage Timer/history.json", isDirectory: false)
        do {
            history = try JSONDecoder().decode(UsageHistory.self, from: Data(contentsOf: file))
        } catch {
            history = UsageHistory()
            if (error as NSError).code != NSFileReadNoSuchFileError {
                storageAvailable = false
            }
        }
    }

    func addMonitor(_ source: UsageSource) -> MonitoringRules.Addition {
        var updated = monitoring
        let result = updated.add(source)
        updateMonitoring(updated)
        return result
    }

    func setMonitorEnabled(_ enabled: Bool, for source: UsageSource) {
        var updated = monitoring
        updated.setEnabled(enabled, for: source)
        updateMonitoring(updated)
    }

    private func updateMonitoring(_ updated: MonitoringRules) {
        guard updated != monitoring else { return }
        if let data = try? JSONEncoder().encode(updated) {
            preferences.set(data, forKey: Self.monitoringKey)
        }
        monitoring = updated
        if timer != nil { sample() }
    }

    func start() {
        let workspace = NSWorkspace.shared.notificationCenter
        observe(workspace, NSWorkspace.didActivateApplicationNotification) { $0.sample() }
        observe(workspace, NSWorkspace.willSleepNotification) { $0.suspend("sleep") }
        observe(workspace, NSWorkspace.didWakeNotification) { $0.resume("sleep") }
        observe(workspace, NSWorkspace.screensDidSleepNotification) { $0.suspend("display") }
        observe(workspace, NSWorkspace.screensDidWakeNotification) { $0.resume("display") }
        observe(workspace, NSWorkspace.sessionDidResignActiveNotification) { $0.suspend("session") }
        observe(workspace, NSWorkspace.sessionDidBecomeActiveNotification) { $0.resume("session") }
        let distributed = DistributedNotificationCenter.default()
        distributedObservers = [
            distributed.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) {
                [weak self] _ in MainActor.assumeIsolated { self?.suspend("lock") }
            },
            distributed.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) {
                [weak self] _ in MainActor.assumeIsolated { self?.resume("lock") }
            }
        ]
        let ticker = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.sample() }
        }
        ticker.tolerance = 0.08
        RunLoop.main.add(ticker, forMode: .common)
        timer = ticker
        sample()
    }

    func stop() {
        sample(requestBrowser: false)
        save()
        timer?.invalidate()
        for (center, token) in observers { center.removeObserver(token) }
        for token in distributedObservers { DistributedNotificationCenter.default().removeObserver(token) }
    }

    private func observe(
        _ center: NotificationCenter, _ name: Notification.Name,
        action: @escaping (ActivityTracker) -> Void
    ) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                if let self { action(self) }
            }
        }
        observers.append((center, token))
    }

    private func suspend(_ reason: String) {
        if suspended.isEmpty { sample(requestBrowser: false) }
        suspended.insert(reason)
        previous = nil
        save()
        if status != .idle { status = .idle }
    }

    private func resume(_ reason: String) {
        suspended.remove(reason)
        if suspended.isEmpty { sample() }
    }

    private func sample(requestBrowser: Bool = true) {
        let wallTime = Date()
        let calendar = UsageDay.calendar
        let newDay = UsageDay(wallTime, calendar: calendar)
        if newDay != today { today = newDay }
        guard suspended.isEmpty else { return }

        let uptime = ProcessInfo.processInfo.systemUptime
        let application = NSWorkspace.shared.frontmostApplication
        let identifier = application?.bundleIdentifier ?? ""
        let pid = application?.processIdentifier
        if pid != frontProcess {
            frontProcess = pid
            frontGeneration += 1
            browserReading = .unavailable
            browserReadTime = -.infinity
            browserRequestTime = -.infinity
        }
        let idle = Self.idleTime()
        let browser = monitoring.hasEnabledPorts ? Browser(rawValue: identifier) : nil
        if requestBrowser, idle < Self.idleLimit, let browser, let pid {
            pollBrowser(browser, processID: pid, uptime: uptime)
        }

        var browserPort: Int?
        if browser != nil, uptime - browserReadTime < 2.5, case .tab(let port) = browserReading {
            browserPort = port
        }
        let source = monitoring.source(forApplication: identifier, browserPort: browserPort)
        let current = ActivitySample(wallTime: wallTime, uptime: uptime, idleTime: idle, source: source)
        if let recorded = previous?.usage(until: current, idleLimit: Self.idleLimit) {
            history.add(recorded.0, from: recorded.1, to: recorded.2, calendar: calendar)
            unsaved = true
        }
        if uptime - lastSavedTime >= 3 || previous?.source != source {
            save()
        }
        previous = current

        let newStatus: Status
        if idle >= Self.idleLimit {
            newStatus = .idle
        } else if let source {
            newStatus = .active(source)
        } else if let browser, case .permissionRequired = browserReading {
            newStatus = .permissionRequired(browser)
        } else {
            newStatus = .waiting
        }
        if status != newStatus { status = newStatus }
    }

    private func pollBrowser(_ browser: Browser, processID: pid_t, uptime: TimeInterval) {
        let interval: TimeInterval
        if case .permissionRequired = browserReading { interval = 6 } else { interval = 0.9 }
        guard !browserRequestInFlight, uptime - browserRequestTime >= interval else { return }
        let generation = frontGeneration
        browserRequestTime = uptime
        browserRequestInFlight = true
        let firstRequest = promptedBrowsers.insert(browser).inserted
        browserQueue.async { [weak self] in
            let reading = browser.readActiveTab(processID: processID, requestPermission: firstRequest)
            DispatchQueue.main.async {
                guard let self else { return }
                self.browserRequestInFlight = false
                guard self.frontGeneration == generation,
                      NSWorkspace.shared.frontmostApplication?.processIdentifier == processID else { return }
                self.browserReading = reading
                self.browserReadTime = ProcessInfo.processInfo.systemUptime
                self.sample(requestBrowser: false)
            }
        }
    }

    private func save() {
        guard unsaved else { return }
        lastSavedTime = ProcessInfo.processInfo.systemUptime
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(history).write(to: file, options: .atomic)
            unsaved = false
            if !storageAvailable { storageAvailable = true }
        } catch {
            if storageAvailable { storageAvailable = false }
        }
    }

    private static func idleTime() -> TimeInterval {
        let events: [CGEventType] = [
            .keyDown, .flagsChanged, .mouseMoved, .scrollWheel,
            .leftMouseDown, .rightMouseDown, .otherMouseDown,
            .leftMouseDragged, .rightMouseDragged, .otherMouseDragged
        ]
        return events.map {
            CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: $0)
        }.min() ?? 0
    }
}
