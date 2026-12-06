import AppKit
import CoreGraphics
import CVirtualDisplay

/// 一块看不见的 Retina 虚拟显示器。remove() 或进程退出时消失。
@MainActor
public final class VirtualScreen {
    public let displayID: CGDirectDisplayID
    private var display: CGVirtualDisplay?
    private let serial: UInt32
    /// 在用的序列号。同时有几块虚拟屏时各用一个；用完还回来，只录一段时一直是 1，
    /// 系统按序列号记显示器排列，不会越记越多。
    private static var serials: Set<UInt32> = []

    /// width × height 是点；按 2 倍像素出画面。
    public init(width w: Int, height h: Int) async throws {
        let serial = (UInt32(1)...).first { !Self.serials.contains($0) }!
        let d = CGVirtualDisplayDescriptor()
        d.setDispatchQueue(DispatchQueue.main)
        d.name = serial == 1 ? "VDRec" : "VDRec \(serial)"
        d.maxPixelsWide = UInt32(w * 2)
        d.maxPixelsHigh = UInt32(h * 2)
        // 按约 220 ppi 报物理尺寸，系统才会把它当 Retina 屏
        d.sizeInMillimeters = CGSize(width: Double(w * 2) / 220 * 25.4, height: Double(h * 2) / 220 * 25.4)
        d.vendorID = 0x7664
        d.productID = 0x7265
        d.serialNum = serial
        guard let vd = CGVirtualDisplay(descriptor: d) else { throw VDRecError(L("建虚拟显示器失败", "Could not create the virtual display")) }
        let s = CGVirtualDisplaySettings()
        s.hiDPI = 1
        s.modes = [CGVirtualDisplayMode(width: UInt(w), height: UInt(h), refreshRate: 60)]
        guard vd.apply(s) else { throw VDRecError(L("虚拟显示器设置分辨率失败", "Could not set the virtual display's resolution")) }
        let id = vd.displayID
        guard await waitUntil(5, { CGDisplayBounds(id).width > 0 }) else { throw VDRecError(L("虚拟显示器没有上线", "The virtual display did not come online")) }
        display = vd
        displayID = id
        self.serial = serial
        Self.serials.insert(serial)
        Self.ensureHiDPI(id, width: w, height: h)
        _ = await waitUntil(3) { CGDisplayCopyDisplayMode(id)?.pixelWidth == w * 2 }
    }

    public var bounds: CGRect { CGDisplayBounds(displayID) }

    public var scale: Double {
        Double(CGDisplayCopyDisplayMode(displayID)?.pixelWidth ?? Int(bounds.width)) / bounds.width
    }

    public func remove() {
        guard display != nil else { return }
        display = nil
        Self.serials.remove(serial)
    }

    /// 这块屏上菜单栏的高度。系统给每块屏幕都画菜单栏（「显示器具有单独的空间」开着，默认如此）时，顶上那一条放不了窗口。
    /// AppKit 要过一会儿才知道新屏幕，等不到就当没有菜单栏。
    public func menuBarHeight() async -> CGFloat {
        let id = displayID
        var inset: CGFloat = 0
        _ = await waitUntil(3) {
            guard let s = NSScreen.screens.first(where: {
                ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) == id
            }) else { return false }
            inset = s.frame.maxY - s.visibleFrame.maxY
            return true
        }
        return inset
    }

    /// 这台 Mac 内建屏（笔记本屏幕）的大小，单位是点；没有内建屏时为 nil。
    /// 合盖时内建屏不在在线列表里，但 Apple 芯片上它的编号是 1，CGDisplayBounds 仍给出它的分辨率
    /// （2026-12-04 本机合盖实测：编号 1、内建、离线、1512×982）。
    public static func laptopSize() -> CGSize? {
        var n: UInt32 = 0
        CGGetOnlineDisplayList(0, nil, &n)
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(n))
        CGGetOnlineDisplayList(n, &ids, &n)
        for id in ids + [1] where CGDisplayIsBuiltin(id) != 0 {
            let s = CGDisplayBounds(id).size
            if s.width >= 320, s.height >= 240 { return s }
        }
        return nil
    }

    /// 系统没自动选 2 倍模式时，手动切到「w×h 点、2w×2h 像素」那一档。
    static func ensureHiDPI(_ id: CGDirectDisplayID, width w: Int, height h: Int) {
        if let m = CGDisplayCopyDisplayMode(id), m.width == w, m.pixelWidth == w * 2 { return }
        let opts = [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary
        let modes = (CGDisplayCopyAllDisplayModes(id, opts) as? [CGDisplayMode]) ?? []
        guard let m = modes.first(where: { $0.width == w && $0.height == h && $0.pixelWidth == w * 2 }) else { return }
        var cfg: CGDisplayConfigRef?
        CGBeginDisplayConfiguration(&cfg)
        CGConfigureDisplayWithDisplayMode(cfg, id, m, nil)
        CGCompleteDisplayConfiguration(cfg, .forSession)
    }
}
