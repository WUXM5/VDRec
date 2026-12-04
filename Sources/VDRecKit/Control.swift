import Foundation

/// App 和命令行之间的本地通信：Unix 套接字，一次连接一问一答，各一行 JSON。
public enum Control {
    public static let bundleID = "io.github.wuxm5.vdrec"

    public static var socketPath: String {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/VDRec/vdrec.sock").path
    }
}

public struct ControlRequest: Codable, Sendable {
    public var cmd: String
    public var space: String?
    public var spaceId: Int?
    public var window: String?
    public var output: String?
    public var size: String?
    public var fps: Int?
    public var cursor: Bool?
    public var duration: Double?

    public init(cmd: String) { self.cmd = cmd }
}

public struct ControlResponse: Codable, Sendable {
    public var ok: Bool
    public var error: String?
    public var recording: Bool?
    public var target: String?
    public var output: String?
    /// start 时实际用的窗口大小（点），如 "1512x982"
    public var size: String?
    public var elapsed: Double?
    public var seconds: Double?
    public var width: Int?
    public var height: Int?
    public var bytes: Int64?
    public var windows: [String]?
    public var spaces: [EgoSpace]?

    public init(ok: Bool, error: String? = nil) {
        self.ok = ok
        self.error = error
    }
}

private func makeAddress(_ path: String) -> sockaddr_un {
    var addr = sockaddr_un()
    addr.sun_family = sa_family_t(AF_UNIX)
    withUnsafeMutableBytes(of: &addr.sun_path) { buf in
        path.withCString { _ = strncpy(buf.baseAddress!.assumingMemoryBound(to: CChar.self), $0, buf.count - 1) }
    }
    return addr
}

private func readLine(_ fd: Int32) -> Data {
    var data = Data()
    var buf = [UInt8](repeating: 0, count: 4096)
    while true {
        let n = read(fd, &buf, buf.count)
        if n <= 0 { break }
        data.append(buf, count: n)
        if buf[..<n].contains(0x0A) { break }
    }
    return data
}

private func writeAll(_ fd: Int32, _ data: Data) {
    data.withUnsafeBytes { raw in
        var off = 0
        while off < raw.count {
            let n = write(fd, raw.baseAddress! + off, raw.count - off)
            if n <= 0 { return }
            off += n
        }
    }
}

private func setTimeout(_ fd: Int32, _ seconds: Int) {
    var tv = timeval(tv_sec: seconds, tv_usec: 0)
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
    var on: Int32 = 1
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
}

/// App 这边：监听套接字，把请求交给 handler。
public final class ControlServer: @unchecked Sendable {
    private var fd: Int32 = -1
    private var source: DispatchSourceRead?
    private let handler: @Sendable (ControlRequest) async -> ControlResponse

    public init(handler: @escaping @Sendable (ControlRequest) async -> ControlResponse) {
        self.handler = handler
    }

    public func start() throws {
        let path = Control.socketPath
        try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent,
                                                withIntermediateDirectories: true)
        unlink(path)
        fd = socket(AF_UNIX, SOCK_STREAM, 0)
        var addr = makeAddress(path)
        let ok = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard ok == 0 else { throw VDRecError("监听 \(path) 失败：\(String(cString: strerror(errno)))") }
        chmod(path, 0o600)
        listen(fd, 16)
        let src = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .global())
        src.setEventHandler { [weak self] in self?.acceptOne() }
        src.resume()
        source = src
    }

    private func acceptOne() {
        let c = accept(fd, nil, nil)
        guard c >= 0 else { return }
        setTimeout(c, 10)
        let handler = self.handler
        DispatchQueue.global().async {
            let line = readLine(c)
            Task {
                let resp: ControlResponse
                if let req = try? JSONDecoder().decode(ControlRequest.self, from: line) {
                    resp = await handler(req)
                } else {
                    resp = ControlResponse(ok: false, error: "请求不是合法的 JSON")
                }
                var out = (try? JSONEncoder().encode(resp)) ?? Data()
                out.append(0x0A)
                writeAll(c, out)
                close(c)
            }
        }
    }
}

/// 命令行这边：连上 App，发一个请求，等回答。
public enum ControlClient {
    public struct NotRunning: Error {}

    public static func send(_ req: ControlRequest, timeout: Int = 180) throws -> ControlResponse {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        defer { close(fd) }
        var addr = makeAddress(Control.socketPath)
        let ok = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard ok == 0 else { throw NotRunning() }
        setTimeout(fd, timeout)
        var body = try JSONEncoder().encode(req)
        body.append(0x0A)
        writeAll(fd, body)
        let line = readLine(fd)
        guard !line.isEmpty else { throw VDRecError("VDRec 没有回答（\(timeout) 秒超时）") }
        return try JSONDecoder().decode(ControlResponse.self, from: line)
    }
}
