import AppKit
import AVFoundation
import ScreenCaptureKit

public enum RecordTarget: Sendable {
    /// 屏幕上标题包含这段文字的 ego 窗口
    case window(String)
    /// 名字是这个的 ego 任务空间；没人在看时会自动开成独立窗口
    case space(String)
    /// ego-browser 里的空间 id
    case spaceID(Int)
}

public struct RecordOptions: Sendable {
    public var width: Int
    public var height: Int
    public var fps: Int
    public var cursor: Bool
    public var output: URL
    public var duration: Double?

    public init(width: Int, height: Int, fps: Int, cursor: Bool, output: URL, duration: Double?) {
        self.width = width
        self.height = height
        self.fps = fps
        self.cursor = cursor
        self.output = output
        self.duration = duration
    }
}

public struct RecordingInfo: Sendable {
    public let target: String
    public let output: URL
    public let startedAt: Date
}

public struct RecordingResult: Sendable {
    public let output: URL
    public let seconds: Double
    public let width: Int
    public let height: Int
    public let bytes: Int64
}

/// 一次只录一个窗口：建虚拟屏 → 把窗口挪过去调成指定大小 → 只录这个窗口的区域 → 停止后放回。
@MainActor
public final class Recorder {
    public private(set) var info: RecordingInfo?
    /// 窗口没了、到了 -t 设定的时长、或系统中断录制时，自动停止后回调。
    public var onAutoStop: ((Result<RecordingResult, Error>) -> Void)?
    private var session: Session?

    private final class Session {
        let window: AXUIElement
        let originalFrame: CGRect
        let revealed: Bool
        let screen: VirtualScreen
        let stream: SCStream
        let delegate: StreamDelegate
        let info: RecordingInfo
        var watchdog: Task<Void, Never>?

        init(window: AXUIElement, originalFrame: CGRect, revealed: Bool, screen: VirtualScreen,
             stream: SCStream, delegate: StreamDelegate, info: RecordingInfo) {
            self.window = window
            self.originalFrame = originalFrame
            self.revealed = revealed
            self.screen = screen
            self.stream = stream
            self.delegate = delegate
            self.info = info
        }
    }

    public init() {}

    public func start(_ target: RecordTarget, _ o: RecordOptions) async throws -> RecordingInfo {
        if let info { throw VDRecError("已经在录「\(info.target)」了") }
        guard AXIsProcessTrusted() else { throw VDRecError("VDRec 还没有「辅助功能」权限，请在 系统设置 → 隐私与安全性 → 辅助功能 里打开 VDRec") }
        guard CGPreflightScreenCaptureAccess() else { throw VDRecError("VDRec 还没有「屏幕录制」权限，请在 系统设置 → 隐私与安全性 → 屏幕与系统录音 里打开 VDRec，然后重开 VDRec") }
        guard !FileManager.default.fileExists(atPath: o.output.path) else { throw VDRecError("输出文件已存在：\(o.output.path)") }
        guard let app = Ego.app() else { throw VDRecError("ego lite 没在运行") }
        try FileManager.default.createDirectory(at: o.output.deletingLastPathComponent(), withIntermediateDirectories: true)

        let (window, opened) = try await resolve(target)
        let name = AX.title(window)
        let wasMinimized = AX.value(window, kAXMinimizedAttribute, as: Bool.self) == true
        // 自动开出来的、或原本收在程序坞里的窗口，录完都收回程序坞
        let revealed = opened || wasMinimized
        if wasMinimized {
            // 上次录完收进程序坞的窗口，先放出来
            AX.set(window, kAXMinimizedAttribute, kCFBooleanFalse)
            _ = await waitUntil(3) { AX.value(window, kAXMinimizedAttribute, as: Bool.self) != true }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
        guard let originalFrame = AX.frame(window) else { throw VDRecError("读不到窗口「\(name)」的位置") }
        if AX.value(window, "AXFullScreen", as: Bool.self) == true {
            AX.set(window, "AXFullScreen", kCFBooleanFalse)
            _ = await waitUntil(5) { AX.value(window, "AXFullScreen", as: Bool.self) != true }
            try? await Task.sleep(nanoseconds: 800_000_000)
        }

        // 虚拟屏比窗口高 80 点，留给它自己的菜单栏
        let screen = try await VirtualScreen(width: o.width, height: o.height + 80)
        do {
            let bounds = screen.bounds
            let wanted = CGSize(width: o.width, height: o.height)
            // 放到左上角，系统会把它推到菜单栏下面；以实际落下的位置为准
            AX.setFrame(window, CGRect(origin: bounds.origin, size: wanted))
            _ = await waitUntil(3) { AX.frame(window).map { bounds.contains($0) && $0.size == wanted } ?? false }
            try? await Task.sleep(nanoseconds: 500_000_000)  // 等页面按新大小重排
            guard let placed = AX.frame(window), bounds.contains(placed) else {
                throw VDRecError("窗口没能移到虚拟屏上")
            }

            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let scDisplay = content.displays.first(where: { $0.displayID == screen.displayID }) else {
                throw VDRecError("录制接口里找不到虚拟屏")
            }
            guard let scApp = content.applications.first(where: { $0.processID == app.processIdentifier }) else {
                throw VDRecError("录制接口里找不到 ego lite")
            }
            let cfg = SCStreamConfiguration()
            // 只录 ego 在虚拟屏上的窗口（含它弹出的菜单、气泡），菜单栏和桌面不录
            cfg.sourceRect = placed.offsetBy(dx: -bounds.minX, dy: -bounds.minY)
            cfg.width = Int(placed.width * screen.scale)
            cfg.height = Int(placed.height * screen.scale)
            cfg.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(o.fps))
            cfg.showsCursor = o.cursor
            let delegate = StreamDelegate()
            let stream = SCStream(filter: SCContentFilter(display: scDisplay, including: [scApp], exceptingWindows: []),
                                  configuration: cfg, delegate: delegate)
            let rc = SCRecordingOutputConfiguration()
            rc.outputURL = o.output
            rc.outputFileType = o.output.pathExtension.lowercased() == "mov" ? .mov : .mp4
            rc.videoCodecType = .h264
            try stream.addRecordingOutput(SCRecordingOutput(configuration: rc, delegate: delegate))
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
                stream.startCapture { e in if let e { c.resume(throwing: e) } else { c.resume() } }
            }

            let info = RecordingInfo(target: name, output: o.output, startedAt: Date())
            let s = Session(window: window, originalFrame: originalFrame, revealed: revealed, screen: screen,
                            stream: stream, delegate: delegate, info: info)
            session = s
            self.info = info
            s.watchdog = Task { [weak self] in await self?.watch(s, duration: o.duration) }
            return info
        } catch {
            AX.setFrame(window, originalFrame)
            if revealed { AX.set(window, kAXMinimizedAttribute, kCFBooleanTrue) }
            screen.remove()
            throw error
        }
    }

    public func stop() async throws -> RecordingResult {
        guard let s = session else { throw VDRecError("现在没有在录") }
        session = nil
        info = nil
        s.watchdog?.cancel()
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            s.stream.stopCapture { _ in c.resume() }
        }
        await s.delegate.waitFinished()

        // 先把窗口放回原处，再移除虚拟屏。自动开出来的 agent 窗口放回后收进程序坞，免得挡住屏幕
        if AX.frame(s.window) != nil {
            AX.setFrame(s.window, s.originalFrame)
            _ = await waitUntil(2) { AX.frame(s.window).map { s.originalFrame.contains($0.origin) || $0.equalTo(s.originalFrame) } ?? true }
            if s.revealed {
                // 刚挪完时偶尔不响应，确认收进去了再走
                for _ in 0..<3 where AX.value(s.window, kAXMinimizedAttribute, as: Bool.self) != true {
                    try? await Task.sleep(nanoseconds: 300_000_000)
                    AX.set(s.window, kAXMinimizedAttribute, kCFBooleanTrue)
                    _ = await waitUntil(1) { AX.value(s.window, kAXMinimizedAttribute, as: Bool.self) == true }
                }
            }
        }
        s.screen.remove()
        if let e = s.delegate.failure { throw e }

        let asset = AVURLAsset(url: s.info.output)
        let seconds = (try? await asset.load(.duration)).map { CMTimeGetSeconds($0) } ?? 0
        let size = (try? await asset.loadTracks(withMediaType: .video).first?.load(.naturalSize)) ?? .zero
        let bytes = ((try? FileManager.default.attributesOfItem(atPath: s.info.output.path))?[.size] as? NSNumber)?.int64Value ?? 0
        return RecordingResult(output: s.info.output, seconds: seconds, width: Int(size.width), height: Int(size.height), bytes: bytes)
    }

    private func resolve(_ target: RecordTarget) async throws -> (AXUIElement, Bool) {
        switch target {
        case .window(let t):
            guard let w = Ego.windows().first(where: { AX.title($0).localizedCaseInsensitiveContains(t) }) else {
                throw VDRecError("屏幕上没有标题包含「\(t)」的 ego 窗口")
            }
            return (w, false)
        case .space(let name):
            if let w = Ego.window(titled: name) { return (w, false) }
            return (try await Ego.reveal(space: name), true)
        case .spaceID(let id):
            guard let s = try await Ego.spaces().first(where: { $0.id == id }) else {
                throw VDRecError("ego 里没有 id 为 \(id) 的空间")
            }
            return try await resolve(.space(s.name))
        }
    }

    /// 每秒看一次：窗口没了（比如 agent 结束了空间）、到时长、或系统中断，就自动停。
    private func watch(_ s: Session, duration: Double?) async {
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard session === s, !Task.isCancelled else { return }
            let timeUp = duration.map { Date().timeIntervalSince(s.info.startedAt) >= $0 } ?? false
            if timeUp || AX.frame(s.window) == nil || s.delegate.streamStopped {
                do { onAutoStop?(.success(try await stop())) } catch { onAutoStop?(.failure(error)) }
                return
            }
        }
    }
}

/// 录制回调可能来自任意线程，状态都在锁里改。
final class StreamDelegate: NSObject, SCStreamDelegate, SCRecordingOutputDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var finished = false
    private var waiter: CheckedContinuation<Void, Never>?
    private(set) var failure: Error?
    private(set) var streamStopped = false

    private func finish(_ e: Error?) {
        lock.lock()
        if let e, failure == nil { failure = e }
        finished = true
        let w = waiter
        waiter = nil
        lock.unlock()
        w?.resume()
    }

    func waitFinished() async {
        // 兜底：系统 10 秒内既没报完成也没报失败，就不再等
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { self.finish(nil) }
        await withCheckedContinuation { c in
            lock.lock()
            if finished { lock.unlock(); c.resume() } else { waiter = c; lock.unlock() }
        }
    }

    func recordingOutputDidFinishRecording(_ r: SCRecordingOutput) { finish(nil) }
    func recordingOutput(_ r: SCRecordingOutput, didFailWithError e: Error) { finish(e) }
    func stream(_ s: SCStream, didStopWithError e: Error) {
        lock.lock()
        if failure == nil { failure = e }
        streamStopped = true
        lock.unlock()
    }
}
