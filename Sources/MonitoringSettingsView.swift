import AppKit
import SwiftUI
import UniformTypeIdentifiers

// The SwiftUI property wrapper also builds with the standalone Command Line Tools.
private typealias SettingsState<Value> = State<Value>
private let settingsAccent = Color(red: 0.49, green: 0.90, blue: 0.79)

struct MonitoringSettingsView: View {
    @ObservedObject var tracker: ActivityTracker
    @SettingsState private var portInput = ""
    @SettingsState private var feedback: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Button(action: chooseApplication) {
                    Label("添加应用…", systemImage: "plus")
                }
                Spacer()
                TextField("端口号", text: $portInput)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 90)
                    .accessibilityLabel("端口号")
                    .onSubmit(addPort)
                Button("添加端口", action: addPort)
                    .disabled(portInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .buttonStyle(SettingsButtonStyle())

            if let feedback {
                Text(feedback)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.updatesFrequently)
            }

            Divider()

            ScrollView {
                LazyVStack(spacing: 3) {
                    ForEach(tracker.monitoring.sources) { source in
                        HStack(spacing: 8) {
                            Label(source.name, systemImage: source.symbol)
                                .font(.system(size: 12, weight: .medium))
                                .lineLimit(1)
                                .accessibilityHidden(true)
                            Spacer()
                            Toggle(source.name, isOn: Binding(
                                get: { tracker.monitoring.isEnabled(source) },
                                set: { tracker.setMonitorEnabled($0, for: source) }
                            ))
                            .labelsHidden()
                            .toggleStyle(.switch)
                        }
                        .padding(.horizontal, 9)
                        .frame(height: 31)
                        .background(.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 6))
                    }
                }
            }

            Text("端口按 Chrome、Edge、Safari 或 Brave 的前台标签页识别。")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(minWidth: 410, minHeight: 310)
        .background(Color(red: 0.09, green: 0.11, blue: 0.15))
        .tint(settingsAccent)
        .preferredColorScheme(.dark)
    }

    private func chooseApplication() {
        let picker = NSOpenPanel()
        picker.title = "选择要监测的应用"
        picker.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        picker.allowedContentTypes = [.applicationBundle]
        picker.canChooseFiles = true
        picker.canChooseDirectories = false
        picker.allowsMultipleSelection = false
        let selection: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK, let url = picker.url else { return }
            addApplication(at: url)
        }
        if let window = NSApp.keyWindow {
            picker.beginSheetModal(for: window, completionHandler: selection)
        } else {
            picker.begin(completionHandler: selection)
        }
    }

    private func addApplication(at url: URL) {
        guard let bundle = Bundle(url: url), let identifier = bundle.bundleIdentifier,
              !identifier.isEmpty, identifier != Bundle.main.bundleIdentifier else {
            feedback = "请选择一个可识别的其他 macOS 应用。"
            return
        }
        let name = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? url.deletingPathExtension().lastPathComponent
        add(.app(bundleIdentifier: identifier, name: name))
    }

    private func addPort() {
        guard let number = UsageSource.portNumber(from: portInput) else {
            feedback = "请输入 1–65535 之间的整数端口号。"
            return
        }
        add(.port(number))
        portInput = ""
    }

    private func add(_ source: UsageSource) {
        switch tracker.addMonitor(source) {
        case .added: feedback = "已添加 \(source.name)"
        case .enabled: feedback = "已重新启用 \(source.name)"
        case .alreadyEnabled: feedback = "该项目已在监测列表中。"
        }
    }
}

private struct SettingsButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, 10)
            .frame(height: 29)
            .foregroundStyle(settingsAccent)
            .background(settingsAccent.opacity(configuration.isPressed ? 0.22 : 0.12),
                        in: RoundedRectangle(cornerRadius: 7))
            .opacity(isEnabled ? 1 : 0.45)
    }
}
