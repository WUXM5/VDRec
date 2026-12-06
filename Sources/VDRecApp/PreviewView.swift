import AppKit
import SwiftUI
import VDRecKit

/// 预览窗口：实时看一段录制或一块虚拟屏上的画面，只看不能点。录制停了、虚拟屏移除了就自己关。
struct PreviewView: View {
    let id: String
    @EnvironmentObject var m: AppModel
    @Environment(\.dismissWindow) private var dismissWindow
    @State private var preview = Preview()
    @State private var title = ""
    @State private var ratio: CGFloat = 1.6
    @State private var failure: String?

    var body: some View {
        ZStack {
            LayerView(layer: preview.layer, ratio: ratio).aspectRatio(ratio, contentMode: .fit)
            if let failure {
                Label(failure, systemImage: "exclamationmark.triangle").foregroundStyle(.white).padding()
            }
        }
        .frame(minWidth: 320, maxWidth: .infinity, minHeight: 200, maxHeight: .infinity)
        .background(.black)
        .navigationTitle(title)
        .task {
            title = m.recordings.first { $0.id == id }?.target ?? L("虚拟屏 \(id)", "Screen \(id)")
            do {
                let source = try await m.recorder.previewSource(id)
                ratio = source.size.width / source.size.height
                preview.onEnd = { dismissWindow(id: "preview", value: id) }
                try await preview.start(source)
            } catch {
                failure = error.localizedDescription
            }
        }
        .onChange(of: m.recordings.map(\.id) + m.screens.map(\.id)) { _, alive in
            if !alive.contains(id) { dismissWindow(id: "preview", value: id) }
        }
        .onDisappear { preview.stop() }
    }
}

/// 把一个 CALayer 当作视图的内容；窗口一打开就按画面的宽高比定高度，不留黑边。
struct LayerView: NSViewRepresentable {
    let layer: CALayer
    let ratio: CGFloat

    final class Coordinator { var applied: CGFloat = 0 }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.layer = layer
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        let (ratio, state) = (ratio, context.coordinator)
        DispatchQueue.main.async {
            guard let window = view.window, state.applied != ratio else { return }
            state.applied = ratio
            // 内容铺到标题栏底下，能看见的是标题栏以下那一块：按这一块来算，顶边不动
            var frame = window.frame
            let height = (frame.width / ratio).rounded() + frame.height - window.contentLayoutRect.height
            frame.origin.y += frame.height - height
            frame.size.height = height
            window.setFrame(frame, display: true)
        }
    }
}
