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
            Image(nsImage: StatusIcon.image(recording: model.recording != nil))
        }
        .menuBarExtraStyle(.window)

        Window("VDRec 设置", id: "settings") {
            SettingsView().environmentObject(model)
        }
        .windowResizability(.contentSize)

        Window("更新说明", id: "changelog") {
            ChangelogView()
        }
        .windowResizability(.contentSize)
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
}

/// 菜单栏图标：平时跟随系统明暗，录制中是红色（模板图会被系统染成单色，所以录制时用非模板图）。
enum StatusIcon {
    static func image(recording: Bool) -> NSImage {
        let name = recording ? "record.circle.fill" : "record.circle"
        var config = NSImage.SymbolConfiguration(pointSize: 15, weight: .regular)
        if recording { config = config.applying(.init(paletteColors: [.systemRed])) }
        let img = NSImage(systemSymbolName: name, accessibilityDescription: recording ? "VDRec 正在录制" : "VDRec")!
            .withSymbolConfiguration(config)!
        img.isTemplate = !recording
        return img
    }
}
