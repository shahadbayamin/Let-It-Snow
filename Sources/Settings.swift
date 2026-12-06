// Let It Snow — snow that falls over your Mac desktop and piles up on windows and the Dock.
// Settings: how much it snows and how high the snow can pile up.

import CoreGraphics

enum Intensity: Int, CaseIterable {
    case light, normal, blizzard
    var title: String { ["خفيف", "عادي", "عاصفة ثلجية"][rawValue] }
    var rate: Double { [20.0, 55.0, 140.0][rawValue] }   // flakes per second, per screen
}

enum Tuning {
    static let windowPileMax: CGFloat = 40     // how tall snow can get on a window
    static let groundPileMax: CGFloat = 60     // how tall snow can get on the Dock / screen bottom
    static let iconPileMax: CGFloat = 16       // snow caps on icons and widgets
    static let landAmount: CGFloat = 1.2       // how much each flake adds (bigger = piles up faster)
    static let maxFlakesPerScreen = 3000
    static let framesPerSecond: Double = 30
    static let windowScanInterval: Double = 0.25
    static let dockScanInterval: Double = 0.3      // also notices Launchpad opening
    static let desktopIconScanInterval: Double = 2.0
}
