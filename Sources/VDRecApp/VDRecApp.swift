import AppKit
import SwiftUI
import VDRecKit

@main
struct VDRecApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel.shared

    var body: some Scene {
        MenuBarExtra {
            MenuView().environmentObject(model)
        } label: {
            Image(nsImage: StatusIcon.image(recording: !model.recordings.isEmpty))
        }
        .menuBarExtraStyle(.window)

        Window(L("VDRec 设置", "VDRec Settings"), id: "settings") {
            SettingsView().environmentObject(model)
        }
        .windowResizability(.contentSize)

        Window(L("更新说明", "What’s New"), id: "changelog") {
            ChangelogView()
        }
        .windowResizability(.contentSize)

        // 预览：每段录制、每块虚拟屏各开各的窗口；只在点了「看画面」时开，下次启动不恢复
        WindowGroup(id: "preview", for: String.self) { $id in
            if let id { PreviewView(id: id).environmentObject(model) }
        }
        .defaultSize(width: 720, height: 480)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated {
            ChangelogModel.shared.launch()
            AppModel.shared.launch()
            AppUpdater.shared.start()
        }
    }

    /// 退出前把在录的停好（视频存完整）、窗口放回原处；不然窗口会被系统随手挪到别的屏上。
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated {
            let recorder = AppModel.shared.recorder
            guard !recorder.idle else { return .terminateNow }
            Task {
                await recorder.shutdown()
                NSApp.reply(toApplicationShouldTerminate: true)
            }
            return .terminateLater
        }
    }
}

/// 菜单栏图标：平时跟随系统明暗，录制中是红色（模板图会被系统染成单色，所以录制时用非模板图）。
enum StatusIcon {
    static func image(recording: Bool) -> NSImage {
        let name = recording ? "record.circle.fill" : "record.circle"
        var config = NSImage.SymbolConfiguration(pointSize: 15, weight: .regular)
        if recording { config = config.applying(.init(paletteColors: [.systemRed])) }
        let img = NSImage(systemSymbolName: name, accessibilityDescription: recording ? L("VDRec 正在录制", "VDRec is recording") : "VDRec")!
            .withSymbolConfiguration(config)!
        img.isTemplate = !recording
        return img
    }
}
