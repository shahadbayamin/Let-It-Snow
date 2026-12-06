// Let It Snow — snow that falls over your Mac desktop and piles up on windows and the Dock.
// Works on Intel and Apple Silicon. Build with ./build.sh

import Cocoa
import ApplicationServices

// MARK: - Settings

enum Intensity: Int, CaseIterable {
    case light, normal, blizzard
    var title: String { ["خفيف", "عادي", "عاصفة ثلجية"][rawValue] }
    var rate: Double { [20.0, 55.0, 140.0][rawValue] }   // flakes per second
}

let windowPileMax: CGFloat = 40     // how tall snow can get on a window
let dockPileMax: CGFloat = 60       // how tall snow can get on the Dock
let landAmount: CGFloat = 1.2       // how much each flake adds (bigger = piles up faster)

// MARK: - Model

struct Flake {
    var x: CGFloat
    var y: CGFloat
    var vy: CGFloat      // fall speed (points/sec)
    var vx: CGFloat
    var r: CGFloat
    var phase: CGFloat
    var alpha: CGFloat
    var px: CGFloat = 0  // extra push (from the mouse), decays over time
    var py: CGFloat = 0
}

/// A pile of snow sitting on top of a surface (a window's top edge, or the Dock).
final class Pile {
    let colWidth: CGFloat = 3
    let originX: CGFloat
    let topY: CGFloat
    let maxHeight: CGFloat
    var heights: [CGFloat]
    var visible: [Bool]

    init(x: CGFloat, topY: CGFloat, width: CGFloat, maxHeight: CGFloat) {
        originX = x
        self.topY = topY
        self.maxHeight = maxHeight
        let n = max(1, Int(width / colWidth))
        heights = Array(repeating: 0, count: n)
        visible = Array(repeating: true, count: n)
    }

    var width: CGFloat { CGFloat(heights.count) * colWidth }

    func column(for x: CGFloat) -> Int? {
        let i = Int(floor((x - originX) / colWidth))
        return (i >= 0 && i < heights.count) ? i : nil
    }

    func colX(_ i: Int) -> CGFloat { originX + (CGFloat(i) + 0.5) * colWidth }

    func surfaceY(_ c: Int) -> CGFloat { topY + heights[c] }

    /// Rounded ends: snow can't stack high right at the edge.
    func cap(_ i: Int) -> CGFloat {
        let e = min(i, heights.count - 1 - i)
        return min(maxHeight, CGFloat(e + 1) * 1.8)
    }

    func add(at col: Int, amount: CGFloat) {
        var c = col
        heights[c] = min(cap(c), heights[c] + amount)
        // Let snow slide to lower neighbours so it settles naturally.
        for _ in 0..<10 {
            let l = c - 1, r = c + 1
            var target = -1
            if l >= 0, heights[c] - heights[l] > 2 { target = l }
            if r < heights.count, heights[c] - heights[r] > 2,
               target < 0 || heights[r] < heights[l] { target = r }
            if target < 0 { break }
            let d = (heights[c] - heights[target]) / 2
            heights[c] -= d
            heights[target] = min(cap(target), heights[target] + d)
            c = target
        }
    }

    /// Copy the snow from an older pile on the same surface (used when the Dock gets longer/shorter).
    func transfer(from old: Pile) {
        for i in heights.indices {
            if let c = old.column(for: colX(i)) { heights[i] = min(cap(i), old.heights[c]) }
        }
    }

    func updateMask(occluders: [CGRect]) {
        for i in heights.indices {
            let pt = CGPoint(x: colX(i), y: topY + 1)
            visible[i] = !occluders.contains { $0.contains(pt) }
        }
    }

    func melt(_ amount: CGFloat) {
        for i in heights.indices { heights[i] = max(0, heights[i] - amount) }
    }

    func addPath(to ctx: CGContext) {
        let n = heights.count
        var i = 0
        while i < n {
            guard visible[i], heights[i] > 0.3 else { i += 1; continue }
            let start = i
            ctx.move(to: CGPoint(x: originX + CGFloat(start) * colWidth, y: topY))
            while i < n, visible[i], heights[i] > 0.3 {
                ctx.addLine(to: CGPoint(x: colX(i), y: topY + heights[i]))
                i += 1
            }
            ctx.addLine(to: CGPoint(x: originX + CGFloat(i) * colWidth, y: topY))
            ctx.closePath()
        }
    }
}

// MARK: - Dock position (needs Accessibility permission)

func primaryHeight() -> CGFloat { NSScreen.screens.first?.frame.height ?? 0 }

func dockFrame() -> CGRect? {
    guard AXIsProcessTrusted(),
          let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first
    else { return nil }
    let app = AXUIElementCreateApplication(dock.processIdentifier)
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
              let pv = posRef, let sv = sizeRef else { continue }
        var pos = CGPoint.zero
        var size = CGSize.zero
        AXValueGetValue(pv as! AXValue, .cgPoint, &pos)
        AXValueGetValue(sv as! AXValue, .cgSize, &size)
        return CGRect(x: pos.x, y: primaryHeight() - pos.y - size.height, width: size.width, height: size.height)
    }
    return nil
}

// MARK: - View

final class SnowView: NSView {
    var flakes: [Flake] = []
    var piles: [Int: Pile] = [:]
    var pileFrames: [Int: CGRect] = [:]
    var ground: Pile?
    var groundIsDock = false
    var intensity: Intensity = .normal
    var paused = false

    private var accumulator: Double = 0
    private var lastTick = CACurrentMediaTime()
    private var lastScan: CFTimeInterval = 0
    private var time: CGFloat = 0
    private var mouse = NSEvent.mouseLocation
    private var mouseVel = CGPoint.zero
    private let myPID = Int(ProcessInfo.processInfo.processIdentifier)
    private let maxFlakes = 3000

    override var isFlipped: Bool { false }
    override var isOpaque: Bool { false }

    private var allPiles: [Pile] {
        var a = Array(piles.values)
        if let g = ground { a.append(g) }
        return a
    }

    @objc func tick() {
        let now = CACurrentMediaTime()
        let dt = CGFloat(min(0.1, now - lastTick))
        lastTick = now
        time += dt

        let m = NSEvent.mouseLocation
        if dt > 0 {
            let v = CGPoint(x: (m.x - mouse.x) / dt, y: (m.y - mouse.y) / dt)
            mouseVel = CGPoint(x: mouseVel.x * 0.5 + v.x * 0.5, y: mouseVel.y * 0.5 + v.y * 0.5)
        }
        mouse = m

        if now - lastScan > 0.25 { lastScan = now; scanWindows() }
        if paused {
            for p in allPiles { p.melt(4 * dt) }
        } else {
            spawn(dt)
        }
        sweepWithMouse()
        step(dt)
        needsDisplay = true
    }

    func clearAll() {
        flakes.removeAll()
        for p in allPiles { p.melt(.greatestFiniteMagnitude) }
    }

    func resetGround() { ground = nil }

    // Find the other apps' windows and keep a pile on top of each one.
    private func scanWindows() {
        let H = primaryHeight()
        var wins: [(id: Int, frame: CGRect)] = []

        if let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                 kCGNullWindowID) as? [[String: Any]] {
            for w in list {
                guard (w[kCGWindowLayer as String] as? Int) == 0,
                      let pid = w[kCGWindowOwnerPID as String] as? Int, pid != myPID,
                      let num = w[kCGWindowNumber as String] as? Int,
                      let bd = w[kCGWindowBounds as String] as? NSDictionary,
                      let r = CGRect(dictionaryRepresentation: bd as CFDictionary)
                else { continue }
                if let a = w[kCGWindowAlpha as String] as? Double, a < 0.1 { continue }
                if r.width < 80 || r.height < 40 { continue }
                wins.append((num, CGRect(x: r.minX, y: H - r.maxY, width: r.width, height: r.height)))
            }
        }

        var current: [Int: CGRect] = [:]
        for w in wins { current[w.id] = w.frame }

        // Window moved, resized or closed → its snow falls off.
        for (id, p) in piles {
            if let f = current[id], let old = pileFrames[id],
               abs(f.minX - old.minX) < 0.5, abs(f.maxY - old.maxY) < 0.5, abs(f.width - old.width) < 0.5 {
                continue
            }
            release(p)
            piles[id] = nil
            pileFrames[id] = nil
        }

        for w in wins where piles[w.id] == nil && w.frame.maxY < bounds.height - 30 {
            piles[w.id] = Pile(x: w.frame.minX, topY: w.frame.maxY, width: w.frame.width, maxHeight: windowPileMax)
            pileFrames[w.id] = w.frame
        }

        for (i, w) in wins.enumerated() {
            piles[w.id]?.updateMask(occluders: wins[0..<i].map { $0.frame })
        }

        // Ground: on top of the Dock, exactly as long as the Dock.
        if let d = dockFrame(), d.width > d.height, d.maxY > 4, d.minY < 200 {
            let same = ground.map { groundIsDock && abs($0.topY - d.maxY) < 0.5 &&
                                    abs($0.originX - d.minX) < 0.5 && abs($0.width - d.width) < 3 } ?? false
            if !same {
                let newPile = Pile(x: d.minX, topY: d.maxY, width: d.width, maxHeight: dockPileMax)
                if let old = ground, groundIsDock, abs(old.topY - d.maxY) < 0.5 {
                    newPile.transfer(from: old)          // Dock just got longer/shorter: keep the snow
                } else if let old = ground {
                    release(old)
                }
                ground = newPile
                groundIsDock = true
            }
            ground?.updateMask(occluders: [])           // the Dock is in front of windows
        } else {
            // No Accessibility permission (or Dock hidden/on the side): use the bottom of the screen.
            if let screen = window?.screen ?? NSScreen.screens.first {
                let gy = screen.visibleFrame.minY - screen.frame.minY
                if ground == nil || groundIsDock || abs(ground!.topY - gy) > 0.5 {
                    if let old = ground { release(old) }
                    ground = Pile(x: 0, topY: gy, width: bounds.width, maxHeight: dockPileMax)
                    groundIsDock = false
                }
            }
            ground?.updateMask(occluders: wins.map { $0.frame })
        }
    }

    /// Brush snow off piles when the mouse moves through it.
    private func sweepWithMouse() {
        let speed = hypot(mouseVel.x, mouseVel.y)
        guard speed > 60 else { return }
        for p in allPiles {
            guard mouse.y > p.topY - 6,
                  mouse.x + 20 >= p.originX, mouse.x - 20 <= p.originX + p.width else { continue }
            let last = p.heights.count - 1
            let c0 = max(0, min(last, Int(floor((mouse.x - 20 - p.originX) / p.colWidth))))
            let c1 = max(0, min(last, Int(floor((mouse.x + 20 - p.originX) / p.colWidth))))
            guard c0 <= c1 else { continue }
            for c in c0...c1 {
                let h = p.heights[c]
                guard p.visible[c], h > 0.5, mouse.y < p.topY + h + 12 else { continue }
                let take = min(h, h * 0.6 + 1)
                p.heights[c] -= take
                for _ in 0..<(Int(take / 1.5) + 1) where flakes.count < maxFlakes {
                    flakes.append(Flake(
                        x: p.colX(c) + .random(in: -1.5...1.5),
                        y: p.topY + .random(in: 0...max(1, h)) + 2,
                        vy: .random(in: 40...90),
                        vx: .random(in: -10...10),
                        r: .random(in: 1.2...2.4),
                        phase: .random(in: 0...(2 * .pi)),
                        alpha: 0.95,
                        px: mouseVel.x * 0.5 + .random(in: -40...40),
                        py: abs(mouseVel.y) * 0.25 + .random(in: 60...160)))
                }
            }
        }
    }

    private func release(_ p: Pile) {
        var count = 0
        for (i, h) in p.heights.enumerated() where h > 0.5 && p.visible[i] {
            for _ in 0..<(Int(h / 2.5) + 1) {
                if count >= 500 || flakes.count >= maxFlakes { return }
                count += 1
                flakes.append(Flake(
                    x: p.originX + CGFloat(i) * p.colWidth + .random(in: 0...p.colWidth),
                    y: p.topY + .random(in: 0...h),
                    vy: .random(in: 60...160),
                    vx: .random(in: -20...20),
                    r: .random(in: 1.2...2.4),
                    phase: .random(in: 0...(2 * .pi)),
                    alpha: 0.95))
            }
        }
    }

    private func spawn(_ dt: CGFloat) {
        accumulator += intensity.rate * Double(dt)
        while accumulator >= 1 {
            accumulator -= 1
            guard flakes.count < maxFlakes else { continue }
            let r = CGFloat.random(in: 1.0...3.2)
            flakes.append(Flake(
                x: .random(in: -40...(bounds.width + 40)),
                y: bounds.height + 5,
                vy: 25 + r * 18 + .random(in: 0...15),
                vx: .random(in: -8...8),
                r: r,
                phase: .random(in: 0...(2 * .pi)),
                alpha: .random(in: 0.55...1)))
        }
    }

    private func step(_ dt: CGFloat) {
        let wind = sin(time * 0.15) * 18
        let surfaces = allPiles
        let decay = exp(-2.5 * dt)
        let pushRadius: CGFloat = 70
        var i = 0
        while i < flakes.count {
            var f = flakes[i]
            let prevY = f.y

            // Mouse pushes nearby flakes away.
            let dx = f.x - mouse.x, dy = f.y - mouse.y
            let d2 = dx * dx + dy * dy
            if d2 < pushRadius * pushRadius {
                let d = max(4, sqrt(d2))
                let k = (1 - d / pushRadius) * 900 * dt
                f.px += dx / d * k + mouseVel.x * 0.08 * (1 - d / pushRadius)
                f.py += dy / d * k + mouseVel.y * 0.08 * (1 - d / pushRadius)
            }
            f.px *= decay
            f.py *= decay

            f.phase += dt * 1.7
            f.x += (f.vx + wind + sin(f.phase) * 5 * f.r + f.px) * dt
            f.y += (f.py - f.vy) * dt

            var best: (pile: Pile, col: Int, s: CGFloat)?
            if f.y < prevY {
                for p in surfaces {
                    guard let c = p.column(for: f.x), p.visible[c] else { continue }
                    let s = p.surfaceY(c)
                    if prevY >= s && f.y <= s, best == nil || s > best!.s { best = (p, c, s) }
                }
            }
            if let b = best { b.pile.add(at: b.col, amount: f.r * landAmount) }

            if best != nil || f.y < -10 || f.x < -60 || f.x > bounds.width + 60 || f.y > bounds.height + 200 {
                flakes.swapAt(i, flakes.count - 1)
                flakes.removeLast()
            } else {
                flakes[i] = f
                i += 1
            }
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)

        // Piles
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -1), blur: 3,
                      color: NSColor(white: 0.2, alpha: 0.35).cgColor)
        ctx.setFillColor(red: 0.98, green: 0.99, blue: 1, alpha: 0.97)
        for p in allPiles { p.addPath(to: ctx) }
        ctx.fillPath()
        ctx.restoreGState()

        // Flakes (faint shadow so they show on white windows too)
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: 2, color: NSColor(white: 0.3, alpha: 0.45).cgColor)
        for f in flakes {
            ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: f.alpha)
            ctx.fillEllipse(in: CGRect(x: f.x - f.r, y: f.y - f.r, width: f.r * 2, height: f.r * 2))
        }
        ctx.restoreGState()
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    var window: NSWindow!
    var snow: SnowView!
    var statusItem: NSStatusItem!
    var pauseItem: NSMenuItem!
    var dockItem: NSMenuItem!
    var timer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Accessibility lets the snow sit on the Dock (it still snows without it).
        // After a rebuild macOS keeps a stale "on" entry for the old copy, so clear it and ask afresh.
        if !AXIsProcessTrusted() {
            resetAccessibilityEntry()
            let opts = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(opts)
        }

        let screen = NSScreen.screens.first!
        window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true          // clicks go right through the snow
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.overlayWindow)))
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]

        snow = SnowView(frame: CGRect(origin: .zero, size: screen.frame.size))
        snow.wantsLayer = true
        window.contentView = snow
        window.setFrame(screen.frame, display: true)
        window.orderFrontRegardless()

        let t = Timer(timeInterval: 1.0 / 30, target: snow!, selector: #selector(SnowView.tick),
                      userInfo: nil, repeats: true)
        RunLoop.main.add(t, forMode: .common)
        timer = t

        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        setupMenu()
    }

    @objc func screensChanged() {
        guard let screen = NSScreen.screens.first else { return }
        window.setFrame(screen.frame, display: true)
        snow.frame = CGRect(origin: .zero, size: screen.frame.size)
        snow.resetGround()
    }

    /// A big snowflake drawn to fit fully inside the menu bar (never cut off).
    func menuBarIcon() -> NSImage {
        let side = max(16, NSStatusBar.system.thickness - 4)   // ~18–20 pt depending on the Mac
        let canvas = NSSize(width: side, height: side)
        let img = NSImage(size: canvas, flipped: false) { rect in
            let config = NSImage.SymbolConfiguration(pointSize: 64, weight: .semibold)
            if let sym = NSImage(systemSymbolName: "snowflake", accessibilityDescription: "Let It Snow")?
                .withSymbolConfiguration(config) {
                // Scale the symbol to fit the square, keeping its shape.
                let s = sym.size
                let k = min(rect.width / s.width, rect.height / s.height)
                let w = s.width * k, h = s.height * k
                sym.draw(in: NSRect(x: (rect.width - w) / 2, y: (rect.height - h) / 2, width: w, height: h))
            } else {
                let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: side * 0.9)]
                let str = NSAttributedString(string: "❄︎", attributes: attrs)
                let sz = str.size()
                str.draw(at: NSPoint(x: (rect.width - sz.width) / 2, y: (rect.height - sz.height) / 2))
            }
            return true
        }
        img.isTemplate = true            // follows the menu bar colour (light/dark)
        img.accessibilityDescription = "Let It Snow"
        return img
    }

    func setupMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: 30)
        if let button = statusItem.button {
            button.image = menuBarIcon()
            button.imagePosition = .imageOnly
            button.imageScaling = .scaleProportionallyDown
        }
        let menu = NSMenu()

        for it in Intensity.allCases {
            let mi = NSMenuItem(title: it.title, action: #selector(setIntensity(_:)), keyEquivalent: "")
            mi.tag = it.rawValue
            mi.target = self
            mi.state = (it == snow.intensity) ? .on : .off
            menu.addItem(mi)
        }
        menu.addItem(.separator())

        pauseItem = NSMenuItem(title: "إيقاف الثلج (يذوب)", action: #selector(togglePause), keyEquivalent: "p")
        pauseItem.target = self
        menu.addItem(pauseItem)

        let clear = NSMenuItem(title: "مسح الثلج", action: #selector(clearSnow), keyEquivalent: "c")
        clear.target = self
        menu.addItem(clear)

        menu.addItem(.separator())
        dockItem = NSMenuItem(title: "", action: #selector(fixDockPermission), keyEquivalent: "")
        dockItem.target = self
        menu.addItem(dockItem)
        menu.delegate = self
        refreshDockItem()

        menu.addItem(.separator())
        let quit = NSMenuItem(title: "إنهاء", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        menu.addItem(quit)

        statusItem.menu = menu
    }

    @objc func setIntensity(_ sender: NSMenuItem) {
        guard let it = Intensity(rawValue: sender.tag) else { return }
        snow.intensity = it
        sender.menu?.items.forEach {
            if $0.action == #selector(setIntensity(_:)) { $0.state = ($0.tag == sender.tag) ? .on : .off }
        }
    }

    @objc func togglePause() {
        snow.paused.toggle()
        pauseItem.title = snow.paused ? "تشغيل الثلج" : "إيقاف الثلج (يذوب)"
    }

    @objc func clearSnow() { snow.clearAll() }

    // MARK: Dock permission

    func resetAccessibilityEntry() {
        guard let id = Bundle.main.bundleIdentifier else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        p.arguments = ["reset", "Accessibility", id]
        try? p.run()
        p.waitUntilExit()
    }

    func refreshDockItem() {
        if AXIsProcessTrusted() {
            dockItem.title = "الثلج فوق الـ Dock: شغّال ✓"
            dockItem.isEnabled = false
        } else {
            dockItem.title = "⚠️ الثلج فوق الـ Dock يحتاج إذن، اضغط هنا"
            dockItem.isEnabled = true
        }
    }

    func menuWillOpen(_ menu: NSMenu) { refreshDockItem() }

    @objc func fixDockPermission() {
        resetAccessibilityEntry()
        let opts = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)   // no Dock icon, lives in the menu bar
app.run()
