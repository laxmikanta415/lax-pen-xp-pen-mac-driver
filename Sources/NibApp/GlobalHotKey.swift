import Carbon.HIToolbox
import Foundation

/// A system-wide keyboard shortcut (Carbon hot key: works in any app, needs no permission).
final class GlobalHotKey {
    private var ref: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let action: () -> Void
    private let id: EventHotKeyID
    private static var nextID: UInt32 = 1

    /// Returns nil when the shortcut is already taken by another app.
    init?(keyCode: Int, modifiers: Int, action: @escaping () -> Void) {
        self.action = action
        id = EventHotKeyID(signature: OSType(0x4E494248), id: Self.nextID) // "NIBH"
        Self.nextID += 1

        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let context = Unmanaged.passUnretained(self).toOpaque()
        let installed = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var pressed = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &pressed)
            let me = Unmanaged<GlobalHotKey>.fromOpaque(context).takeUnretainedValue()
            guard pressed.signature == me.id.signature, pressed.id == me.id.id else {
                return OSStatus(eventNotHandledErr)
            }
            me.action()
            return noErr
        }, 1, &spec, context, &handler)
        guard installed == noErr else { return nil }

        let registered = RegisterEventHotKey(UInt32(keyCode), UInt32(modifiers), id, GetApplicationEventTarget(), 0, &ref)
        guard registered == noErr else {
            if let handler { RemoveEventHandler(handler) }
            return nil
        }
    }

    deinit {
        if let ref { UnregisterEventHotKey(ref) }
        if let handler { RemoveEventHandler(handler) }
    }
}
