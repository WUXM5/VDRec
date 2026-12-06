import AppKit
import SwiftUI
import VDRecKit

/// 点菜单栏图标弹出的面板。
struct MenuView: View {
    @EnvironmentObject var m: AppModel
    @Environment(\.openWindow) private var openWindow
    @State private var height: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ChangelogHint()
            if !m.recordings.isEmpty || !m.screens.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(m.recordings) { info in
                        RecordingRow(info: info, byAgent: m.byAgent.contains(info.id), stopping: m.stopping.contains(info.id),
                                     preview: { preview(info.id) }, stop: { m.stopRecording(info.id) })
                    }
                    ForEach(m.screens) { s in
                        ScreenRow(screen: s, preview: { preview(s.id) }, remove: { m.removeScreen(s.id) })
                    }
                }
                Divider()
            }

            TargetList()
            Button { m.startSelected() } label: {
                Label(m.selected.count > 1 ? L("一起录制 \(m.selected.count) 个窗口", "Record \(m.selected.count) Windows Together") : L("录制", "Record"),
                      systemImage: "record.circle").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .controlSize(.large)
            .disabled(m.selected.isEmpty || m.busy || !m.axOK || !m.screenOK)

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
                    .help(L("打开视频文件夹", "Open the videos folder"))
                Spacer()
                Button {
                    NSApp.activate()
                    openWindow(id: "settings")
                } label: { Image(systemName: "gearshape") }
                    .help(L("设置", "Settings"))
                Button { NSApp.terminate(nil) } label: { Image(systemName: "power") }
                    .help(L("退出 VDRec", "Quit VDRec"))
            }
            .buttonStyle(.borderless)
            .font(.system(size: 14))
        }
        .padding(14)
        .frame(width: 320)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .background(PanelSizer(height: height))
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

    func preview(_ id: String) {
        NSApp.activate()
        openWindow(id: "preview", value: id)
    }
}

/// 让面板窗口跟着内容变矮。系统自己只会把它变高：内容变矮后窗口不缩，内容悬在中间、上下各多一条空白
/// （2026-12-06 虚拟机 macOS 27.2 实测：列表从 5 行变 3 行后一直多 60 点）。窗口顶边贴着菜单栏，保持不动。
struct PanelSizer: NSViewRepresentable {
    let height: CGFloat

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        let height = height
        DispatchQueue.main.async {
            guard let window = view.window, height > 0 else { return }
            var frame = window.frame
            let wanted = window.frameRect(forContentRect: NSRect(x: 0, y: 0, width: frame.width, height: height)).height
            guard abs(frame.height - wanted) > 0.5 else { return }
            frame.origin.y = frame.maxY - wanted
            frame.size.height = wanted
            window.setFrame(frame, display: true)
        }
    }
}

/// 可以录的对象：agent 空间（✦）和各个应用的窗口（应用图标）。选中的有底色；按着 ⌘ 点可以选几个一起录。
struct TargetList: View {
    @EnvironmentObject var m: AppModel
    private let rowHeight: CGFloat = 30

    var body: some View {
        if m.targets.isEmpty {
            Label(L("没找到可以录的窗口", "No windows to record"), systemImage: "rectangle.dashed")
                .font(.callout)
                .foregroundStyle(.secondary)
                .padding(.vertical, 6)
        } else {
            // 行数少时不套滚动区域：滚动区域的高度一变，面板窗口不会跟着缩（2026-12-06 虚拟机里见过上下各多出一条空白）
            let rows = VStack(alignment: .leading, spacing: 2) {
                ForEach(m.targets) { t in row(t) }
            }
            Group {
                if m.targets.count > 9 {
                    ScrollView { rows }.frame(height: 9 * rowHeight)
                } else {
                    rows
                }
            }
            .help(L("按住 ⌘ 点选可以选几个窗口，并排一起录", "⌘-click to select several windows and record them side by side"))
        }
    }

    func row(_ t: TargetItem) -> some View {
        Button { m.select(t.id, extend: NSApp.currentEvent?.modifierFlags.contains(.command) == true) } label: {
            HStack(spacing: 8) {
                icon(t).frame(width: 18, height: 18)
                Text(t.title).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .frame(height: rowHeight - 2)
            .background(RoundedRectangle(cornerRadius: 6)
                .fill(m.selected.contains(t.id) ? Color.accentColor.opacity(0.18) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label(t) + " " + t.title)
    }

    @ViewBuilder
    func icon(_ t: TargetItem) -> some View {
        if case .window(let w) = t.kind, let image = NSRunningApplication(processIdentifier: w.pid)?.icon {
            Image(nsImage: image).resizable()
        } else {
            Image(systemName: "sparkles").foregroundStyle(.secondary)
        }
    }

    func label(_ t: TargetItem) -> String {
        switch t.kind {
        case .space: L("agent 空间", "Agent space")
        case .window(let w): w.app
        }
    }
}

struct RecordingRow: View {
    let info: RecordingInfo
    let byAgent: Bool
    let stopping: Bool
    let preview: () -> Void
    let stop: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Circle().fill(.red).frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    if byAgent {
                        Image(systemName: "sparkles").foregroundStyle(.secondary).help(L("agent 发起的录制", "Started by an agent"))
                    }
                    Text(info.target).lineLimit(1).truncationMode(.middle)
                }
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    Text(elapsed(ctx.date)).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            Button(action: preview) { Image(systemName: "eye") }
                .buttonStyle(.borderless)
                .help(L("看画面", "Watch"))
            Button(action: stop) { Image(systemName: "stop.fill") }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .disabled(stopping)
                .help(L("停止录制", "Stop recording"))
        }
    }

    func elapsed(_ now: Date) -> String {
        let s = max(0, Int(now.timeIntervalSince(info.startedAt)))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// 一块常驻的虚拟屏（agent 用 vdrec screen create 建的）：能看画面、能移除。
struct ScreenRow: View {
    let screen: ScreenInfo
    let preview: () -> Void
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "display").foregroundStyle(.secondary).frame(width: 10)
            VStack(alignment: .leading, spacing: 2) {
                Text(L("虚拟屏 \(screen.id)", "Screen \(screen.id)"))
                Text(screen.size.replacingOccurrences(of: "x", with: " × ") + " · "
                     + L("\(screen.windows.count) 个窗口", screen.windows.count == 1 ? "1 window" : "\(screen.windows.count) windows"))
                    .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button(action: preview) { Image(systemName: "eye") }
                .help(L("看画面", "Watch"))
            Button(action: remove) { Image(systemName: "xmark") }
                .disabled(screen.recording != nil)
                .help(L("移除这块虚拟屏，上面的窗口放回原处", "Remove this screen and put its windows back"))
        }
        .buttonStyle(.borderless)
    }
}

struct PermissionRows: View {
    @EnvironmentObject var m: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !m.screenOK { row(L("屏幕录制", "Screen Recording"), "rectangle.dashed.badge.record") { m.requestScreen() } }
            if !m.axOK { row(L("辅助功能", "Accessibility"), "accessibility") { m.requestAccessibility() } }
        }
    }

    func row(_ name: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).foregroundStyle(.orange).frame(width: 18)
            Text(L("需要「\(name)」权限", "Needs \(name)")).font(.callout)
            Spacer(minLength: 0)
            Button(L("授权", "Grant"), action: action).controlSize(.small)
        }
        .help(L("授权后重开 VDRec 才会生效", "Reopen VDRec after granting it"))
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
                    .help(L("播放", "Play"))
                    Spacer(minLength: 0)
                    Button { NSWorkspace.shared.activateFileViewerSelecting([r.url]) } label: {
                        Image(systemName: "magnifyingglass")
                    }
                    .buttonStyle(.borderless)
                    .help(L("在访达中显示", "Show in Finder"))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
            }
        }
    }
}
