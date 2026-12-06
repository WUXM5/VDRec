import AppKit
import ApplicationServices

/// 辅助功能接口（读、挪、点别的应用的界面）的薄封装。
public enum AX {
    public static func value<T>(_ e: AXUIElement, _ attr: String, as _: T.Type = T.self) -> T? {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(e, attr as CFString, &v) == .success else { return nil }
        return v as? T
    }

    public static func role(_ e: AXUIElement) -> String { value(e, kAXRoleAttribute, as: String.self) ?? "" }
    public static func title(_ e: AXUIElement) -> String { value(e, kAXTitleAttribute, as: String.self) ?? "" }
    public static func text(_ e: AXUIElement) -> String { value(e, kAXValueAttribute, as: String.self) ?? "" }
    public static func children(_ e: AXUIElement) -> [AXUIElement] { value(e, kAXChildrenAttribute, as: [AXUIElement].self) ?? [] }

    public static func frame(_ e: AXUIElement) -> CGRect? {
        guard let pv = value(e, kAXPositionAttribute, as: AXValue.self),
              let sv = value(e, kAXSizeAttribute, as: AXValue.self) else { return nil }
        var p = CGPoint.zero, s = CGSize.zero
        AXValueGetValue(pv, .cgPoint, &p)
        AXValueGetValue(sv, .cgSize, &s)
        return CGRect(origin: p, size: s)
    }

    public static func setFrame(_ e: AXUIElement, _ r: CGRect) {
        var p = r.origin, s = r.size
        AXUIElementSetAttributeValue(e, kAXPositionAttribute as CFString, AXValueCreate(.cgPoint, &p)!)
        AXUIElementSetAttributeValue(e, kAXSizeAttribute as CFString, AXValueCreate(.cgSize, &s)!)
    }

    public static func settable(_ e: AXUIElement, _ attr: String) -> Bool {
        var ok: DarwinBoolean = false
        AXUIElementIsAttributeSettable(e, attr as CFString, &ok)
        return ok.boolValue
    }

    public static func set(_ e: AXUIElement, _ attr: String, _ v: CFTypeRef) {
        AXUIElementSetAttributeValue(e, attr as CFString, v)
    }

    @discardableResult
    public static func press(_ e: AXUIElement) -> Bool {
        AXUIElementPerformAction(e, kAXPressAction as CFString) == .success
    }

    /// 深度优先找所有满足条件的元素；跳过网页内容（很大，也用不到）。
    public static func all(in root: AXUIElement, maxDepth: Int = 40, where pred: (AXUIElement) -> Bool) -> [AXUIElement] {
        var out: [AXUIElement] = []
        func walk(_ e: AXUIElement, _ depth: Int) {
            if pred(e) { out.append(e) }
            guard depth < maxDepth, role(e) != "AXWebArea" else { return }
            for c in children(e) { walk(c, depth + 1) }
        }
        walk(root, 0)
        return out
    }

    public static func first(in root: AXUIElement, where pred: (AXUIElement) -> Bool) -> AXUIElement? {
        all(in: root, where: pred).first
    }
}

/// 每 0.1 秒查一次条件，最多等 seconds 秒。
public func waitUntil(_ seconds: Double, _ cond: () -> Bool) async -> Bool {
    let end = Date().addingTimeInterval(seconds)
    while Date() < end {
        if cond() { return true }
        try? await Task.sleep(nanoseconds: 100_000_000)
    }
    return cond()
}

public struct VDRecError: LocalizedError {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}
