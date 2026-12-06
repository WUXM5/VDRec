import AppKit
import ScreenCaptureKit

/// 预览的画面来源：录制用的同一个过滤器和区域。
public struct PreviewSource {
    public let filter: SCContentFilter
    /// 相对虚拟屏左上角的区域
    public let rect: CGRect
    /// 画面大小（点）
    public let size: CGSize
}

/// 只看不能点的实时画面：另开一路低负担的采集（1 倍像素、每秒 30 帧），和录制互不影响。
public final class Preview: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    /// 画面画在这一层上
    public let layer: CALayer = {
        let l = CALayer()
        l.contentsGravity = .resizeAspect
        l.backgroundColor = NSColor.black.cgColor
        return l
    }()
    /// 画面来源没了（录制停了、虚拟屏移除了）
    public var onEnd: (@MainActor () -> Void)?
    private var stream: SCStream?

    public override init() {}

    @MainActor
    public func start(_ source: PreviewSource) async throws {
        let cfg = SCStreamConfiguration()
        cfg.sourceRect = source.rect
        cfg.width = Int(source.size.width)
        cfg.height = Int(source.size.height)
        cfg.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        cfg.showsCursor = true
        let s = SCStream(filter: source.filter, configuration: cfg, delegate: self)
        try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: .global(qos: .userInteractive))
        try await s.startCapture()
        stream = s
    }

    @MainActor
    public func stop() {
        stream?.stopCapture { _ in }
        stream = nil
    }

    public func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        // 画面没变化时来的是不带图像的帧
        guard type == .screen, let image = CMSampleBufferGetImageBuffer(buffer),
              let surface = CVPixelBufferGetIOSurface(image)?.takeUnretainedValue() else { return }
        nonisolated(unsafe) let frame = surface
        DispatchQueue.main.async { self.layer.contents = frame }
    }

    public func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async { MainActor.assumeIsolated { self.onEnd?() } }
    }
}
