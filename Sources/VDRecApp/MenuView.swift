import AppKit
import SwiftUI
import VDRecKit

/// 点菜单栏图标弹出的面板。
struct MenuView: View {
    @EnvironmentObject var m: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ChangelogHint()
            if let info = m.recording {
                RecordingRow(info: info, byAgent: m.byAgent, busy: m.busy) { m.stopRecording() }
            } else {
                TargetList()
                Button { m.startSelected() } label: {
                    Label("录制", systemImage: "record.circle").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .controlSize(.large)
                .disabled(m.selected == nil || m.busy || !m.axOK || !m.screenOK)
            }

            if !m.axOK || !m.screenOK { PermissionRows() }

            if let notice = m.notice {
                Label(notice, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !m.recents.isEmpty {
                Divider()
                RecentList()
            }

            Divider()
            HStack(spacing: 16) {
                Button { m.openOutputFolder() } label: { Image(systemName: "folder") }
                    .help("打开视频文件夹")
                Spacer()
                Button {
                    NSApp.activate()
                    openWindow(id: "settings")
                } label: { Image(systemName: "gearshape") }
                    .help("设置")
                Button { NSApp.terminate(nil) } label: { Image(systemName: "power") }
                    .help("退出 VDRec")
            }
            .buttonStyle(.borderless)
            .font(.system(size: 14))
        }
        .padding(14)
        .frame(width: 300)
        .task {
            m.refreshPermissions()
            await m.refreshTargets()
        }
        // 菜单栏面板的视图只建一次，每次弹出时要自己刷新
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            Task {
                m.refreshPermissions()
                await m.refreshTargets()
            }
        }
    }
}

/// 可录的对象：agent 空间（✦）和屏幕上的 ego 窗口（□）。选中的那行有底色。
struct TargetList: View {
    @EnvironmentObject var m: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if m.targets.isEmpty {
                Label("没找到 ego 窗口或 agent 空间", systemImage: "rectangle.dashed")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 6)
            }
            ForEach(m.targets) { t in
                Button { m.selected = t.id } label: {
                    HStack(spacing: 8) {
                        Image(systemName: t.isAgent ? "sparkles" : "macwindow")
                            .foregroundStyle(.secondary)
                            .frame(width: 18)
                        Text(t.name).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 6)
                        .fill(m.selected == t.id ? Color.accentColor.opacity(0.18) : .clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(t.isAgent ? "agent 空间" : "ego 窗口")
                .accessibilityLabel((t.isAgent ? "agent 空间 " : "ego 窗口 ") + t.name)
            }
        }
    }
}

struct RecordingRow: View {
    let info: RecordingInfo
    let byAgent: Bool
    let busy: Bool
    let stop: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Circle().fill(.red).frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    if byAgent {
                        Image(systemName: "sparkles").foregroundStyle(.secondary).help("agent 发起的录制")
                    }
                    Text(info.target).lineLimit(1).truncationMode(.middle)
                }
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    Text(elapsed(ctx.date)).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            Button(action: stop) { Image(systemName: "stop.fill") }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .disabled(busy)
                .help("停止录制")
        }
    }

    func elapsed(_ now: Date) -> String {
        let s = max(0, Int(now.timeIntervalSince(info.startedAt)))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

struct PermissionRows: View {
    @EnvironmentObject var m: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !m.screenOK { row("屏幕录制", "rectangle.dashed.badge.record") { m.requestScreen() } }
            if !m.axOK { row("辅助功能", "accessibility") { m.requestAccessibility() } }
        }
    }

    func row(_ name: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).foregroundStyle(.orange).frame(width: 18)
            Text("需要「\(name)」权限").font(.callout)
            Spacer(minLength: 0)
            Button("授权", action: action).controlSize(.small)
        }
        .help("授权后重开 VDRec 才会生效")
    }
}

struct RecentList: View {
    @EnvironmentObject var m: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(m.recents) { r in
                HStack(spacing: 8) {
                    Image(systemName: "film").foregroundStyle(.secondary).frame(width: 18)
                    Button { NSWorkspace.shared.open(r.url) } label: {
                        Text(r.url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                    }
                    .buttonStyle(.plain)
                    .help("播放")
                    Spacer(minLength: 0)
                    Button { NSWorkspace.shared.activateFileViewerSelecting([r.url]) } label: {
                        Image(systemName: "magnifyingglass")
                    }
                    .buttonStyle(.borderless)
                    .help("在访达中显示")
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
            }
        }
    }
}
