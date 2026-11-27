import Foundation

/// One pen report from the tablet, in tablet units. See docs/PROTOCOL.md.
public struct PenSample: Equatable, Sendable {
    /// 0...DecoV2.maxX, increases to the right.
    public var x: Int
    /// 0...DecoV2.maxY, increases toward the user.
    public var y: Int
    /// 0...DecoV2.maxPressure.
    public var pressure: Int
    /// About -60...60. Positive means the top of the pen leans right.
    public var tiltX: Int
    /// About -60...60. Positive means the top of the pen leans toward the user.
    public var tiltY: Int
    /// The tablet's own tip bit. Nib decides tip state from `pressure` instead.
    public var tipBit: Bool
    public var lowerButton: Bool
    public var upperButton: Bool

    public init(x: Int, y: Int, pressure: Int, tiltX: Int = 0, tiltY: Int = 0,
                tipBit: Bool = false, lowerButton: Bool = false, upperButton: Bool = false) {
        self.x = x
        self.y = y
        self.pressure = pressure
        self.tiltX = tiltX
        self.tiltY = tiltY
        self.tipBit = tipBit
        self.lowerButton = lowerButton
        self.upperButton = upperButton
    }
}

public enum TabletReport: Equatable, Sendable {
    /// Pen in range, from the vendor interface.
    case pen(PenSample)
    /// Pen in range, but from the standard digitizer interface. The tablet has fallen back
    /// to standard mode (for example after a USB reset) and needs the vendor command again.
    case standardModePen(PenSample)
    /// The pen moved out of sensing range.
    case penLeft
    /// Express key bitmask, bit 0 = top key. 0 means all keys released.
    case keys(UInt8)
    /// The tablet acknowledged a mode command. The value is the mode (4 = vendor, 0 = standard).
    case modeAck(UInt8)
    case unknown
}

/// XP-Pen Deco 01 V2 (USB 28BD:0905) report format, as measured on 2026-11-27.
public enum DecoV2 {
    public static let vendorID = 0x28BD
    public static let productID = 0x0905
    public static let maxX = 50800
    public static let maxY = 31750
    public static let maxPressure = 8191
    public static let unitsPerInch = 5080.0
    public static let expressKeyCount = 8

    /// Output report 2 on the vendor interface. Switches the tablet to vendor mode.
    public static let vendorModeCommand: [UInt8] = [0x02, 0xB0, 0x04, 0, 0, 0, 0, 0, 0, 0]
    /// Returns the tablet to standard mode, where macOS drives it as a basic pointer.
    public static let standardModeCommand: [UInt8] = [0x02, 0xB0, 0x00, 0, 0, 0, 0, 0, 0, 0]
    public static let vendorMode: UInt8 = 0x04
    public static let standardMode: UInt8 = 0x00

    static let vendorReportID: UInt8 = 0x02
    static let standardReportID: UInt8 = 0x07
    static let standardMaxXY = 32767

    // Status byte, shared by both report formats.
    static let statusInRange: UInt8 = 0x20
    static let statusTip: UInt8 = 0x01
    static let statusLower: UInt8 = 0x02
    static let statusUpper: UInt8 = 0x04
    static let statusKeys: UInt8 = 0xF0
    static let statusAck: UInt8 = 0xB1

    public static func parse(_ bytes: [UInt8]) -> TabletReport {
        guard bytes.count >= 3 else { return .unknown }
        let status = bytes[1]
        switch bytes[0] {
        case vendorReportID:
            if status == statusKeys { return .keys(bytes[2]) }
            if status == statusAck { return .modeAck(bytes[2]) }
            guard bytes.count >= 10 else { return .unknown }
            guard status & statusInRange != 0 else { return .penLeft }
            return .pen(sample(bytes, status: status, scaleX: 1, scaleY: 1))
        case standardReportID:
            guard bytes.count >= 10 else { return .unknown }
            guard status & statusInRange != 0 else { return .penLeft }
            return .standardModePen(sample(bytes, status: status,
                                           scaleX: Double(maxX) / Double(standardMaxXY),
                                           scaleY: Double(maxY) / Double(standardMaxXY)))
        default:
            return .unknown
        }
    }

    private static func sample(_ b: [UInt8], status: UInt8, scaleX: Double, scaleY: Double) -> PenSample {
        let rawX = Int(b[2]) | Int(b[3]) << 8
        let rawY = Int(b[4]) | Int(b[5]) << 8
        return PenSample(
            x: Int((Double(rawX) * scaleX).rounded()),
            y: Int((Double(rawY) * scaleY).rounded()),
            pressure: Int(b[6]) | Int(b[7]) << 8,
            tiltX: Int(Int8(bitPattern: b[8])),
            tiltY: Int(Int8(bitPattern: b[9])),
            tipBit: status & statusTip != 0,
            lowerButton: status & statusLower != 0,
            upperButton: status & statusUpper != 0
        )
    }
}
