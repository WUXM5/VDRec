import AppKit
import SwiftUI
import VDRecKit

struct SettingsView: View {
    @EnvironmentObject var m: AppModel
    @Environment(\.openWindow) private var openWindow
    @State private var agentNote: String?

    var body: some View {
        Form {
            Section("录制") {
                LabeledContent("保存到") {
                    HStack {
                        Text((m.outputDir as NSString).abbreviatingWithTildeInPath)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .foregroundStyle(.secondary)
                        Button("更改…") { chooseFolder() }
                    }
                }
                Picker("画面大小", selection: $m.size) {
                    ForEach(AppModel.sizes, id: \.self) { Text(sizeLabel($0)).tag($0) }
                }
                Picker("帧率", selection: $m.fps) {
                    Text("30").tag(30)
                    Text("60").tag(60)
                }
                .pickerStyle(.segmented)
                Toggle("录入系统鼠标指针", isOn: $m.cursor)
            }

            Section {
                LabeledContent("命令行") { status(m.cliInstalled ? .installed : .missing, "~/.local/bin/vdrec") }
                ForEach(Installer.targets) { t in
                    LabeledContent(t.name) { status(m.skillStates[t.id] ?? .noAgent, t.label) }
                }
                HStack {
                    Button(allInstalled ? "重新安装" : "安装") { install() }
                    Button("复制说明") { copySkill() }
                }
                if let agentNote { Text(agentNote).font(.caption).foregroundStyle(.secondary) }
            } header: {
                Text("给 AI agent 用")
            } footer: {
                Text("装好后，打勾的 agent 能用 vdrec 命令自己录屏。VDRec 更新时说明会跟着更新。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("权限") {
                permission("屏幕录制", m.screenOK) { m.requestScreen() }
                permission("辅助功能", m.axOK) { m.requestAccessibility() }
            }

            Section("更新") {
                LabeledContent("版本") {
                    HStack {
                        Text(AppUpdater.version).foregroundStyle(.secondary)
                        Button("更新记录…") { showChangelog(update: false) }
                        if AppUpdater.enabled {
                            Button("检查更新…") { AppUpdater.shared.checkForUpdates() }
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 440)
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
        return AppModel.laptopSize.map { "笔记本屏幕（\(x($0))）" } ?? "笔记本屏幕（这台没有，用 1920 × 1080）"
    }

    var allInstalled: Bool { m.cliInstalled && !m.skillStates.values.contains(.missing) }

    @ViewBuilder
    func status(_ s: Installer.State, _ path: String) -> some View {
        switch s {
        case .installed:
            HStack(spacing: 6) {
                Text(path).foregroundStyle(.secondary)
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityLabel("已安装")
            }
        case .missing: Text("未安装").foregroundStyle(.secondary)
        case .noAgent: Text("没检测到").foregroundStyle(.tertiary)
        }
    }

    func permission(_ name: String, _ ok: Bool, _ action: @escaping () -> Void) -> some View {
        LabeledContent(name) {
            if ok {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityLabel("已授权")
            } else {
                Button("授权", action: action)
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
        agentNote = "已复制，可以贴给别的 agent"
    }
}
