// The app: one see-through snow window per screen, the menu-bar menu, and the timer that drives it all.

import Cocoa
import ApplicationServices

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var windows: [NSWindow] = []
    private var views: [SnowView] = []
    private let tracker = WindowTracker()

    private var statusItem: NSStatusItem!
    private var pauseItem: NSMenuItem!
    private var dockItem: NSMenuItem!

    private var timer: Timer?
    private var intensity: Intensity = .normal
    private var paused = false
    private var screensAsleep = false

    private var lastTick = CACurrentMediaTime()
    private var lastWindowScan: CFTimeInterval = 0
    private var lastDockScan: CFTimeInterval = 0
    private var lastIconScan: CFTimeInterval = 0
    private var mouse = NSEvent.mouseLocation
    private var mouseVel = CGPoint.zero

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Accessibility lets the snow sit on the Dock (it still snows without it).
        // After a rebuild macOS keeps a stale "on" entry for the old copy, so clear it and ask afresh.
        if !AXIsProcessTrusted() {
            resetAccessibilityEntry()
            let opts = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(opts)
        }

        buildWindows()
        setupMenu()
        observeSystem()
        startTimer()
    }

    // MARK: Windows, one per screen

    private func buildWindows() {
        windows.forEach { $0.orderOut(nil) }
        windows.removeAll()
        views.removeAll()

        for screen in NSScreen.screens {
            let w = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            w.isOpaque = false
            w.backgroundColor = .clear
            w.hasShadow = false
            w.ignoresMouseEvents = true          // clicks go right through the snow
            w.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.overlayWindow)))
            w.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
            w.isReleasedWhenClosed = false

            let v = SnowView(screen: screen)
            v.intensity = intensity
            v.paused = paused
            w.contentView = v
            w.setFrame(screen.frame, display: false)
            w.orderFrontRegardless()

            windows.append(w)
            views.append(v)
        }
        lastWindowScan = 0
        lastDockScan = 0
        lastIconScan = 0
    }

    // MARK: Timer (stops whenever there's nothing to do)

    private func startTimer() {
        guard timer == nil, !screensAsleep else { return }
        lastTick = CACurrentMediaTime()
        let t = Timer(timeInterval: 1.0 / Tuning.framesPerSecond, target: self,
                      selector: #selector(tick), userInfo: nil, repeats: true)
        t.tolerance = 0.2 / Tuning.framesPerSecond   // lets macOS group wake-ups to save power
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    @objc private func tick() {
        let now = CACurrentMediaTime()
        let dt = CGFloat(min(0.1, now - lastTick))
        lastTick = now

        let m = NSEvent.mouseLocation
        if dt > 0 {
            let v = CGPoint(x: (m.x - mouse.x) / dt, y: (m.y - mouse.y) / dt)
            mouseVel = CGPoint(x: mouseVel.x * 0.5 + v.x * 0.5, y: mouseVel.y * 0.5 + v.y * 0.5)
        }
        mouse = m

        var rescanned = false
        if now - lastWindowScan > Tuning.windowScanInterval {
            lastWindowScan = now
            tracker.scanWindows()
            rescanned = true
        }
        if now - lastDockScan > Tuning.dockScanInterval {
            lastDockScan = now
            tracker.scanDock()
            rescanned = true
        }
        if now - lastIconScan > Tuning.desktopIconScanInterval {
            lastIconScan = now
            tracker.scanDesktopIcons()
            rescanned = true
        }

        for v in views {
            if rescanned { v.sync(with: tracker) }
            v.step(dt: dt, mouse: mouse, mouseVel: mouseVel)
        }

        // Paused and everything has melted: nothing left to animate.
        if paused && views.allSatisfy({ $0.isIdle }) { stopTimer() }
    }

    private func observeSystem() {
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(self, selector: #selector(sleepNow), name: NSWorkspace.screensDidSleepNotification, object: nil)
        ws.addObserver(self, selector: #selector(sleepNow), name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        ws.addObserver(self, selector: #selector(wakeUp), name: NSWorkspace.screensDidWakeNotification, object: nil)
        ws.addObserver(self, selector: #selector(wakeUp), name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    /// Screen off, locked or another user logged in: stop drawing entirely.
    @objc private func sleepNow() {
        screensAsleep = true
        stopTimer()
    }

    @objc private func wakeUp() {
        screensAsleep = false
        startTimer()
    }

    @objc private func screensChanged() {
        buildWindows()
        startTimer()
    }

    // MARK: Menu bar

    /// A big snowflake drawn to fit fully inside the menu bar (never cut off).
    private func menuBarIcon() -> NSImage {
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

    private func setupMenu() {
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
            mi.state = (it == intensity) ? .on : .off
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

    @objc private func setIntensity(_ sender: NSMenuItem) {
        guard let it = Intensity(rawValue: sender.tag) else { return }
        intensity = it
        views.forEach { $0.intensity = it }
        sender.menu?.items.forEach {
            if $0.action == #selector(setIntensity(_:)) { $0.state = ($0.tag == sender.tag) ? .on : .off }
        }
    }

    @objc private func togglePause() {
        paused.toggle()
        views.forEach { $0.paused = paused }
        pauseItem.title = paused ? "تشغيل الثلج" : "إيقاف الثلج (يذوب)"
        startTimer()   // keep animating while it melts; the timer stops by itself once it's all gone
    }

    @objc private func clearSnow() {
        views.forEach { $0.clearAll() }
    }

    // MARK: Dock permission

    private func resetAccessibilityEntry() {
        guard let id = Bundle.main.bundleIdentifier else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        p.arguments = ["reset", "Accessibility", id]
        try? p.run()
        p.waitUntilExit()
    }

    private func refreshDockItem() {
        if AXIsProcessTrusted() {
            dockItem.title = "الثلج فوق الـ Dock: شغّال ✓"
            dockItem.isEnabled = false
        } else {
            dockItem.title = "⚠️ الثلج فوق الـ Dock يحتاج إذن، اضغط هنا"
            dockItem.isEnabled = true
        }
    }

    func menuWillOpen(_ menu: NSMenu) { refreshDockItem() }

    @objc private func fixDockPermission() {
        resetAccessibilityEntry()
        let opts = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}
