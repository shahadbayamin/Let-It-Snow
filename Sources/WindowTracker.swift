// Finds where the other apps' windows and the Dock are, in global screen coordinates
// (origin at the bottom-left of the main screen, y going up, like the rest of AppKit).

import Cocoa
import ApplicationServices

final class WindowTracker {
    struct Win {
        let id: Int
        let frame: CGRect
    }

    /// On-screen windows of other apps, front to back.
    private(set) var windows: [Win] = []
    /// The Dock's icon strip, when Accessibility access is granted and the Dock is visible.
    private(set) var dock: CGRect?

    private let myPID = Int(ProcessInfo.processInfo.processIdentifier)

    static var mainScreenHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }

    func scanWindows() {
        let h = WindowTracker.mainScreenHeight
        var found: [Win] = []
        let opts: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        if let list = CGWindowListCopyWindowInfo(opts, kCGNullWindowID) as? [[String: Any]] {
            for w in list {
                guard (w[kCGWindowLayer as String] as? Int) == 0,
                      let pid = w[kCGWindowOwnerPID as String] as? Int, pid != myPID,
                      let num = w[kCGWindowNumber as String] as? Int,
                      let bd = w[kCGWindowBounds as String] as? NSDictionary,
                      let r = CGRect(dictionaryRepresentation: bd as CFDictionary)
                else { continue }
                if let a = w[kCGWindowAlpha as String] as? Double, a < 0.1 { continue }
                if r.width < 80 || r.height < 40 { continue }
                // CoreGraphics measures from the top-left of the main screen; flip it.
                found.append(Win(id: num, frame: CGRect(x: r.minX, y: h - r.maxY, width: r.width, height: r.height)))
            }
        }
        windows = found
    }

    func scanDock() {
        dock = WindowTracker.readDockFrame()
    }

    /// Reads the Dock's icon strip through the Accessibility API.
    private static func readDockFrame() -> CGRect? {
        guard AXIsProcessTrusted(),
              let dockApp = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first
        else { return nil }
        let app = AXUIElementCreateApplication(dockApp.processIdentifier)
        var childrenRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXChildrenAttribute as CFString, &childrenRef) == .success,
              let children = childrenRef as? [AXUIElement] else { return nil }
        for child in children {
            var roleRef: CFTypeRef?
            AXUIElementCopyAttributeValue(child, kAXRoleAttribute as CFString, &roleRef)
            guard (roleRef as? String) == (kAXListRole as String) else { continue }
            var posRef: CFTypeRef?
            var sizeRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(child, kAXPositionAttribute as CFString, &posRef) == .success,
                  AXUIElementCopyAttributeValue(child, kAXSizeAttribute as CFString, &sizeRef) == .success,
                  let pv = posRef, let sv = sizeRef,
                  CFGetTypeID(pv) == AXValueGetTypeID(), CFGetTypeID(sv) == AXValueGetTypeID()
            else { continue }
            var pos = CGPoint.zero
            var size = CGSize.zero
            AXValueGetValue(pv as! AXValue, .cgPoint, &pos)
            AXValueGetValue(sv as! AXValue, .cgSize, &size)
            let h = mainScreenHeight
            return CGRect(x: pos.x, y: h - pos.y - size.height, width: size.width, height: size.height)
        }
        return nil
    }
}
