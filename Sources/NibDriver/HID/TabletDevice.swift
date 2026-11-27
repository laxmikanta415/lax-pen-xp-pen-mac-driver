import Foundation
import IOKit.hid

/// Finds the Deco 01 V2, takes exclusive control of its pen and vendor interfaces, switches it to
/// vendor mode, and delivers parsed reports. Handles plugging and unplugging while running.
/// Must be used from the main thread: callbacks arrive on the main run loop.
public final class TabletDevice {
    public enum Event {
        case connected
        case disconnected
        /// Something went wrong talking to the tablet. The message is meant for the user.
        case failed(String)
        case report(TabletReport, time: Double)
    }

    private let manager: IOHIDManager
    private let onEvent: (Event) -> Void
    private var interfaces: [Interface] = []
    private var lastVendorCommand: Double = -.infinity

    private final class Interface {
        let device: IOHIDDevice
        let usagePage: Int
        let buffer: UnsafeMutablePointer<UInt8>
        let size: Int
        init(device: IOHIDDevice, usagePage: Int, size: Int) {
            self.device = device
            self.usagePage = usagePage
            self.size = size
            buffer = .allocate(capacity: size)
        }
        deinit { buffer.deallocate() }
    }

    static let digitizerPage = 0x0D
    static let vendorPage = 0xFF0A

    public init(onEvent: @escaping (Event) -> Void) {
        self.onEvent = onEvent
        manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
    }

    deinit { stop() }

    public var isConnected: Bool { interfaces.contains { $0.usagePage == Self.vendorPage } }

    public func start() {
        IOHIDManagerSetDeviceMatching(manager, [
            kIOHIDVendorIDKey: DecoV2.vendorID,
            kIOHIDProductIDKey: DecoV2.productID,
        ] as CFDictionary)
        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { context, _, _, device in
            Unmanaged<TabletDevice>.fromOpaque(context!).takeUnretainedValue().attach(device)
        }, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { context, _, _, device in
            Unmanaged<TabletDevice>.fromOpaque(context!).takeUnretainedValue().detach(device)
        }, context)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        // Opening the manager itself fails for the keyboard interface without Input Monitoring.
        // That interface is not used, so the result is deliberately ignored here and each
        // interface we need is opened (and checked) individually in attach().
        _ = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
    }

    /// Returns the tablet to standard mode (so the pen keeps working as a basic pointer) and
    /// releases it.
    public func stop() {
        if let vendor = interfaces.first(where: { $0.usagePage == Self.vendorPage }) {
            send(DecoV2.standardModeCommand, to: vendor.device, what: "standard-mode")
        }
        for interface in interfaces {
            IOHIDDeviceClose(interface.device, IOOptionBits(kIOHIDOptionsTypeNone))
        }
        interfaces.removeAll()
        IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
    }

    /// Sends the vendor-mode command again. Rate-limited to once per second.
    public func requestVendorMode(now: Double) {
        guard now - lastVendorCommand >= 1 else { return }
        lastVendorCommand = now
        guard let vendor = interfaces.first(where: { $0.usagePage == Self.vendorPage }) else { return }
        send(DecoV2.vendorModeCommand, to: vendor.device, what: "start")
    }

    private func attach(_ device: IOHIDDevice) {
        let page = (IOHIDDeviceGetProperty(device, kIOHIDPrimaryUsagePageKey as CFString) as? Int) ?? -1
        guard page == Self.digitizerPage || page == Self.vendorPage else { return }
        guard !interfaces.contains(where: { $0.device == device }) else { return }

        let result = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeSeizeDevice))
        guard result == kIOReturnSuccess else {
            onEvent(.failed(String(format: "Could not open the tablet (interface 0x%X, error 0x%X). Another tablet driver may be running.",
                                   page, UInt32(bitPattern: result))))
            return
        }
        let size = (IOHIDDeviceGetProperty(device, kIOHIDMaxInputReportSizeKey as CFString) as? Int) ?? 64
        let interface = Interface(device: device, usagePage: page, size: size)
        interfaces.append(interface)

        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDDeviceRegisterInputReportWithTimeStampCallback(device, interface.buffer, size, {
            context, result, _, _, _, report, length, timeStamp in
            guard result == kIOReturnSuccess else { return }
            let me = Unmanaged<TabletDevice>.fromOpaque(context!).takeUnretainedValue()
            let bytes = Array(UnsafeBufferPointer(start: report, count: length))
            me.onEvent(.report(DecoV2.parse(bytes), time: Clock.seconds(fromMachTime: timeStamp)))
        }, context)

        if page == Self.vendorPage {
            send(DecoV2.vendorModeCommand, to: device, what: "start")
            onEvent(.connected)
        }
    }

    private func detach(_ device: IOHIDDevice) {
        let wasConnected = isConnected
        interfaces.removeAll { $0.device == device }
        if wasConnected && !isConnected { onEvent(.disconnected) }
    }

    private func send(_ command: [UInt8], to device: IOHIDDevice, what: String) {
        let result = IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, CFIndex(command[0]), command, command.count)
        if result != kIOReturnSuccess {
            onEvent(.failed(String(format: "The tablet did not accept Lax Pen's %@ command (error 0x%X). Try unplugging it and plugging it back in.",
                                   what, UInt32(bitPattern: result))))
        }
        lastVendorCommand = Clock.now()
    }
}

/// Monotonic seconds, matching HID report timestamps.
public enum Clock {
    private static let timebase: mach_timebase_info_data_t = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return info
    }()

    public static func seconds(fromMachTime time: UInt64) -> Double {
        Double(time) * Double(timebase.numer) / Double(timebase.denom) / 1_000_000_000
    }

    public static func now() -> Double { seconds(fromMachTime: mach_absolute_time()) }
}
