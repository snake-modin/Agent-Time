import AppKit
import SwiftUI

@MainActor
final class PanelState: ObservableObject {
    @Published var expanded = false
    @Published var selectedDayKey: String?
    @Published var showsDates = false
    @Published var pinned: Bool

    init() {
        pinned = UserDefaults.standard.object(forKey: "pinned") as? Bool ?? true
    }
}

private extension Color {
    static let panelTop = Color(red: 0.115, green: 0.139, blue: 0.182)
    static let panelBottom = Color(red: 0.070, green: 0.086, blue: 0.118)
    static let panelText = Color(red: 0.93, green: 0.955, blue: 0.988)
    static let panelMuted = Color(red: 0.64, green: 0.69, blue: 0.77)
    static let mint = Color(red: 0.49, green: 0.90, blue: 0.79)
    static let panelLine = Color.white.opacity(0.095)
    static let readoutCyan = Color(red: 0.65, green: 1, blue: 0.95)
    static let readoutViolet = Color(red: 0.87, green: 0.71, blue: 1)
}

extension UsageSource {
    var symbol: String {
        switch self {
        case .codex: return "terminal"
        case .vscode: return "chevron.left.forwardslash.chevron.right"
        case .antigravity: return "sparkles"
        case .app: return "app"
        case .port: return "network"
        }
    }
}

private extension UsageSource {
    var tint: Color {
        switch self {
        case .codex: return .mint
        case .vscode: return Color(red: 0.50, green: 0.74, blue: 1)
        case .antigravity: return Color(red: 0.78, green: 0.68, blue: 1)
        case .port(3080): return Color(red: 1, green: 0.77, blue: 0.50)
        case .port(3081): return Color(red: 1, green: 0.65, blue: 0.75)
        case .app: return Color(red: 0.83, green: 0.75, blue: 1)
        case .port: return Color(red: 0.53, green: 0.84, blue: 0.91)
        }
    }
}

struct TimerPanelView: View {
    static let detailsSize = CGSize(width: 312, height: 363)

    static func compactSize(for seconds: Int) -> CGSize {
        CGSize(width: seconds < 3600 ? 90 : 136, height: 36)
    }

    @ObservedObject var tracker: ActivityTracker
    @ObservedObject var state: PanelState
    let toggleDetails: () -> Void
    let togglePin: () -> Void
    let openAutomationSettings: () -> Void
    let openMonitoringSettings: () -> Void
    let onCompactHover: (Bool) -> Void

    private var calendar: Calendar { UsageDay.calendar }

    private var selectedDay: UsageDay {
        state.selectedDayKey.flatMap { UsageDay(key: $0, calendar: calendar) } ?? tracker.today
    }

    private var firstAvailableDay: UsageDay {
        tracker.history.firstDay(through: tracker.today, calendar: calendar)
    }

    var body: some View {
        Group {
            if state.expanded {
                details
                    .background {
                        RoundedRectangle(cornerRadius: 20).fill(
                            LinearGradient(colors: [.panelTop, .panelBottom],
                                           startPoint: .topLeading, endPoint: .bottomTrailing)
                        )
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: 20)
                            .strokeBorder(.white.opacity(0.13), lineWidth: 1)
                            .allowsHitTesting(false)
                    }
            } else {
                compact
            }
        }
        .foregroundStyle(Color.panelText)
        .preferredColorScheme(.dark)
    }

    private var compact: some View {
        let seconds = tracker.history.total(on: tracker.today)
        let duration = formattedDuration(seconds)
        let size = Self.compactSize(for: seconds)
        return HStack(spacing: 0) {
            Text(duration.dropLast(2))
                .foregroundStyle(Color.readoutCyan)
                .shadow(color: .readoutCyan.opacity(0.45), radius: 5)
            Text(duration.suffix(2))
                .foregroundStyle(Color.readoutViolet)
                .shadow(color: .readoutViolet.opacity(0.48), radius: 5)
        }
        .font(.system(size: 23, weight: .semibold, design: .monospaced))
        .tracking(-0.7)
        .padding(.bottom, 1)
        .frame(width: size.width, height: size.height)
        .background {
            CutCornerShape().fill(LinearGradient(
                colors: [Color(red: 0.037, green: 0.094, blue: 0.11), Color(red: 0.08, green: 0.045, blue: 0.13)],
                startPoint: .leading, endPoint: .trailing
            ))
        }
        .overlay {
            CutCornerShape()
                .stroke(LinearGradient(colors: [.readoutCyan.opacity(0.62), .readoutViolet.opacity(0.65)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
                .padding(0.5)
                .allowsHitTesting(false)
        }
        .overlay {
            WindowDragArea(onClick: toggleDetails, onHover: onCompactHover)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("今日累计 \(duration)，查看每日明细")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { toggleDetails() }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                if state.showsDates {
                    iconButton("chevron.left", label: "返回明细") { state.showsDates = false }
                }
                Text(state.showsDates ? "全部日期" : "AI 使用时间")
                    .font(.system(size: 13, weight: .semibold))
                    .layoutPriority(1)
                WindowDragArea()
                    .frame(maxWidth: .infinity)
                    .frame(height: 25)
                    .accessibilityHidden(true)
                iconButton("gearshape", label: "监测设置", action: openMonitoringSettings)
                iconButton(state.pinned ? "pin.fill" : "pin", label: state.pinned ? "取消置顶" : "置顶",
                           tint: state.pinned ? .mint : .panelMuted, action: togglePin)
                iconButton("chevron.up", label: "收起", action: toggleDetails)
            }
            .padding(.bottom, 14)

            if state.showsDates { dateList } else { dailyDetails }
        }
        .padding(15)
        .frame(width: Self.detailsSize.width, height: Self.detailsSize.height)
    }

    private var dailyDetails: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                dateButton
                Spacer(minLength: 0)
                iconButton("chevron.left", label: "前一天") {
                    select(selectedDay.offset(-1, calendar: calendar))
                }
                .disabled(selectedDay.start <= firstAvailableDay.start)
                iconButton("chevron.right", label: "后一天") {
                    select(selectedDay.offset(1, calendar: calendar))
                }
                .disabled(selectedDay.start >= tracker.today.start)
            }
            .padding(.bottom, 4)

            Text(formattedDuration(tracker.history.total(on: selectedDay)))
                .font(.system(size: 41, weight: .semibold, design: .monospaced))
                .tracking(-1.6)
                .accessibilityLabel("累计 \(formattedDuration(tracker.history.total(on: selectedDay)))")
                .padding(.bottom, 12)

            Rectangle().fill(Color.panelLine).frame(height: 1)
                .padding(.bottom, 7)

            ScrollView {
                LazyVStack(spacing: 1) {
                    ForEach(tracker.monitoring.sources) { source in
                        sourceRow(source)
                    }
                }
            }

            Spacer().frame(height: 8)
            footer
        }
    }

    private var dateButton: some View {
        Button {
            state.showsDates = true
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "calendar")
                    .foregroundStyle(Color.mint)
                Text(dayLabel(selectedDay))
                Image(systemName: "chevron.down")
                    .font(.system(size: 7, weight: .bold))
                    .foregroundStyle(Color.panelMuted)
            }
            .font(.system(size: 11, weight: .semibold))
            .padding(.horizontal, 8)
            .frame(height: 26)
            .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 7))
        }
        .buttonStyle(.plain)
        .help("查看全部日期")
    }

    private var dateList: some View {
        let dayCount = calendar.dateComponents([.day], from: firstAvailableDay.start, to: tracker.today.start).day ?? 0
        return ScrollView {
            LazyVStack(spacing: 5) {
                ForEach(0...max(0, dayCount), id: \.self) { offset in
                    let day = tracker.today.offset(-offset, calendar: calendar)
                    dateRow(day)
                }
            }
        }
    }

    private func dateRow(_ day: UsageDay) -> some View {
        let selected = day == selectedDay
        return Button {
            select(day)
            state.showsDates = false
        } label: {
            HStack(spacing: 8) {
                Text(dayLabel(day, includeYear: true))
                    .font(.system(size: 11, weight: selected ? .semibold : .medium))
                    .lineLimit(1)
                Spacer(minLength: 2)
                Text(formattedDuration(tracker.history.total(on: day)))
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(selected ? Color.readoutCyan : Color.panelMuted)
                Image(systemName: "chevron.right")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(Color.panelMuted)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 9)
            .frame(height: 33)
            .background(selected ? Color.mint.opacity(0.11) : Color.white.opacity(0.045),
                        in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func sourceRow(_ source: UsageSource) -> some View {
        let seconds = tracker.history.seconds(source, on: selectedDay)
        let live = selectedDay == tracker.today && tracker.status == .active(source)
        return HStack(spacing: 9) {
            Image(systemName: source.symbol)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(source.tint)
                .frame(width: 24, height: 23)
                .background(source.tint.opacity(0.11), in: RoundedRectangle(cornerRadius: 6))
            Text(source.name)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
            if live {
                Circle().fill(source.tint).frame(width: 4, height: 4)
                    .accessibilityLabel("正在计时")
            }
            Spacer()
            Text(formattedDuration(seconds))
                .font(.system(size: 13, weight: .medium, design: .monospaced))
                .foregroundStyle(seconds == 0 ? Color.panelMuted : Color.panelText)
        }
        .frame(height: 30)
        .accessibilityElement(children: .combine)
    }

    private var footer: some View {
        HStack(spacing: 5) {
            if !tracker.storageAvailable {
                Image(systemName: "exclamationmark.circle")
                Text("历史存储异常")
            } else {
                statusDot
                Text(tracker.status.label)
            }
            Spacer()
            if case .permissionRequired = tracker.status {
                Button("打开自动化设置", action: openAutomationSettings)
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.mint)
            } else {
                Text("闲置 1 分钟后暂停")
            }
        }
        .font(.system(size: 10, weight: .medium))
        .foregroundStyle(Color.panelMuted)
        .lineLimit(1)
    }

    private var statusDot: some View {
        let color: Color
        switch tracker.status {
        case .active(let source): color = source.tint
        case .permissionRequired: color = .orange
        case .waiting, .idle: color = .panelMuted.opacity(0.75)
        }
        return Circle().fill(color).frame(width: 5, height: 5)
            .accessibilityHidden(true)
    }

    private func iconButton(_ symbol: String, label: String, tint: Color = .panelMuted,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 25, height: 25)
                .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(DisabledOpacity())
        .accessibilityLabel(label)
        .help(label)
    }

    private func select(_ day: UsageDay) {
        state.selectedDayKey = day == tracker.today ? nil : day.key
    }

    private func dayLabel(_ day: UsageDay, includeYear: Bool = false) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = includeYear || !calendar.isDate(day.start, equalTo: tracker.today.start, toGranularity: .year)
            ? "yyyy年M月d日 EEE" : "M月d日 EEE"
        let formatted = formatter.string(from: day.start)
        return day == tracker.today ? "今日 · \(formatted)" : formatted
    }
}

private struct CutCornerShape: Shape {
    func path(in rect: CGRect) -> Path {
        let bevel: CGFloat = 7
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + bevel, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - bevel))
        path.addLine(to: CGPoint(x: rect.maxX - bevel, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + bevel))
        path.closeSubpath()
        return path
    }
}

private struct DisabledOpacity: ViewModifier {
    @Environment(\.isEnabled) var isEnabled

    func body(content: Content) -> some View {
        content.opacity(isEnabled ? 1 : 0.35)
    }
}

private struct WindowDragArea: NSViewRepresentable {
    var onClick: (() -> Void)? = nil
    var onHover: ((Bool) -> Void)? = nil

    final class DragView: NSView {
        var onClick: (() -> Void)?
        var onHover: ((Bool) -> Void)?
        private var hoverArea: NSTrackingArea?
        private var mouseStart: NSPoint?
        private var windowStart: NSPoint = .zero
        private var moved = false

        override var mouseDownCanMoveWindow: Bool { false }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let hoverArea {
                removeTrackingArea(hoverArea)
                self.hoverArea = nil
            }
            guard onHover != nil else { return }
            let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                      owner: self, userInfo: nil)
            addTrackingArea(area)
            hoverArea = area
        }

        override func mouseEntered(with event: NSEvent) {
            onHover?(true)
        }

        override func mouseExited(with event: NSEvent) {
            if mouseStart == nil { onHover?(false) }
        }

        override func mouseDown(with event: NSEvent) {
            guard let window else { return }
            guard onClick != nil else {
                window.performDrag(with: event)
                return
            }
            mouseStart = window.convertPoint(toScreen: event.locationInWindow)
            windowStart = window.frame.origin
            moved = false
            onHover?(true)
        }

        override func mouseDragged(with event: NSEvent) {
            guard let mouseStart, let window else { return }
            let mouse = window.convertPoint(toScreen: event.locationInWindow)
            let dx = mouse.x - mouseStart.x
            let dy = mouse.y - mouseStart.y
            guard moved || hypot(dx, dy) >= 3 else { return }
            moved = true
            window.setFrameOrigin(NSPoint(x: windowStart.x + dx, y: windowStart.y + dy))
        }

        override func mouseUp(with event: NSEvent) {
            guard mouseStart != nil else { return }
            mouseStart = nil
            let inside = bounds.contains(convert(event.locationInWindow, from: nil))
            onHover?(inside)
            if !moved && inside {
                onClick?()
            }
        }
    }

    func makeNSView(context: Context) -> DragView {
        let view = DragView()
        view.onClick = onClick
        view.onHover = onHover
        return view
    }

    func updateNSView(_ view: DragView, context: Context) {
        view.onClick = onClick
        view.onHover = onHover
    }
}
