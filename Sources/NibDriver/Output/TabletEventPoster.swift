import AppKit
import CoreGraphics

/// Turns pen frames into macOS tablet and mouse events, the same kind a native tablet driver sends,
/// so apps receive pressure and tilt. Requires the Accessibility permission.
public final class TabletEventPoster {
    private let source: CGEventSource?
    public var settings: DriverSettings

    private var inProximity = false
    private var tipDown = false
    /// Physical side-button state.
    private var lowerPressed = false
    private var upperPressed = false
    /// Side-button state as the system sees it (only stays true in hold mode).
    private var lowerDown = false
    private var upperDown = false
    private var lastFrame: PenFrame?

    /// While on, dragging with the tip down scrolls instead of drawing (grab-and-move).
    public var isPanMode = false
    /// Off during the Tablet Check, so testing the side buttons does not click anything.
    public var sideButtonsEnabled = true
    /// Modifier flags held by express keys, added to every pen event.
    public var extraFlags: CGEventFlags = []
    private var panStroke = false
    private var panLast = CGPoint.zero
    private var panRemainder = CGPoint.zero

    private var clickCount = 0
    private var lastDownTime: Double = -.infinity
    private var lastDownLocation = CGPoint.zero

    // Identifiers apps use to match proximity and pointer events. Any stable values work.
    static let deviceID: Int64 = 0x4E49
    static let pointerTypePen: Int64 = 1 // NX_TABLET_POINTER_PEN
    // device ID, abs X/Y, buttons, tilt X/Y, pressure (NX_TABLET_CAPABILITY_* bits).
    static let capabilities: Int64 = 0x0001 | 0x0002 | 0x0004 | 0x0040 | 0x0080 | 0x0100 | 0x0400

    public init(settings: DriverSettings) {
        self.settings = settings
        source = CGEventSource(stateID: .hidSystemState)
    }

    public func handle(_ frame: PenFrame) {
        if !inProximity {
            postProximity(entering: true)
            inProximity = true
        }

        if frame.tipDown != tipDown {
            tipDown = frame.tipDown
            if tipDown && isPanMode {
                panStroke = true
                panLast = frame.location
                panRemainder = .zero
                postScroll(phase: Self.scrollBegan, delta: .zero)
            } else if !tipDown && panStroke {
                panStroke = false
                postScroll(phase: Self.scrollEnded, delta: .zero)
            } else {
                if tipDown { registerClick(at: frame) }
                post(tipDown ? .leftMouseDown : .leftMouseUp, button: .left, frame: frame)
            }
        }
        if panStroke {
            // The pointer stays put so the same view keeps scrolling.
            let delta = CGPoint(x: frame.location.x - panLast.x, y: frame.location.y - panLast.y)
            panLast = frame.location
            if delta != .zero { postScroll(phase: Self.scrollChanged, delta: delta) }
            lastFrame = frame
            return
        }
        let lowerNow = sideButtonsEnabled && frame.lowerButton
        let upperNow = sideButtonsEnabled && frame.upperButton
        if lowerNow != lowerPressed {
            lowerPressed = lowerNow
            sideButton(pressed: lowerPressed, held: \.lowerDown, down: .rightMouseDown, up: .rightMouseUp,
                       button: .right, frame: frame)
        }
        if upperNow != upperPressed {
            upperPressed = upperNow
            sideButton(pressed: upperPressed, held: \.upperDown, down: .otherMouseDown, up: .otherMouseUp,
                       button: .center, frame: frame)
        }

        if let last = lastFrame, last.location != frame.location || last.pressure != frame.pressure
            || last.tiltX != frame.tiltX || last.tiltY != frame.tiltY {
            postMove(frame)
        } else if lastFrame == nil {
            postMove(frame)
        }
        lastFrame = frame
    }

    /// Releases anything held and tells apps the pen has gone.
    public func leaveProximity() {
        guard inProximity else { return }
        if var frame = lastFrame {
            frame.pressure = 0
            if panStroke {
                panStroke = false
                tipDown = false
                postScroll(phase: Self.scrollEnded, delta: .zero)
            }
            if tipDown { tipDown = false; post(.leftMouseUp, button: .left, frame: frame) }
            if lowerDown { lowerDown = false; post(.rightMouseUp, button: .right, frame: frame) }
            if upperDown { upperDown = false; post(.otherMouseUp, button: .center, frame: frame) }
        }
        postProximity(entering: false)
        inProximity = false
        lowerPressed = false
        upperPressed = false
        lastFrame = nil
    }

    private func sideButton(pressed: Bool, held: ReferenceWritableKeyPath<TabletEventPoster, Bool>,
                            down: CGEventType, up: CGEventType, button: CGMouseButton, frame: PenFrame) {
        if settings.sideButtonsClickOnPress {
            guard pressed else { return }
            self[keyPath: held] = true
            post(down, button: button, frame: frame)
            self[keyPath: held] = false
            post(up, button: button, frame: frame)
        } else {
            self[keyPath: held] = pressed
            post(pressed ? down : up, button: button, frame: frame)
        }
    }

    /// Moves the pointer without any button activity. Used while the pen draws on Nib's own ink layer.
    public func moveCursor(_ frame: PenFrame) {
        if !inProximity {
            postProximity(entering: true)
            inProximity = true
        }
        var hover = frame
        hover.pressure = 0
        hover.tipDown = false
        post(.mouseMoved, button: .left, frame: hover)
        lastFrame = hover
    }

    /// True while a pen stroke is going to an app (tip down outside Nib's ink layer).
    public var isSystemStrokeActive: Bool { tipDown }

    // Scroll phases (kCGScrollPhase*).
    static let scrollBegan: Int64 = 1
    static let scrollChanged: Int64 = 2
    static let scrollEnded: Int64 = 4

    private func postScroll(phase: Int64, delta: CGPoint) {
        panRemainder.x += delta.x
        panRemainder.y += delta.y
        let dx = Int32(panRemainder.x.rounded(.towardZero))
        let dy = Int32(panRemainder.y.rounded(.towardZero))
        panRemainder.x -= Double(dx)
        panRemainder.y -= Double(dy)
        guard phase != Self.scrollChanged || dx != 0 || dy != 0 else { return }
        // Content follows the pen: dragging down moves the page down.
        guard let event = CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 2,
                                  wheel1: dy, wheel2: dx, wheel3: 0) else { return }
        event.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        event.flags = extraFlags
        event.post(tap: .cghidEventTap)
    }

    private func postMove(_ frame: PenFrame) {
        let type: CGEventType
        let button: CGMouseButton
        if tipDown { type = .leftMouseDragged; button = .left }
        else if lowerDown { type = .rightMouseDragged; button = .right }
        else if upperDown { type = .otherMouseDragged; button = .center }
        else { type = .mouseMoved; button = .left }
        post(type, button: button, frame: frame)
    }

    private func registerClick(at frame: PenFrame) {
        let dx = frame.location.x - lastDownLocation.x
        let dy = frame.location.y - lastDownLocation.y
        let close = (dx * dx + dy * dy).squareRoot() <= settings.doubleClickDistance
        clickCount = (frame.time - lastDownTime <= NSEvent.doubleClickInterval && close) ? clickCount + 1 : 1
        lastDownTime = frame.time
        lastDownLocation = frame.location
    }

    private func post(_ type: CGEventType, button: CGMouseButton, frame: PenFrame) {
        guard let event = CGEvent(mouseEventSource: source, mouseType: type,
                                  mouseCursorPosition: frame.location, mouseButton: button) else {
            NSLog("Lax Pen: could not create mouse event of type %d", type.rawValue)
            return
        }
        let pressure = tipDown ? frame.pressure : 0
        event.flags = extraFlags
        event.setIntegerValueField(.mouseEventSubtype, value: Int64(CGEventMouseSubtype.tabletPoint.rawValue))
        event.setDoubleValueField(.mouseEventPressure, value: pressure)
        if type == .leftMouseDown || type == .leftMouseUp || type == .leftMouseDragged {
            event.setIntegerValueField(.mouseEventClickState, value: Int64(max(clickCount, 1)))
        } else if type != .mouseMoved {
            event.setIntegerValueField(.mouseEventClickState, value: 1)
        }
        event.setIntegerValueField(.tabletEventPointX, value: Int64(frame.tabletX.rounded()))
        event.setIntegerValueField(.tabletEventPointY, value: Int64(frame.tabletY.rounded()))
        event.setDoubleValueField(.tabletEventPointPressure, value: pressure)
        event.setDoubleValueField(.tabletEventTiltX, value: frame.tiltX)
        event.setDoubleValueField(.tabletEventTiltY, value: frame.tiltY)
        event.setIntegerValueField(.tabletEventDeviceID, value: Self.deviceID)
        var buttons: Int64 = 0
        if tipDown { buttons |= 1 }
        if lowerDown { buttons |= 2 }
        if upperDown { buttons |= 4 }
        event.setIntegerValueField(.tabletEventPointButtons, value: buttons)
        event.post(tap: .cghidEventTap)
    }

    private func postProximity(entering: Bool) {
        guard let event = CGEvent(source: source) else {
            NSLog("Lax Pen: could not create proximity event")
            return
        }
        event.type = .tabletProximity
        event.setIntegerValueField(.tabletProximityEventEnterProximity, value: entering ? 1 : 0)
        event.setIntegerValueField(.tabletProximityEventPointerType, value: Self.pointerTypePen)
        event.setIntegerValueField(.tabletProximityEventDeviceID, value: Self.deviceID)
        event.setIntegerValueField(.tabletProximityEventCapabilityMask, value: Self.capabilities)
        event.setIntegerValueField(.tabletProximityEventVendorID, value: Int64(DecoV2.vendorID))
        event.setIntegerValueField(.tabletProximityEventTabletID, value: Int64(DecoV2.productID))
        event.setIntegerValueField(.tabletProximityEventPointerID, value: 1)
        event.setIntegerValueField(.tabletProximityEventSystemTabletID, value: 1)
        event.setIntegerValueField(.tabletProximityEventVendorPointerType, value: 0x0802)
        event.setIntegerValueField(.tabletProximityEventVendorPointerSerialNumber, value: 1)
        event.setIntegerValueField(.tabletProximityEventVendorUniqueID, value: 1)
        event.post(tap: .cghidEventTap)
    }
}
