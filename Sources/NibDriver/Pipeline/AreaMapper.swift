import CoreGraphics

/// Maps tablet units to global screen coordinates (points, origin at the top-left of the main display).
public struct AreaMapper: Equatable, Sendable {
    public private(set) var tabletArea: CGRect
    public private(set) var screen: CGRect

    /// - Parameters:
    ///   - screen: target display bounds in global points.
    ///   - keepAspectRatio: trims the tablet area (centred) so it has the screen's proportions.
    public init(screen: CGRect, keepAspectRatio: Bool,
                tabletSize: CGSize = CGSize(width: DecoV2.maxX, height: DecoV2.maxY)) {
        self.screen = screen
        var area = CGRect(origin: .zero, size: tabletSize)
        if keepAspectRatio, screen.width > 0, screen.height > 0 {
            let screenAspect = screen.width / screen.height
            let tabletAspect = tabletSize.width / tabletSize.height
            if tabletAspect > screenAspect {
                let width = tabletSize.height * screenAspect
                area = CGRect(x: (tabletSize.width - width) / 2, y: 0, width: width, height: tabletSize.height)
            } else {
                let height = tabletSize.width / screenAspect
                area = CGRect(x: 0, y: (tabletSize.height - height) / 2, width: tabletSize.width, height: height)
            }
        }
        tabletArea = area
    }

    /// Screen points per tablet unit on each axis.
    public var pointsPerUnit: CGPoint {
        CGPoint(x: screen.width / tabletArea.width, y: screen.height / tabletArea.height)
    }

    public func clamp(_ point: CGPoint) -> CGPoint {
        CGPoint(x: min(max(point.x, screen.minX), screen.maxX - 1), y: min(max(point.y, screen.minY), screen.maxY - 1))
    }

    /// Tablet coordinates (may be fractional after smoothing) to a screen point, clamped to the screen.
    public func map(x: Double, y: Double) -> CGPoint {
        let fx = min(max((x - tabletArea.minX) / tabletArea.width, 0), 1)
        let fy = min(max((y - tabletArea.minY) / tabletArea.height, 0), 1)
        // Keep the last pixel reachable but never step outside the display.
        return CGPoint(x: screen.minX + fx * (screen.width - 1), y: screen.minY + fy * (screen.height - 1))
    }
}
