// vdrec：命令行入口。把请求转给 VDRec App，由 App 去录（录屏权限记在 App 名下，不是终端）。
import Foundation
import VDRecKit

let usage = """
vdrec：让 VDRec 录 ego lite 的窗口（人和 AI agent 都能用）

  vdrec start (--space 名字 | --space-id N | --window 标题片段) [-o 输出.mp4] [-s laptop|宽x高] [-r 60] [-t 秒] [--cursor]
  vdrec stop      停止，返回视频路径、时长、大小
  vdrec status    是否在录、录的是谁
  vdrec list      屏幕上的 ego 窗口和 ego 的任务空间

结果是一行 JSON，ok 为 false 时退出码是 1。VDRec 没开会自动打开。
--space 指的空间没人在看时，VDRec 会把它开成独立窗口（ego 会被切到前面一秒左右；指针不在 ego 窗口上时会被借去半秒左右再放回）。
不写 -o 时存到 VDRec 设置里的文件夹（默认 ~/Movies/VDRec）。
-s 是窗口大小（点，视频是 2 倍像素）。-s laptop 和这台 Mac 的笔记本屏幕一样大，合盖时也按笔记本屏幕算，
没有内建屏的 Mac 用 1920x1080。不写 -s 用 VDRec 设置里的大小（默认 laptop）。
"""

func json(_ r: ControlResponse) -> String {
    let e = JSONEncoder()
    e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    return String(decoding: (try? e.encode(r)) ?? Data(), as: UTF8.self)
}

func fail(_ msg: String) -> Never {
    print(json(ControlResponse(ok: false, error: msg)))
    exit(1)
}

let args = Array(CommandLine.arguments.dropFirst())
guard let cmd = args.first, ["start", "stop", "status", "list"].contains(cmd) else {
    print(usage)
    exit(["-h", "--help", "help"].contains(args.first ?? "") ? 0 : 2)
}

var req = ControlRequest(cmd: cmd)
var i = 1
func value(_ flag: String) -> String {
    i += 1
    guard i < args.count else { fail("\(flag) 后面缺参数") }
    return args[i]
}
while i < args.count {
    let a = args[i]
    switch a {
    case "--space": req.space = value(a)
    case "--space-id":
        guard let n = Int(value(a)) else { fail("--space-id 要是整数") }
        req.spaceId = n
    case "--window", "-w": req.window = value(a)
    case "-o", "--output":
        req.output = URL(fileURLWithPath: (value(a) as NSString).expandingTildeInPath).absoluteURL.standardizedFileURL.path
    case "-s", "--size": req.size = value(a)
    case "-r", "--fps":
        guard let n = Int(value(a)) else { fail("-r 要是整数") }
        req.fps = n
    case "-t", "--duration":
        guard let d = Double(value(a)), d > 0 else { fail("-t 要是正数") }
        req.duration = d
    case "--cursor": req.cursor = true
    default: fail("不认识的参数 \(a)")
    }
    i += 1
}

/// 自己所在的 VDRec.app（命令行在 VDRec.app/Contents/Helpers/vdrec，可能经 ~/.local/bin 的链接调用）
func appBundle() -> URL? {
    guard let exe = Bundle.main.executableURL?.resolvingSymlinksInPath() else { return nil }
    let app = exe.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    return app.pathExtension == "app" ? app : nil
}

func launchApp() {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    p.arguments = appBundle().map { ["-g", $0.path] } ?? ["-g", "-b", Control.bundleID]
    try? p.run()
    p.waitUntilExit()
}

func send(_ req: ControlRequest) -> ControlResponse {
    do {
        return try ControlClient.send(req)
    } catch is ControlClient.NotRunning {
        launchApp()
        for _ in 0..<60 {
            usleep(250_000)
            if (try? ControlClient.send(ControlRequest(cmd: "status"), timeout: 5)) != nil { break }
        }
        do { return try ControlClient.send(req) } catch is ControlClient.NotRunning {
            fail("打不开 VDRec（装在「应用程序」里了吗？）")
        } catch {
            fail(error.localizedDescription)
        }
    } catch {
        fail(error.localizedDescription)
    }
}

let resp = send(req)
print(json(resp))
exit(resp.ok ? 0 : 1)
