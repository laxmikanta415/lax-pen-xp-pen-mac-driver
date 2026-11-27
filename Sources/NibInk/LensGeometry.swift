import CoreGraphics

/// Which part of a screen capture a zoom lens shows.
public enum LensGeometry {
    /// The capture region (in the captured image's pixels, origin at the bottom-left as Core
    /// Image uses) that a lens of `diameter` points at `zoom` shows around `point`.
    /// - Parameters:
    ///   - point: pen position in global coordinates (points, origin top-left of the main display).
    ///   - screen: the captured display's frame in the same coordinates.
    ///   - imageSize: the captured image's size in pixels.
    public static func cropRect(point: CGPoint, screen: CGRect, imageSize: CGSize, diameter: Double, zoom: Double) -> CGRect {
        guard screen.width > 0, screen.height > 0, zoom > 0 else { return .zero }
        let scale = imageSize.width / screen.width
        let side = min(diameter / zoom * scale, imageSize.width, imageSize.height)
        // Centre on the pen, in pixels from the image's top-left.
        var x = (point.x - screen.minX) * scale - side / 2
        var yFromTop = (point.y - screen.minY) * scale - side / 2
        // Keep the region inside the image near the edges.
        x = min(max(x, 0), imageSize.width - side)
        yFromTop = min(max(yFromTop, 0), imageSize.height - side)
        return CGRect(x: x, y: imageSize.height - yFromTop - side, width: side, height: side)
    }
}
