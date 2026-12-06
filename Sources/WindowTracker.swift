// Finds the surfaces snow can land on, in global screen coordinates
// (origin at the bottom-left of the main screen, y going up, like the rest of AppKit):
// app windows, desktop widgets, desktop icons, the Dock, and Launchpad's app icons.

import Cocoa
import ApplicationServices

final class WindowTracker {
    enum Kind { case window, widget, desktopIcon, launchpadIcon }

    struct Surface {
        let id: Int
        let frame: CGRect
        let kind: Kind
    }

    /// Windows and desktop widgets, front to back.
    private(set) var windows: [Surface] = []
    /// Icons on the desktop (they sit behind every window).
    private(set) var desktopIcons: [Surface] = []
    /// Launchpad (or another full-screen Dock view like Mission Control) is showing.
    private(set) var launchpadOpen = false
    /// App and folder icons inside Launchpad.
    private(set) var launchpadIcons: [Surface] = []
    /// The Dock's icon strip, when Accessibility access is granted and the Dock is visible.
    private(set) var dock: CGRect?

    private let myPID = Int(ProcessInfo.processInfo.processIdentifier)

    static var mainScreenHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }

    // MARK: Windows and widgets (no permission needed)

    func scanWindows() {
        let h = WindowTracker.mainScreenHeight
        var found: [Surface] = []
        let opts: CGWindowListOption = [.optionOnScreenOnly]
        guard let list = CGWindowListCopyWindowInfo(opts, kCGNullWindowID) as? [[String: Any]] else { return }
        for w in list {
            guard let layer = w[kCGWindowLayer as String] as? Int,
                  let pid = w[kCGWindowOwnerPID as String] as? Int, pid != myPID,
                  let num = w[kCGWindowNumber as String] as? Int,
                  let bd = w[kCGWindowBounds as String] as? NSDictionary,
                  let r = CGRect(dictionaryRepresentation: bd as CFDictionary)
            else { continue }
            if let a = w[kCGWindowAlpha as String] as? Double, a < 0.1 { continue }

            // CoreGraphics measures from the top-left of the main screen; flip it.
            let frame = CGRect(x: r.minX, y: h - r.maxY, width: r.width, height: r.height)

            if layer == 0 {
                if r.width < 80 || r.height < 40 { continue }
                found.append(Surface(id: num, frame: frame, kind: .window))
            } else if layer < 0, isWidgetHost(pid: pid), r.width < 900, r.height < 900 {
                // Desktop widgets (calendar, battery…) are small windows at desktop level.
                found.append(Surface(id: num, frame: frame.insetBy(dx: 8, dy: 8), kind: .widget))
            }
        }
        windows = found
    }

    private var widgetHostCache: [Int: Bool] = [:]
    private func isWidgetHost(pid: Int) -> Bool {
        if let v = widgetHostCache[pid] { return v }
        let id = NSRunningApplication(processIdentifier: pid_t(pid))?.bundleIdentifier ?? ""
        let v = id == "com.apple.notificationcenterui" || id.hasPrefix("com.apple.widget")
        widgetHostCache[pid] = v
        return v
    }

    // MARK: Dock, Launchpad and desktop icons (need Accessibility)

    func scanDock() {
        guard AXIsProcessTrusted(), let dockApp = runningApp("com.apple.dock") else {
            dock = nil; launchpadOpen = false; launchpadIcons = []
            return
        }
        let app = AXUIElementCreateApplication(dockApp.processIdentifier)
        var stripFrame: CGRect?
        var overlay: AXUIElement?
        for child in children(of: app) {
            if role(of: child) == (kAXListRole as String) {
                if stripFrame == nil { stripFrame = frame(of: child) }
            } else if let f = frame(of: child), f.width > 400, f.height > 300 {
                overlay = child     // Launchpad / Mission Control
            }
        }
        dock = stripFrame
        var icons: [CGRect] = []
        if let o = overlay {
            collectIcons(in: o, depth: 0, into: &icons, roles: ["AXButton", "AXDockItem", "AXImage"])
        }
        // Only treat it as Launchpad when it really shows a grid of icons.
        launchpadOpen = icons.count >= 4
        launchpadIcons = launchpadOpen
            ? icons.map { Surface(id: WindowTracker.iconID($0, salt: 2), frame: $0, kind: .launchpadIcon) }
            : []
    }

    func scanDesktopIcons() {
        guard AXIsProcessTrusted(), let finder = runningApp("com.apple.finder") else {
            desktopIcons = []
            return
        }
        let app = AXUIElementCreateApplication(finder.processIdentifier)
        var icons: [CGRect] = []
        // The desktop is a scroll area of the Finder app (its windows are separate and skipped).
        for child in children(of: app) where role(of: child) == (kAXScrollAreaRole as String) {
            collectIcons(in: child, depth: 0, into: &icons, roles: ["AXImage"])
        }
        desktopIcons = icons.map { Surface(id: WindowTracker.iconID($0, salt: 1), frame: $0, kind: .desktopIcon) }
    }

    /// Walks an Accessibility tree looking for icon-sized elements.
    private func collectIcons(in el: AXUIElement, depth: Int, into out: inout [CGRect], roles: Set<String>) {
        guard depth < 8, out.count < 300 else { return }
        for child in children(of: el) {
            let r = role(of: child)
            if r == (kAXWindowRole as String) { continue }
            if roles.contains(r), let f = frame(of: child),
               f.width >= 30, f.width <= 260, f.height >= 30, f.height <= 260 {
                out.append(f)
                continue
            }
            collectIcons(in: child, depth: depth + 1, into: &out, roles: roles)
        }
    }

    /// A stable id for an icon at a given place (negative, so it never clashes with window numbers).
    private static func iconID(_ f: CGRect, salt: Int) -> Int {
        let x = Int(f.minX.rounded()) & 0xFFFF, y = Int(f.minY.rounded()) & 0xFFFF
        let w = Int(f.width.rounded()) & 0x3FF
        return -(1 + (x | y << 16 | w << 32 | salt << 42))
    }

    // MARK: Accessibility helpers

    private func runningApp(_ bundleID: String) -> NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first
    }

    private func children(of el: AXUIElement) -> [AXUIElement] {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &ref) == .success else { return [] }
        return ref as? [AXUIElement] ?? []
    }

    private func role(of el: AXUIElement) -> String {
        var ref: CFTypeRef?
        AXUIElementCopyAttributeValue(el, kAXRoleAttribute as CFString, &ref)
        return ref as? String ?? ""
    }

    private func frame(of el: AXUIElement) -> CGRect? {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(el, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let pv = posRef, let sv = sizeRef,
              CFGetTypeID(pv) == AXValueGetTypeID(), CFGetTypeID(sv) == AXValueGetTypeID()
        else { return nil }
        var pos = CGPoint.zero
        var size = CGSize.zero
        AXValueGetValue(pv as! AXValue, .cgPoint, &pos)
        AXValueGetValue(sv as! AXValue, .cgSize, &size)
        let h = WindowTracker.mainScreenHeight
        return CGRect(x: pos.x, y: h - pos.y - size.height, width: size.width, height: size.height)
    }
}
