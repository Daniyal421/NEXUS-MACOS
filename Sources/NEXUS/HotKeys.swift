import AppKit
import Carbon.HIToolbox

/// System-wide shortcuts through the Carbon hot-key API (no Accessibility permission needed for these).
final class HotKeys {
    struct Binding {
        let keyCode: UInt32
        let modifiers: NSEvent.ModifierFlags
        let action: () -> Void
    }

    private var refs: [EventHotKeyRef?] = []
    private var handler: EventHandlerRef?
    private let bindings: [Binding]

    init(_ bindings: [Binding]) {
        self.bindings = bindings
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let me = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, event, userData in
            guard let event, let userData else { return noErr }
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &id)
            let me = Unmanaged<HotKeys>.fromOpaque(userData).takeUnretainedValue()
            let index = Int(id.id)
            if me.bindings.indices.contains(index) {
                DispatchQueue.main.async { me.bindings[index].action() }
            }
            return noErr
        }, 1, &spec, me, &handler)

        for (i, b) in bindings.enumerated() {
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: OSType(0x4E58_5553), id: UInt32(i))  // "NXUS"
            RegisterEventHotKey(b.keyCode, Self.carbon(b.modifiers), id, GetApplicationEventTarget(), 0, &ref)
            refs.append(ref)
        }
    }

    deinit {
        refs.forEach { if let r = $0 { UnregisterEventHotKey(r) } }
        if let handler { RemoveEventHandler(handler) }
    }

    private static func carbon(_ m: NSEvent.ModifierFlags) -> UInt32 {
        var out: UInt32 = 0
        if m.contains(.command) { out |= UInt32(cmdKey) }
        if m.contains(.option) { out |= UInt32(optionKey) }
        if m.contains(.control) { out |= UInt32(controlKey) }
        if m.contains(.shift) { out |= UInt32(shiftKey) }
        return out
    }
}
