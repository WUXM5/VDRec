import AppKit
import SwiftUI

/// 更新说明：每一版改了什么，几句大白话。照 AuthBaton 的做法：更新后菜单栏面板顶上提示一行、打开设置时弹出，
/// 关掉才算看过；全新安装不弹；设置里「更新记录…」随时看全部。
struct ReleaseNote: Identifiable {
    struct Item: Identifiable {
        let title: String
        let detail: String
        var id: String { title }
    }
    let version: String
    let month: Int
    let day: Int
    let items: [Item]
    var id: String { version }
    var date: String { "\(month)月\(day)日" }
}

enum Changelog {
    /// 新的在前。每版一到三条：先说改了什么，再说对你有什么用，不写技术细节。
    static let notes: [ReleaseNote] = [
        ReleaseNote(version: "0.2.2", month: 12, day: 4, items: [
            .init(title: "更新后告诉你改了什么",
                  detail: "装好新版本后，菜单栏面板顶上会提示，点开就能看这一版改了什么；设置里的「更新记录」随时能看全部。"),
            .init(title: "录藏着的空间时少动你的指针",
                  detail: "你的指针停在 ego 窗口上时一点不动；不在的话只借半秒左右，马上放回原处。"),
        ]),
        ReleaseNote(version: "0.2.1", month: 12, day: 4, items: [
            .init(title: "ego 的空间总览开着时也能录",
                  detail: "以前总览开着，agent 空间开不成窗口、录不了；现在直接用开着的总览，用完也不替你关。"),
            .init(title: "空间多也找得到",
                  detail: "要录的空间排在总览下面时，会先滚过去再打开。"),
        ]),
        ReleaseNote(version: "0.2.0", month: 12, day: 4, items: [
            .init(title: "自动更新",
                  detail: "每小时检查一次，新版本先在后台下好，装之前问你；录制中不会打扰。"),
            .init(title: "更新后不用重新授权",
                  detail: "换成固定的签名，以后更新，「屏幕录制」「辅助功能」都还在。"),
        ]),
        ReleaseNote(version: "0.1.2", month: 12, day: 4, items: [
            .init(title: "看得到 agent 装好没有",
                  detail: "设置里逐行显示命令行和每个 agent 的说明装好没有。"),
        ]),
        ReleaseNote(version: "0.1.1", month: 12, day: 4, items: [
            .init(title: "按笔记本屏幕的大小录",
                  detail: "窗口默认和这台 Mac 的笔记本屏幕一样大，合盖接外接屏时也一样。"),
        ]),
        ReleaseNote(version: "0.1.0", month: 12, day: 3, items: [
            .init(title: "第一版",
                  detail: "在菜单栏里选 ego 窗口或 agent 空间就能录，ego 画的蒙层和 agent 鼠标都录得到；agent 也能用 vdrec 命令自己录。"),
        ]),
    ]

    /// 按版本号逐段比，"0.10.0" 在 "0.9.3" 之后
    static func compare(_ a: String, _ b: String) -> Int {
        func parts(_ v: String) -> [Int] {
            let n = v.split(separator: ".").prefix(3).map { Int($0.prefix { $0.isNumber }) ?? 0 }
            return n + Array(repeating: 0, count: 3 - n.count)
        }
        for (x, y) in zip(parts(a), parts(b)) where x != y { return x < y ? -1 : 1 }
        return 0
    }

    static func note(_ version: String) -> ReleaseNote? { notes.first { compare($0.version, version) == 0 } }

    /// from 之后、到 to 为止的版本，新的在前；from 不知道时只给 to 这一版
    static func between(_ from: String?, _ to: String) -> [ReleaseNote] {
        notes.filter { n in
            guard compare(n.version, to) <= 0 else { return false }
            guard let from else { return compare(n.version, to) == 0 }
            return compare(n.version, from) > 0
        }
    }
}

@MainActor
final class ChangelogModel: ObservableObject {
    static let shared = ChangelogModel()
    /// 看过的最新版本
    static let seenKey = "changelog.seen"

    enum Shown: Equatable {
        /// 从 from 升上来之后改了什么；from 为 nil：从还没有更新说明的版本（0.2.0、0.2.1）升上来
        case update(from: String?)
        case all
    }
    struct Pending: Equatable { let from: String? }

    let current = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? Changelog.notes[0].version
    /// 更新了、还没看过
    @Published var pending: Pending?
    /// 更新说明窗口里放什么
    @Published var shown: Shown = .all

    func launch() {
        let d = UserDefaults.standard
        if let seen = d.string(forKey: Self.seenKey) {
            settle(from: seen)
        } else if d.object(forKey: "SULastCheckTime") != nil {
            // 还没记过版本、但 Sparkle 查过更新：是从 0.2.0、0.2.1 升上来的，只说这一版
            settle(from: nil)
        } else {
            record()  // 全新安装（或本机自己打的包）只记下版本
        }
    }

    private func settle(from seen: String?) {
        if let seen, Changelog.compare(current, seen) <= 0 { return }  // 重装同一版或降级
        guard !Changelog.between(seen, current).isEmpty else { record(); return }
        pending = Pending(from: seen)
    }

    func showUpdate() {
        if let pending { shown = .update(from: pending.from) }
    }

    func showAll() { shown = .all }

    /// 有人关掉了更新说明，或点了提示条上的 ×：这一版算看过
    func record() {
        pending = nil
        let d = UserDefaults.standard
        if let seen = d.string(forKey: Self.seenKey), Changelog.compare(current, seen) <= 0 { return }
        d.set(current, forKey: Self.seenKey)
    }
}

/// 更新说明窗口
struct ChangelogView: View {
    @ObservedObject private var model = ChangelogModel.shared
    @Environment(\.dismissWindow) private var dismissWindow
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                if let subtitle { Text(subtitle).font(.caption).foregroundStyle(.secondary).monospacedDigit() }
            }
            .padding(.horizontal, 18).padding(.vertical, 14)
            Divider()
            if isUpdate {
                content.padding(18)
            } else {
                ScrollView { content.padding(18) }.frame(height: 300)
            }
            Divider()
            HStack {
                if isUpdate { Button("全部更新记录") { model.showAll() }.buttonStyle(.link) }
                Spacer()
                Button(isUpdate ? "知道了" : "关闭") { dismissWindow(id: "changelog") }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 18).padding(.vertical, 12)
        }
        .frame(width: 400)
        .fixedSize(horizontal: false, vertical: true)
        .focusEffectDisabled()
        .onDisappear { model.record() }
    }

    private var isUpdate: Bool { if case .update = model.shown { true } else { false } }
    private var title: String { isUpdate ? "已更新到 \(model.current)" : "更新记录" }

    private var subtitle: String? {
        switch model.shown {
        case .update(let from):
            let line = [from.map { "从 \($0) 升级" }, Changelog.note(model.current)?.date].compactMap { $0 }.joined(separator: " · ")
            return line.isEmpty ? nil : line
        case .all:
            return "当前 \(model.current)"
        }
    }

    @ViewBuilder private var content: some View {
        VStack(alignment: .leading, spacing: 16) {
            switch model.shown {
            case .update(let from):
                let range = Changelog.between(from, model.current)
                let main = range.first { Changelog.compare($0.version, model.current) == 0 }
                let skipped = range.filter { Changelog.compare($0.version, model.current) != 0 }
                if let main { items(main) }
                if !skipped.isEmpty {
                    DisclosureGroup("之前跳过的 \(skipped.count) 个版本", isExpanded: $expanded) {
                        VStack(alignment: .leading, spacing: 14) {
                            ForEach(skipped) { n in section(n) }
                        }
                        .padding(.top, 8)
                    }
                    .font(.callout)
                }
            case .all:
                ForEach(Changelog.notes) { n in section(n) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func section(_ n: ReleaseNote) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(n.version) · \(n.date)").font(.callout.weight(.semibold)).foregroundStyle(.secondary).monospacedDigit()
            items(n)
        }
    }

    private func items(_ n: ReleaseNote) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(n.items) { item in
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).font(.body.weight(.semibold))
                    Text(item.detail).font(.callout).foregroundStyle(.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// 菜单栏面板顶上的一行：更新后、看过之前一直在。点开看这一版改了什么，× 算看过。
struct ChangelogHint: View {
    @ObservedObject private var model = ChangelogModel.shared
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if model.pending != nil {
            HStack(spacing: 4) {
                Button {
                    model.showUpdate()
                    NSApp.activate()
                    openWindow(id: "changelog")
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.up.circle")
                        Text("已更新到 \(model.current)，看看改了什么").lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Button { model.record() } label: { Image(systemName: "xmark") }
                    .buttonStyle(.borderless)
                    .help("不看了")
            }
            .font(.callout)
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.accentColor.opacity(0.12)))
        }
    }
}
