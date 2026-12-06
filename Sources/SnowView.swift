// The snow on one screen: falling flakes, the piles they land on, and drawing them.
// Everything is kept in global screen coordinates; drawing shifts it onto this screen.

import Cocoa

final class SnowView: NSView {
    let screenFrame: CGRect        // this screen, in global coordinates
    let visibleFrame: CGRect       // without the menu bar and Dock

    var intensity: Intensity = .normal
    var paused = false

    private var flakes: [Flake] = []
    private var piles: [Int: Pile] = [:]
    private var pileFrames: [Int: CGRect] = [:]
    private var ground: Pile?
    private var groundIsDock = false
    private var accumulator: Double = 0
    private var time: CGFloat = 0
    private var hasDrawnSomething = false
    private var launchpadPileIDs = Set<Int>()

    /// Pre-drawn flakes, one per size, so each frame is a quick image copy instead of a blur.
    private static let spriteSizes: [CGFloat] = stride(from: 1.0, through: 3.4, by: 0.2).map { CGFloat($0) }
    private static let sprites: [CGImage] = spriteSizes.compactMap { makeSprite(radius: $0) }

    override var isFlipped: Bool { false }
    override var isOpaque: Bool { false }

    init(screen: NSScreen) {
        screenFrame = screen.frame
        visibleFrame = screen.visibleFrame
        super.init(frame: CGRect(origin: .zero, size: screen.frame.size))
        wantsLayer = true
        layer?.drawsAsynchronously = true      // draw off the main thread
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// Nothing falling and no snow lying around: the app can stop its timer.
    var isIdle: Bool {
        flakes.isEmpty && (ground?.isEmpty ?? true) && !piles.values.contains { !$0.isEmpty }
    }

    func clearAll() {
        flakes.removeAll()
        for p in allPiles { p.melt(.greatestFiniteMagnitude) }
        needsDisplay = true
    }

    private var allPiles: [Pile] {
        var a = Array(piles.values)
        if let g = ground { a.append(g) }
        return a
    }

    // MARK: Following windows and the Dock

    func sync(with tracker: WindowTracker) {
        // Everything snow can land on, front to back. While Launchpad is open it covers
        // the windows, so only its icons count (the window piles wait, hidden, until it closes).
        let front: [WindowTracker.Surface] = tracker.launchpadOpen
            ? tracker.launchpadIcons
            : tracker.windows + tracker.desktopIcons
        let hidden: [WindowTracker.Surface] = tracker.launchpadOpen
            ? tracker.windows + tracker.desktopIcons
            : []

        var current: [Int: CGRect] = [:]
        for s in front + hidden { current[s.id] = s.frame }

        // Surface moved, resized or gone → its snow falls off.
        // (Launchpad icons just vanish with Launchpad.)
        for (id, p) in piles {
            if let f = current[id], let old = pileFrames[id],
               abs(f.minX - old.minX) < 0.5, abs(f.maxY - old.maxY) < 0.5, abs(f.width - old.width) < 0.5 {
                continue
            }
            if !(launchpadPileIDs.contains(id) && !tracker.launchpadOpen) { release(p) }
            piles[id] = nil
            pileFrames[id] = nil
            launchpadPileIDs.remove(id)
        }

        // A pile on top of each surface whose top edge is on this screen.
        let menuBarBottom = visibleFrame.maxY
        for s in front where piles[s.id] == nil {
            let top = s.frame.maxY
            // Windows pushed up under the menu bar get no snow; widgets and icons always do.
            let limit = s.kind == .window ? menuBarBottom - 2 : screenFrame.maxY - 20
            guard top > screenFrame.minY + 40, top < limit else { continue }
            let x0 = max(s.frame.minX, screenFrame.minX), x1 = min(s.frame.maxX, screenFrame.maxX)
            let minWidth: CGFloat = s.kind == .window ? 40 : 20
            guard x1 - x0 > minWidth else { continue }
            let maxH = s.kind == .window ? Tuning.windowPileMax : Tuning.iconPileMax
            piles[s.id] = Pile(x: x0, topY: top, width: x1 - x0, maxHeight: maxH)
            pileFrames[s.id] = s.frame
            if s.kind == .launchpadIcon { launchpadPileIDs.insert(s.id) }
        }

        // Hide snow that's behind something in front of it.
        if tracker.launchpadOpen {
            for s in hidden { piles[s.id]?.updateMask(occluders: [screenFrame]) }
            for s in front { piles[s.id]?.updateMask(occluders: []) }
        } else {
            let windowFrames = tracker.windows.map { $0.frame }
            for (i, s) in tracker.windows.enumerated() {
                piles[s.id]?.updateMask(occluders: Array(windowFrames[0..<i]))
            }
            for s in tracker.desktopIcons {           // desktop icons sit behind every window
                piles[s.id]?.updateMask(occluders: windowFrames)
            }
        }

        syncGround(dock: tracker.dock, windows: tracker.windows)
    }

    private func syncGround(dock: CGRect?, windows: [WindowTracker.Surface]) {
        if let d = dock, d.width > d.height,
           screenFrame.contains(CGPoint(x: d.midX, y: d.midY)),
           d.maxY < screenFrame.minY + 250 {
            // Snow sits on the Dock, exactly as long as the Dock.
            let same = ground.map { groundIsDock && abs($0.topY - d.maxY) < 0.5 &&
                                    abs($0.originX - d.minX) < 0.5 && abs($0.width - d.width) < 3 } ?? false
            if !same {
                let newPile = Pile(x: d.minX, topY: d.maxY, width: d.width, maxHeight: Tuning.groundPileMax)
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
            // No Dock here (another screen, hidden Dock, Dock on the side, or no permission):
            // snow piles up along the bottom of the screen.
            let gy = visibleFrame.minY
            if ground == nil || groundIsDock || abs(ground!.topY - gy) > 0.5 {
                if let old = ground { release(old) }
                ground = Pile(x: screenFrame.minX, topY: gy, width: screenFrame.width, maxHeight: Tuning.groundPileMax)
                groundIsDock = false
            }
            ground?.updateMask(occluders: windows.map { $0.frame })
        }
    }

    // MARK: Simulation

    /// Advances the snow by `dt` seconds. The mouse is in global coordinates.
    func step(dt: CGFloat, mouse: CGPoint, mouseVel: CGPoint) {
        time += dt
        if paused {
            for p in allPiles { p.melt(4 * dt) }
        } else {
            spawn(dt)
        }
        if screenFrame.insetBy(dx: -80, dy: -80).contains(mouse) {
            sweep(mouse: mouse, mouseVel: mouseVel)
        }
        move(dt, mouse: mouse, mouseVel: mouseVel)

        // Only redraw when there's something to show (or something to erase).
        let idle = isIdle
        if !idle || hasDrawnSomething { needsDisplay = true }
        hasDrawnSomething = !idle
    }

    private func spawn(_ dt: CGFloat) {
        accumulator += intensity.rate * Double(dt)
        while accumulator >= 1 {
            accumulator -= 1
            guard flakes.count < Tuning.maxFlakesPerScreen else { continue }
            let r = CGFloat.random(in: 1.0...3.2)
            flakes.append(Flake(
                x: .random(in: (screenFrame.minX - 40)...(screenFrame.maxX + 40)),
                y: screenFrame.maxY + 5,
                vy: 25 + r * 18 + .random(in: 0...15),
                vx: .random(in: -8...8),
                r: r,
                phase: .random(in: 0...(2 * .pi)),
                alpha: .random(in: 0.55...1)))
        }
    }

    /// Brush snow off piles when the mouse moves through it.
    private func sweep(mouse: CGPoint, mouseVel: CGPoint) {
        guard hypot(mouseVel.x, mouseVel.y) > 60 else { return }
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
                for _ in 0..<(Int(take / 1.5) + 1) where flakes.count < Tuning.maxFlakesPerScreen {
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

    /// Turns a pile back into falling snow (its window moved or closed).
    private func release(_ p: Pile) {
        var count = 0
        for (i, h) in p.heights.enumerated() where h > 0.5 && p.visible[i] {
            for _ in 0..<(Int(h / 2.5) + 1) {
                if count >= 500 || flakes.count >= Tuning.maxFlakesPerScreen { return }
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

    private func move(_ dt: CGFloat, mouse: CGPoint, mouseVel: CGPoint) {
        let wind = sin(time * 0.15) * 18
        let surfaces = allPiles
        let decay = exp(-2.5 * dt)
        let pushRadius: CGFloat = 70
        let bottom = screenFrame.minY - 10
        let left = screenFrame.minX - 60, right = screenFrame.maxX + 60, top = screenFrame.maxY + 200
        var i = 0
        while i < flakes.count {
            var f = flakes[i]
            let prevY = f.y

            // The mouse pushes nearby flakes away.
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

            // Did it land on something?
            var best: (pile: Pile, col: Int, s: CGFloat)?
            if f.y < prevY {
                for p in surfaces {
                    guard let c = p.column(for: f.x), p.visible[c] else { continue }
                    let s = p.surfaceY(c)
                    if prevY >= s && f.y <= s, best == nil || s > best!.s { best = (p, c, s) }
                }
            }
            if let b = best { b.pile.add(at: b.col, amount: f.r * Tuning.landAmount) }

            if best != nil || f.y < bottom || f.x < left || f.x > right || f.y > top {
                flakes.swapAt(i, flakes.count - 1)
                flakes.removeLast()
            } else {
                flakes[i] = f
                i += 1
            }
        }
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)
        ctx.translateBy(x: -screenFrame.minX, y: -screenFrame.minY)   // global → this screen

        // Piles: one filled path with a soft shadow underneath.
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -1), blur: 3,
                      color: NSColor(white: 0.2, alpha: 0.35).cgColor)
        ctx.setFillColor(red: 0.98, green: 0.99, blue: 1, alpha: 0.97)
        for p in allPiles { p.addPath(to: ctx) }
        ctx.fillPath()
        ctx.restoreGState()

        // Flakes: copy the pre-drawn sprite for each size.
        let sprites = SnowView.sprites
        guard !sprites.isEmpty else { return }
        for f in flakes {
            let idx = max(0, min(sprites.count - 1, Int(((f.r - 1.0) / 0.2).rounded())))
            let s = (f.r + 2) * 2                      // sprite includes a small halo
            ctx.setAlpha(f.alpha)
            ctx.draw(sprites[idx], in: CGRect(x: f.x - s / 2, y: f.y - s / 2, width: s, height: s))
        }
        ctx.setAlpha(1)
    }

    /// A white dot with a faint grey halo, so flakes still show up on white windows.
    private static func makeSprite(radius r: CGFloat) -> CGImage? {
        let scale: CGFloat = 2
        let side = Int(ceil((r + 2) * 2 * scale))
        guard let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.scaleBy(x: scale, y: scale)
        let c = (r + 2)
        ctx.setShadow(offset: .zero, blur: 2, color: CGColor(gray: 0.3, alpha: 0.45))
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fillEllipse(in: CGRect(x: c - r, y: c - r, width: r * 2, height: r * 2))
        return ctx.makeImage()
    }
}
