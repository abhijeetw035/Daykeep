import Carbon.HIToolbox
import DaykeepDomain
import Foundation

/// Registers one shortcut that works while other apps are in front. It needs no special permission.
@MainActor public final class HotkeyService {
    private var hotkey: EventHotKeyRef?, handler: EventHandlerRef?
    private let action: () -> Void

    public init(action: @escaping () -> Void) { self.action = action }

    /// Replaces the current shortcut. Returns false when another app already owns it.
    @discardableResult public func register(_ key: Hotkey?) -> Bool {
        if let hotkey { UnregisterEventHotKey(hotkey) }
        hotkey = nil
        guard let key else { return true }
        installHandler()
        let id = EventHotKeyID(signature: 0x4459_4B50, id: 1) // "DYKP"
        return RegisterEventHotKey(UInt32(key.keyCode), UInt32(key.modifiers), id, GetApplicationEventTarget(), 0, &hotkey) == noErr
    }

    private func installHandler() {
        guard handler == nil else { return }
        var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, me in
            guard let me else { return noErr }
            let service = Unmanaged<HotkeyService>.fromOpaque(me).takeUnretainedValue()
            MainActor.assumeIsolated { service.action() } // Carbon calls this on the main thread
            return noErr
        }, 1, &kind, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }
}
