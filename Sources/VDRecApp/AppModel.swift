import AppKit
import SwiftUI
import VDRecKit

/// 面板里一个可以录的对象：ego 的 agent 空间，或某个应用的窗口。
struct TargetItem: Identifiable, Hashable {
    enum Kind: Hashable {
        case space(String)
        case window(WindowInfo)
    }

    let kind: Kind

    var id: String {
        switch kind {
        case .space(let name): "space:\(name)"
        case .window(let w): "window:\(w.id)"
        }
    }

    var title: String {
        switch kind {
        case .space(let name): name
        case .window(let w): w.title.isEmpty ? w.app : w.title
        }
    }

    var target: RecordTarget {
        switch kind {
        case .space(let name): .space(name)
        case .window(let w): .window(WindowQuery(id: w.id))
        }
    }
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

    @Published var recordings: [RecordingInfo] = []
    @Published var screens: [ScreenInfo] = []
    /// agent 用命令行发起的那几段
    @Published var byAgent: Set<String> = []
    /// 已经点了停止、还没停完的
    @Published var stopping: Set<String> = []
    @Published var targets: [TargetItem] = []
    @Published var selected: Set<String> = []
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
    @Published var hevc: Bool { didSet { UserDefaults.standard.set(hevc, forKey: "hevc") } }
    @Published var scale: Int { didSet { UserDefaults.standard.set(scale, forKey: "scale") } }
    @Published var audio: Bool { didSet { UserDefaults.standard.set(audio, forKey: "audio") } }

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
        hevc = d.bool(forKey: "hevc")
        scale = d.object(forKey: "scale") as? Int ?? 2
        audio = d.bool(forKey: "audio")
    }

    func launch() {
        refreshPermissions()
        Installer.syncInstalledSkills()
        refreshAgentStatus()
        loadRecents()
        recorder.onChange = { [weak self] in self?.sync() }
        recorder.onAutoStop = { [weak self] info, result in
            self?.byAgent.remove(info.id)
            if case .failure(let e) = result { self?.notice = e.localizedDescription }
        }
        let server = ControlServer { req in await AppModel.shared.handle(req) }
        do {
            try server.start()
            self.server = server
        } catch {
            notice = error.localizedDescription
        }
    }

    // MARK: 状态

    private func sync() {
        if recordings != recorder.recordings {
            recordings = recorder.recordings
            loadRecents()
        }
        if screens != recorder.screens { screens = recorder.screens }
        let b = recorder.pending > 0
        if busy != b { busy = b }
    }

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
        // 要问每个应用一遍（本机 24 个应用约半秒），放到后台线程
        let windows = await Task.detached { Windows.list() }.value
        let ego = Ego.app()?.processIdentifier
        if ego == nil {
            agentSpaces = []
        } else if let spaces = try? await Ego.spaces() {
            agentSpaces = spaces.filter { $0.createdBy == "agent" && !$0.name.isEmpty }.map(\.name)
        }
        // 已经在虚拟屏上（在录或摆着）的不再列
        let busy = recorder.busyWindows
        let inUse = Set(recordings.map(\.target))
        var items = agentSpaces.filter { !inUse.contains($0) }.map { TargetItem(kind: .space($0)) }
        for w in windows where !busy.contains(w.id) {
            // agent 空间的窗口标题就是空间名，上面已经列了
            if w.pid == ego, agentSpaces.contains(w.title) { continue }
            items.append(TargetItem(kind: .window(w)))
        }
        targets = items
        selected.formIntersection(items.map(\.id))
        if selected.isEmpty, let first = items.first, case .space = first.kind { selected = [first.id] }
    }

    func loadRecents() {
        let dir = URL(fileURLWithPath: outputDir)
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        let active = Set(recordings.map(\.output.path))
        recents = files
            .filter { ["mp4", "mov"].contains($0.pathExtension.lowercased()) && !active.contains($0.path) }
            .map { RecentItem(id: $0, date: (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) }
            .sorted { $0.date > $1.date }
            .prefix(3)
            .map { $0 }
    }

    // MARK: 录制

    static func parseSize(_ text: String) throws -> (Int, Int) {
        var spec = text.lowercased()
        if spec == "laptop" { spec = laptopSize ?? "1920x1080" }
        let parts = spec.split(separator: "x").compactMap { Int($0) }
        guard parts.count == 2, parts[0] >= 320, parts[1] >= 240 else {
            throw VDRecError(L("画面大小要写成 宽x高（比如 1920x1080）或 laptop", "The size must be WIDTHxHEIGHT (for example 1920x1080) or laptop"))
        }
        return (parts[0], parts[1])
    }

    /// 没给的用设置里的。
    func options(size: String? = nil, fps: Int? = nil, cursor: Bool? = nil, audio: Bool? = nil, codec: String? = nil,
                 scale: Int? = nil, output: String? = nil, duration: Double? = nil) throws -> RecordOptions {
        let (w, h) = try Self.parseSize(size ?? self.size)
        let fps = fps ?? self.fps
        guard (1...120).contains(fps) else { throw VDRecError(L("帧率要在 1 到 120 之间", "The frame rate must be between 1 and 120")) }
        let codec = codec?.lowercased() ?? (hevc ? "hevc" : "h264")
        guard ["h264", "hevc"].contains(codec) else { throw VDRecError(L("编码只能是 h264 或 hevc", "The codec must be h264 or hevc")) }
        let scale = scale ?? self.scale
        guard scale == 1 || scale == 2 else { throw VDRecError(L("--scale 只能是 1 或 2", "--scale must be 1 or 2")) }
        return RecordOptions(width: w, height: h, fps: fps, cursor: cursor ?? self.cursor, hevc: codec == "hevc", scale: scale,
                             audio: audio ?? self.audio, output: output.map { URL(fileURLWithPath: $0) },
                             folder: URL(fileURLWithPath: outputDir), duration: duration)
    }

    // MARK: 界面上的操作

    /// 点一行：只选这一个；按着 ⌘ 点：加进去或拿出来（几个窗口一起录）。
    func select(_ id: String, extend: Bool) {
        if !extend {
            selected = [id]
        } else if selected.contains(id) {
            selected.remove(id)
        } else {
            selected.insert(id)
        }
    }

    func startSelected() {
        let items = targets.filter { selected.contains($0.id) }
        guard !items.isEmpty else { return }
        Task {
            do {
                _ = try await recorder.start(items.map(\.target), try options())
                notice = nil
                selected = []
            } catch {
                notice = error.localizedDescription
            }
            await refreshTargets()
        }
    }

    func stopRecording(_ id: String) {
        stopping.insert(id)
        Task {
            do { _ = try await recorder.stop(id) } catch { notice = error.localizedDescription }
            stopping.remove(id)
            byAgent.remove(id)
            await refreshTargets()
        }
    }

    func removeScreen(_ id: String) {
        Task {
            do { try await recorder.removeScreen(id) } catch { notice = error.localizedDescription }
            await refreshTargets()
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

    /// 请求里点名的窗口或 ego 空间
    private func target(_ req: ControlRequest) throws -> RecordTarget {
        if let name = req.space { return .space(name) }
        if let id = req.spaceId { return .spaceID(id) }
        let q = WindowQuery(id: req.windowId, app: req.app, title: req.title, pid: req.pid)
        guard !q.isEmpty else {
            throw VDRecError(L("要说明是哪个窗口：--window-id、--app、--title、--pid、--space 或 --space-id",
                               "Say which window: --window-id, --app, --title, --pid, --space or --space-id"))
        }
        return .window(q)
    }

    /// stop 没写 --id：只有一段在录就停它
    private func recording(_ id: String?) throws -> String {
        if let id { return id }
        let all = recorder.recordings
        if all.count == 1 { return all[0].id }
        if all.isEmpty { throw VDRecError(L("现在没有在录", "Nothing is being recorded")) }
        let ids = all.map { "\($0.id) “\($0.target)”" }.joined(separator: "; ")
        throw VDRecError(L("有 \(all.count) 段在录，用 --id 指定停哪一段：\(ids)", "\(all.count) recordings are running; pick one with --id: \(ids)"))
    }

    private func statuses() -> [RecordingStatus] {
        recorder.recordings.map {
            RecordingStatus(id: $0.id, target: $0.target, output: $0.output.path,
                            elapsed: (Date().timeIntervalSince($0.startedAt) * 10).rounded() / 10, screen: $0.screen)
        }
    }

    func handle(_ req: ControlRequest) async -> ControlResponse {
        do {
            var r = ControlResponse(ok: true)
            switch req.cmd {
            case "status":
                refreshPermissions()
                r.recordings = statuses()
                r.recording = !recorder.recordings.isEmpty
                if !recorder.screens.isEmpty { r.screens = recorder.screens }
                if !axOK || !screenOK {
                    let missing = [screenOK ? nil : L("屏幕录制", "Screen Recording"), axOK ? nil : L("辅助功能", "Accessibility")].compactMap { $0 }
                    r.error = L("缺少权限：", "Missing permissions: ") + missing.joined(separator: L("、", ", "))
                }
            case "list":
                let app = req.app
                r.windows = await Task.detached {
                    Windows.list().filter { w in
                        guard let app else { return true }
                        return w.bundleId?.caseInsensitiveCompare(app) == .orderedSame || w.app.localizedCaseInsensitiveContains(app)
                    }
                }.value
                if Ego.app() != nil {
                    do { r.spaces = try await Ego.spaces() } catch { r.error = error.localizedDescription }
                }
                if !recorder.screens.isEmpty { r.screens = recorder.screens }
            case "start":
                let o = try options(size: req.size, fps: req.fps, cursor: req.cursor, audio: req.audio, codec: req.codec,
                                    scale: req.scale, output: req.output, duration: req.duration)
                let info = try await recorder.start([try req.screen.map { .screen($0) } ?? target(req)], o)
                byAgent.insert(info.id)
                r.recording = true
                r.id = info.id
                r.target = info.target
                r.output = info.output.path
                r.size = "\(Int(info.size.width))x\(Int(info.size.height))"
            case "stop":
                let res = try await recorder.stop(try recording(req.id))
                byAgent.remove(res.id)
                r.recording = !recorder.recordings.isEmpty
                r.id = res.id
                r.output = res.output.path
                r.seconds = (res.seconds * 10).rounded() / 10
                r.width = res.width
                r.height = res.height
                r.bytes = res.bytes
            case "screen":
                switch req.action {
                case "create":
                    let (w, h) = try Self.parseSize(req.size ?? size)
                    r.screen = try await recorder.createScreen(width: w, height: h)
                case "place":
                    guard let id = req.screen else { throw VDRecError(L("要写虚拟屏的 id", "Give the screen id")) }
                    var cell: CGRect?
                    if let text = req.frame {
                        let n = text.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
                        guard n.count == 4, n[2] >= 1, n[3] >= 1 else {
                            throw VDRecError(L("--frame 要写成 x,y,宽,高（比如 0,0,960,1080）", "--frame must be x,y,width,height (for example 0,0,960,1080)"))
                        }
                        cell = CGRect(x: n[0], y: n[1], width: n[2], height: n[3])
                    }
                    r.screen = try await recorder.place(try target(req), on: id, at: cell)
                case "remove":
                    guard let id = req.screen else { throw VDRecError(L("要写虚拟屏的 id", "Give the screen id")) }
                    try await recorder.removeScreen(id)
                case "list":
                    r.screens = recorder.screens
                default:
                    throw VDRecError(L("vdrec screen 后面要跟 create、place、remove 或 list", "vdrec screen needs create, place, remove or list"))
                }
            default:
                throw VDRecError(L("不认识的命令 \(req.cmd)", "Unknown command \(req.cmd)"))
            }
            return r
        } catch {
            return ControlResponse(ok: false, error: error.localizedDescription)
        }
    }
}
