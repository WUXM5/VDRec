import AppKit
import ApplicationServices

/// ego 的任务空间（ego-browser 的 listTaskSpaces() 返回的一项）。
public struct EgoSpace: Codable, Hashable, Sendable {
    public let id: Int
    public let name: String
    public let createdBy: String?
    public let ownership: String?
}

/// 找 ego lite 的窗口；把藏着的 agent 空间开成独立窗口。
@MainActor
public enum Ego {
    /// 按 App 名找 ego lite（显示名「ego lite」，包名「ego lite.app」）
    public static func app() -> NSRunningApplication? {
        NSWorkspace.shared.runningApplications.first {
            $0.localizedName == "ego lite" || $0.bundleURL?.lastPathComponent == "ego lite.app"
        }
    }

    static func appElement() -> AXUIElement? {
        app().map { AXUIElementCreateApplication($0.processIdentifier) }
    }

    /// 屏幕上的 ego 普通窗口。没人看的 agent 空间是藏着的，不在这里面。
    public static func windows() -> [AXUIElement] {
        guard let ae = appElement() else { return [] }
        return (AX.value(ae, kAXWindowsAttribute, as: [AXUIElement].self) ?? []).filter {
            AX.value($0, kAXSubroleAttribute, as: String.self) == (kAXStandardWindowSubrole as String)
        }
    }

    public static func window(titled name: String) -> AXUIElement? {
        windows().first { AX.title($0) == name }
    }

    // MARK: 任务空间列表（经 ego-browser 命令行）

    static func egoCLI() -> String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return [
            "\(home)/.local/bin/ego-browser",
            "\(home)/.local/share/ego/active_version_dir/Helpers/ego-browser",
            "/opt/homebrew/bin/ego-browser",
            "/usr/local/bin/ego-browser",
        ].first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    public static func spaces() async throws -> [EgoSpace] {
        guard let cli = egoCLI() else { throw VDRecError("找不到 ego-browser 命令行（装 ego lite 时会装到 ~/.local/bin）") }
        let (out, err) = try await run(cli, ["nodejs", "-e", "console.log(JSON.stringify(await listTaskSpaces()))"], timeout: 20)
        // 结果有时在 stdout、有时在 stderr（从 App 里调时在 stderr），两个都看
        guard let line = (out + "\n" + err).split(separator: "\n").last(where: { $0.hasPrefix("[") }) else {
            throw VDRecError("读不到 ego 的空间列表：\((out + err).trimmingCharacters(in: .whitespacesAndNewlines).suffix(300))")
        }
        return try JSONDecoder().decode([EgoSpace].self, from: Data(line.utf8))
    }

    static func run(_ path: String, _ args: [String], timeout: Double) async throws -> (String, String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let out = Pipe(), err = Pipe()
        p.standardOutput = out
        p.standardError = err
        try p.run()
        let deadline = Date().addingTimeInterval(timeout)
        while p.isRunning, Date() < deadline { try await Task.sleep(nanoseconds: 100_000_000) }
        if p.isRunning { p.terminate(); throw VDRecError("ego-browser 超过 \(Int(timeout)) 秒没返回") }
        return (String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self),
                String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self))
    }

    // MARK: 打开藏着的 agent 空间

    /// 窗口右上角那个打开空间总览的按钮（标题是「Open Space (⌥S)」，各语言都带 ⌥S）。
    static func overviewButton(in window: AXUIElement) -> AXUIElement? {
        AX.first(in: window) { AX.role($0) == "AXButton" && AX.title($0).contains("⌥S") }
    }

    static func labels(_ name: String, in window: AXUIElement) -> [AXUIElement] {
        AX.all(in: window) { AX.role($0) == "AXStaticText" && AX.text($0) == name }
    }

    /// 总览开着时，名字下面有一张卡片
    static func overviewShowsCard(_ name: String, in window: AXUIElement) -> Bool {
        let cards = AX.all(in: window) { e in
            AX.role(e) == "AXButton" && (AX.frame(e).map { $0.width > 100 && $0.height > 60 } ?? false)
        }.compactMap { AX.frame($0) }
        return labels(name, in: window).contains { l in
            guard let lf = AX.frame(l) else { return false }
            return cards.contains { lf.minY - $0.maxY > -4 && lf.minY - $0.maxY < 40 }
        }
    }

    /// 合成鼠标移动（真的会挪指针）。每个合成事件都清掉修饰键，免得继承当前按着的键。
    static func moveMouse(to p: CGPoint) {
        guard let e = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: p, mouseButton: .left) else { return }
        e.flags = []
        e.post(tap: .cghidEventTap)
    }

    /// 把没人在看的 agent 空间开成独立窗口，返回这个窗口。
    /// 做法和人手动一样：在一个 ego 窗口里打开空间总览 → 指针悬停到这个空间的卡片上 →
    /// 点卡片右上角的「Open Space in new window」→ 关掉总览。指针会被挪过去不到一秒再放回来。
    public static func reveal(space name: String) async throws -> AXUIElement {
        if let w = window(titled: name) { return w }
        guard let ae = appElement() else { throw VDRecError("ego lite 没在运行") }

        var host = windows().first { overviewButton(in: $0) != nil }
        if host == nil {
            // Chromium 默认不暴露原生界面的无障碍树，要先打开
            AX.set(ae, "AXManualAccessibility", kCFBooleanTrue)
            _ = await waitUntil(2) { host = windows().first { overviewButton(in: $0) != nil }; return host != nil }
        }
        guard let host, let toggle = overviewButton(in: host) else {
            throw VDRecError("屏幕上要有一个 ego 窗口，才能打开空间总览")
        }

        let previous = NSWorkspace.shared.frontmostApplication
        defer {
            if let previous, previous.processIdentifier != app()?.processIdentifier { previous.activate() }
        }

        // 悬停靠真实指针，窗口被别的窗口（比如跑 agent 的终端）盖住时 ego 收不到，所以先把它提到最前
        app()?.activate()
        AXUIElementPerformAction(host, kAXRaiseAction as CFString)
        try? await Task.sleep(nanoseconds: 300_000_000)

        AX.press(toggle)
        guard await waitUntil(3, { !labels(name, in: host).isEmpty }) else {
            AX.press(toggle)
            throw VDRecError("ego 的空间总览里没有「\(name)」")
        }

        // 卡片是名字正上方的大按钮。同名的文字不止一处（藏着的 agent 空间自己的控制条里也有），
        // 逐个看哪个正上方有卡片。总览打开时有动画，位置稳定前多找几次
        var cf = CGRect.zero
        let found = await waitUntil(3) {
            let cards = AX.all(in: host) { e in
                guard AX.role(e) == "AXButton", let f = AX.frame(e) else { return false }
                return f.width > 100 && f.height > 60
            }.compactMap { AX.frame($0) }
            for l in labels(name, in: host) {
                guard let lf = AX.frame(l) else { continue }
                if let f = cards.first(where: { f in
                    let gap = lf.minY - f.maxY
                    return gap > -4 && gap < 40 && f.minX <= lf.minX + 2 && f.maxX >= lf.maxX - 2
                }) {
                    cf = f
                    return true
                }
            }
            return false
        }
        guard found else {
            AX.press(toggle)
            throw VDRecError("找不到「\(name)」的卡片")
        }
        try? await Task.sleep(nanoseconds: 300_000_000)

        // 悬停在卡片上部：按钮在顶上一排，卡片在下一排时下半截可能出了窗口
        let hostFrame = AX.frame(host) ?? cf
        let hoverY = max(cf.minY + 12, min(cf.minY + 60, hostFrame.maxY - 12))
        let savedMouse = CGEvent(source: nil)?.location ?? .zero
        moveMouse(to: CGPoint(x: cf.midX, y: hoverY))
        var openButton: AXUIElement?
        _ = await waitUntil(2) {
            // 悬停后卡片顶上一排出现：固定、在新窗口打开、关闭
            let row = AX.all(in: host) { e in
                guard AX.role(e) == "AXButton", let f = AX.frame(e) else { return false }
                return cf.contains(f) && f.width < 64 && f.minY < cf.minY + 40
            }.sorted { (AX.frame($0)?.minX ?? 0) < (AX.frame($1)?.minX ?? 0) }
            guard row.count >= 2 else { return false }
            openButton = row.first { AX.title($0).localizedCaseInsensitiveContains("new window") } ?? row[row.count - 2]
            return true
        }
        guard let openButton else {
            moveMouse(to: savedMouse)
            AX.press(toggle)
            throw VDRecError("「\(name)」的卡片上没出现「在新窗口打开」按钮")
        }

        // 按钮只在悬停时存在，所以指针要等新窗口出来后再挪回去
        AX.press(openButton)
        var revealed: AXUIElement?
        _ = await waitUntil(8) { revealed = window(titled: name); return revealed != nil }
        moveMouse(to: savedMouse)
        if overviewShowsCard(name, in: host) { AX.press(toggle) }  // 关掉原窗口里的总览
        guard let revealed else { throw VDRecError("「\(name)」没能开成独立窗口") }
        return revealed
    }
}
