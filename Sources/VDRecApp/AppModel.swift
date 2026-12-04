import AppKit
import SwiftUI
import VDRecKit

struct TargetItem: Identifiable, Hashable {
    let id: String
    let isAgent: Bool
    var name: String { id }
}

struct RecentItem: Identifiable, Hashable {
    let id: URL
    let date: Date
    var url: URL { id }
}

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()
    static let sizes = ["laptop", "1280x720", "1920x1080", "2560x1440"]
    /// 笔记本屏幕的大小（"1512x982" 这样）；没有内建屏的 Mac 为 nil，"laptop" 按 1920x1080 录
    static var laptopSize: String? { VirtualScreen.laptopSize().map { "\(Int($0.width))x\(Int($0.height))" } }

    @Published var recording: RecordingInfo?
    @Published var byAgent = false
    @Published var targets: [TargetItem] = []
    @Published var selected: String?
    @Published var recents: [RecentItem] = []
    @Published var notice: String?
    @Published var busy = false
    @Published var axOK = false
    @Published var screenOK = false
    @Published var cliInstalled = false
    @Published var skillStates: [String: Installer.State] = [:]

    @Published var outputDir: String { didSet { UserDefaults.standard.set(outputDir, forKey: "outputDir"); loadRecents() } }
    @Published var size: String { didSet { UserDefaults.standard.set(size, forKey: "size") } }
    @Published var fps: Int { didSet { UserDefaults.standard.set(fps, forKey: "fps") } }
    @Published var cursor: Bool { didSet { UserDefaults.standard.set(cursor, forKey: "cursor") } }

    let recorder = Recorder()
    private var server: ControlServer?
    private var refreshing = false
    /// 上次读到的 agent 空间名字；ego-browser 偶尔读失败时沿用，免得图标乱跳
    private var agentSpaces: [String] = []

    init() {
        let d = UserDefaults.standard
        outputDir = d.string(forKey: "outputDir") ?? (NSHomeDirectory() + "/Movies/VDRec")
        size = d.string(forKey: "size") ?? "laptop"
        fps = d.object(forKey: "fps") as? Int ?? 60
        cursor = d.bool(forKey: "cursor")
    }

    func launch() {
        refreshPermissions()
        Installer.syncInstalledSkills()
        refreshAgentStatus()
        loadRecents()
        recorder.onAutoStop = { [weak self] result in self?.finished(result) }
        let server = ControlServer { req in await AppModel.shared.handle(req) }
        do {
            try server.start()
            self.server = server
        } catch {
            notice = error.localizedDescription
        }
    }

    // MARK: 状态

    func refreshPermissions() {
        axOK = AXIsProcessTrusted()
        screenOK = CGPreflightScreenCaptureAccess()
    }

    func refreshAgentStatus() {
        cliInstalled = Installer.cliInstalled
        skillStates = Dictionary(uniqueKeysWithValues: Installer.targets.map { ($0.id, Installer.state($0)) })
    }

    func refreshTargets() async {
        // 同时跑两个 ego-browser 会有一个失败，所以一次只刷一个
        guard !refreshing else { return }
        refreshing = true
        defer { refreshing = false }
        if let spaces = try? await Ego.spaces() {
            agentSpaces = spaces.filter { $0.createdBy == "agent" && !$0.name.isEmpty }.map(\.name)
        }
        var items = agentSpaces.map { TargetItem(id: $0, isAgent: true) }
        for w in Ego.windows() {
            let t = AX.title(w)
            if !t.isEmpty, !items.contains(where: { $0.id == t }) { items.append(TargetItem(id: t, isAgent: false)) }
        }
        targets = items
        if selected == nil || !items.contains(where: { $0.id == selected }) { selected = items.first?.id }
    }

    func loadRecents() {
        let dir = URL(fileURLWithPath: outputDir)
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        recents = files
            .filter { ["mp4", "mov"].contains($0.pathExtension.lowercased()) && $0.path != recording?.output.path }
            .map { RecentItem(id: $0, date: (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) }
            .sorted { $0.date > $1.date }
            .prefix(3)
            .map { $0 }
    }

    // MARK: 录制

    func options(size: String?, fps: Int?, cursor: Bool?, output: String?, duration: Double?, name: String) throws -> RecordOptions {
        var spec = (size ?? self.size).lowercased()
        if spec == "laptop" { spec = Self.laptopSize ?? "1920x1080" }
        let parts = spec.split(separator: "x").compactMap { Int($0) }
        guard parts.count == 2, parts[0] >= 320, parts[1] >= 240 else { throw VDRecError("画面大小要写成 宽x高（比如 1920x1080）或 laptop") }
        let url = output.map { URL(fileURLWithPath: $0) } ?? defaultOutput(for: name)
        return RecordOptions(width: parts[0], height: parts[1], fps: fps ?? self.fps, cursor: cursor ?? self.cursor,
                             output: url, duration: duration)
    }

    func defaultOutput(for name: String) -> URL {
        let safe = name.components(separatedBy: CharacterSet(charactersIn: "/:\\?*\"<>|\n")).joined(separator: "-")
            .trimmingCharacters(in: .whitespaces)
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd-HHmmss"
        let base = safe.isEmpty ? "ego" : String(safe.prefix(60))
        return URL(fileURLWithPath: outputDir).appendingPathComponent("\(base)-\(f.string(from: Date())).mp4")
    }

    func start(_ target: RecordTarget, _ opts: RecordOptions, byAgent: Bool) async throws -> RecordingInfo {
        busy = true
        defer { busy = false }
        let info = try await recorder.start(target, opts)
        recording = info
        self.byAgent = byAgent
        notice = nil
        return info
    }

    func stop() async throws -> RecordingResult {
        busy = true
        defer { busy = false }
        let result = try await recorder.stop()
        recording = nil
        loadRecents()
        return result
    }

    func finished(_ result: Result<RecordingResult, Error>) {
        recording = nil
        loadRecents()
        if case .failure(let e) = result { notice = e.localizedDescription }
    }

    // MARK: 界面上的操作

    func startSelected() {
        guard let t = targets.first(where: { $0.id == selected }) else { return }
        Task {
            do {
                let o = try options(size: nil, fps: nil, cursor: nil, output: nil, duration: nil, name: t.name)
                _ = try await start(t.isAgent ? .space(t.name) : .window(t.name), o, byAgent: false)
            } catch {
                notice = error.localizedDescription
            }
        }
    }

    func stopRecording() {
        Task {
            do { _ = try await stop() } catch { notice = error.localizedDescription }
        }
    }

    func requestScreen() {
        if !CGRequestScreenCaptureAccess() { openPrivacy("Privacy_ScreenCapture") }
    }

    func requestAccessibility() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        if !AXIsProcessTrustedWithOptions(opts) { openPrivacy("Privacy_Accessibility") }
    }

    func openPrivacy(_ anchor: String) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)")!)
    }

    func openOutputFolder() {
        try? FileManager.default.createDirectory(atPath: outputDir, withIntermediateDirectories: true)
        NSWorkspace.shared.open(URL(fileURLWithPath: outputDir))
    }

    // MARK: 命令行请求

    func handle(_ req: ControlRequest) async -> ControlResponse {
        switch req.cmd {
        case "status":
            refreshPermissions()
            var r = ControlResponse(ok: true)
            r.recording = recording != nil
            if let i = recording {
                r.target = i.target
                r.output = i.output.path
                r.elapsed = (Date().timeIntervalSince(i.startedAt) * 10).rounded() / 10
            }
            if !axOK || !screenOK { r.error = "缺少权限：" + [screenOK ? nil : "屏幕录制", axOK ? nil : "辅助功能"].compactMap { $0 }.joined(separator: "、") }
            return r
        case "list":
            var r = ControlResponse(ok: true)
            r.windows = Ego.windows().map { AX.title($0) }
            do { r.spaces = try await Ego.spaces() } catch { r.error = error.localizedDescription }
            return r
        case "start":
            do {
                let target: RecordTarget
                let name: String
                if let n = req.space {
                    target = .space(n)
                    name = n
                } else if let id = req.spaceId {
                    guard let s = try await Ego.spaces().first(where: { $0.id == id }) else { throw VDRecError("ego 里没有 id 为 \(id) 的空间") }
                    target = .space(s.name)
                    name = s.name
                } else if let w = req.window {
                    target = .window(w)
                    name = w
                } else {
                    throw VDRecError("start 要指定 --space、--space-id 或 --window")
                }
                let o = try options(size: req.size, fps: req.fps, cursor: req.cursor, output: req.output, duration: req.duration, name: name)
                let info = try await start(target, o, byAgent: true)
                var r = ControlResponse(ok: true)
                r.recording = true
                r.target = info.target
                r.output = info.output.path
                r.size = "\(o.width)x\(o.height)"
                return r
            } catch {
                return ControlResponse(ok: false, error: error.localizedDescription)
            }
        case "stop":
            do {
                let res = try await stop()
                var r = ControlResponse(ok: true)
                r.recording = false
                r.output = res.output.path
                r.seconds = (res.seconds * 10).rounded() / 10
                r.width = res.width
                r.height = res.height
                r.bytes = res.bytes
                return r
            } catch {
                return ControlResponse(ok: false, error: error.localizedDescription)
            }
        default:
            return ControlResponse(ok: false, error: "不认识的命令 \(req.cmd)")
        }
    }
}
