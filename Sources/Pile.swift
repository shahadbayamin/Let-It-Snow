// A falling snowflake, and a pile of snow sitting on top of a surface.

import CoreGraphics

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

/// Snow on a surface (a window's top edge, the Dock, or the bottom of a screen),
/// stored as a row of thin columns. All coordinates are global screen coordinates.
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
    var isEmpty: Bool { !heights.contains { $0 > 0.3 } }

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
