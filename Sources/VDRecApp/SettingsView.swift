import AppKit
import SwiftUI
import VDRecKit

struct SettingsView: View {
    @EnvironmentObject var m: AppModel
    @Environment(\.openWindow) private var openWindow
    @State private var agentNote: String?

    var body: some View {
        Form {
            Section(L("录制", "Recording")) {
                LabeledContent(L("保存到", "Save to")) {
                    HStack {
                        Text((m.outputDir as NSString).abbreviatingWithTildeInPath)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .foregroundStyle(.secondary)
                        Button(L("更改…", "Change…")) { chooseFolder() }
                    }
                }
                Picker(L("画面大小", "Size"), selection: $m.size) {
                    ForEach(AppModel.sizes, id: \.self) { Text(sizeLabel($0)).tag($0) }
                }
                Picker(L("帧率", "Frame rate"), selection: $m.fps) {
                    Text("30").tag(30)
                    Text("60").tag(60)
                }
                .pickerStyle(.segmented)
                Picker(L("视频像素", "Video pixels"), selection: $m.scale) {
                    Text(L("2 倍（清晰）", "2× (sharp)")).tag(2)
                    Text(L("1 倍（文件小）", "1× (smaller file)")).tag(1)
                }
                .pickerStyle(.segmented)
                Picker(L("编码", "Codec"), selection: $m.hevc) {
                    Text("H.264").tag(false)
                    Text(L("HEVC（文件小）", "HEVC (smaller file)")).tag(true)
                }
                .pickerStyle(.segmented)
                Toggle(L("录入系统鼠标指针", "Record the system pointer"), isOn: $m.cursor)
                Toggle(L("录入应用的声音", "Record the app's sound"), isOn: $m.audio)
            }

            Section {
                LabeledContent(L("命令行", "Command line")) { status(m.cliInstalled ? .installed : .missing, "~/.local/bin/vdrec") }
                ForEach(Installer.targets) { t in
                    LabeledContent(t.name) { status(m.skillStates[t.id] ?? .noAgent, t.label) }
                }
                HStack {
                    Button(allInstalled ? L("重新安装", "Reinstall") : L("安装", "Install")) { install() }
                    Button(L("复制说明", "Copy Instructions")) { copySkill() }
                }
                if let agentNote { Text(agentNote).font(.caption).foregroundStyle(.secondary) }
            } header: {
                Text(L("给 AI agent 用", "For AI agents"))
            } footer: {
                Text(L("装好后，打勾的 agent 能用 vdrec 命令自己录屏。VDRec 更新时说明会跟着更新。",
                       "Once installed, the checked agents can record on their own with the vdrec command. The instructions are refreshed when VDRec updates."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section(L("权限", "Permissions")) {
                permission(L("屏幕录制", "Screen Recording"), m.screenOK) { m.requestScreen() }
                permission(L("辅助功能", "Accessibility"), m.axOK) { m.requestAccessibility() }
            }

            Section(L("更新", "Updates")) {
                LabeledContent(L("版本", "Version")) {
                    HStack {
                        Text(AppUpdater.version).foregroundStyle(.secondary)
                        Button(L("更新记录…", "Release Notes…")) { showChangelog(update: false) }
                        if AppUpdater.enabled {
                            Button(L("检查更新…", "Check for Updates…")) { AppUpdater.shared.checkForUpdates() }
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        // 窗口贴合内容的高度；屏幕矮、放不下时封顶，表单在里面滚动（标题栏留 40 点）
        .frame(maxHeight: (NSScreen.main?.visibleFrame.height ?? 800) - 40)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear {
            m.refreshPermissions()
            m.refreshAgentStatus()
            AppUpdater.shared.personHere()
            if ChangelogModel.shared.pending != nil { showChangelog(update: true) }
        }
    }

    func showChangelog(update: Bool) {
        if update { ChangelogModel.shared.showUpdate() } else { ChangelogModel.shared.showAll() }
        NSApp.activate()
        openWindow(id: "changelog")
    }

    func sizeLabel(_ s: String) -> String {
        let x = { (v: String) in v.replacingOccurrences(of: "x", with: " × ") }
        guard s == "laptop" else { return x(s) }
        return AppModel.laptopSize.map { L("笔记本屏幕（\(x($0))）", "Laptop screen (\(x($0)))") }
            ?? L("笔记本屏幕（这台没有，用 1920 × 1080）", "Laptop screen (none on this Mac: 1920 × 1080)")
    }

    var allInstalled: Bool { m.cliInstalled && !m.skillStates.values.contains(.missing) }

    @ViewBuilder
    func status(_ s: Installer.State, _ path: String) -> some View {
        switch s {
        case .installed:
            HStack(spacing: 6) {
                Text(path).foregroundStyle(.secondary)
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityLabel(L("已安装", "Installed"))
            }
        case .missing: Text(L("未安装", "Not installed")).foregroundStyle(.secondary)
        case .noAgent: Text(L("没检测到", "Not found")).foregroundStyle(.tertiary)
        }
    }

    func permission(_ name: String, _ ok: Bool, _ action: @escaping () -> Void) -> some View {
        LabeledContent(name) {
            if ok {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityLabel(L("已授权", "Granted"))
            } else {
                Button(L("授权", "Grant"), action: action)
            }
        }
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = URL(fileURLWithPath: m.outputDir)
        if panel.runModal() == .OK, let url = panel.url { m.outputDir = url.path }
    }

    func install() {
        do {
            try Installer.install()
            agentNote = nil
        } catch {
            agentNote = error.localizedDescription
        }
        m.refreshAgentStatus()
    }

    func copySkill() {
        guard let text = Installer.skillText() else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        agentNote = L("已复制，可以贴给别的 agent", "Copied. Paste it to any other agent.")
    }
}
