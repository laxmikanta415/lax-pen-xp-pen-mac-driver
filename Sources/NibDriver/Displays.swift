import AppKit
import CoreGraphics

/// The displays the tablet can map to, main display first. The index into `all()` is what
/// `DriverSettings.displayIndex` stores.
public struct DisplayInfo: Equatable, Sendable {
    public let id: CGDirectDisplayID
    public let name: String
    /// Global coordinates in points, origin at the top-left of the main display.
    public let bounds: CGRect
}

public enum Displays {
    public static func all() -> [DisplayInfo] {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &ids, &count) == .success else { return [] }
        let main = CGMainDisplayID()
        let ordered = [main] + ids.prefix(Int(count)).filter { $0 != main }
        let names = Dictionary(NSScreen.screens.compactMap { screen -> (CGDirectDisplayID, String)? in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            else { return nil }
            return (CGDirectDisplayID(number.uint32Value), screen.localizedName)
        }, uniquingKeysWith: { first, _ in first })
        return ordered.map { DisplayInfo(id: $0, name: names[$0] ?? "Display \($0)", bounds: CGDisplayBounds($0)) }
    }

    /// The display for a stored index, falling back to the main display when it is gone.
    public static func bounds(forIndex index: Int) -> CGRect {
        let list = all()
        if list.indices.contains(index) { return list[index].bounds }
        return CGDisplayBounds(CGMainDisplayID())
    }
}
