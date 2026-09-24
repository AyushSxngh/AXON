import Foundation
import Carbon

@MainActor
final class HotkeyManager {
    static let shared = HotkeyManager()

    enum Preset: String, CaseIterable, Identifiable, Sendable {
        case ctrlOptL = "control_option_l"
        case ctrlCmdL = "control_command_l"
        case optShiftL = "option_shift_l"
        case ctrlOptT = "control_option_t"
        case disabled = "disabled"

        var id: String { rawValue }

        var title: String {
            switch self {
            case .ctrlOptL: return "⌃⌥L (Control + Option + L)"
            case .ctrlCmdL: return "⌃⌘L (Control + Command + L)"
            case .optShiftL: return "⌥⇧L (Option + Shift + L)"
            case .ctrlOptT: return "⌃⌥T (Control + Option + T)"
            case .disabled: return "Disabled"
            }
        }

        var carbonConfig: (keyCode: UInt32, modifiers: UInt32)? {
            switch self {
            case .ctrlOptL:
                return (UInt32(kVK_ANSI_L), UInt32(controlKey | optionKey))
            case .ctrlCmdL:
                return (UInt32(kVK_ANSI_L), UInt32(controlKey | cmdKey))
            case .optShiftL:
                return (UInt32(kVK_ANSI_L), UInt32(optionKey | shiftKey))
            case .ctrlOptT:
                return (UInt32(kVK_ANSI_T), UInt32(controlKey | optionKey))
            case .disabled:
                return nil
            }
        }
    }

    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private var onTrigger: (@MainActor () -> Void)?

    private init() {}

    @discardableResult
    func register(preset: Preset, onTrigger: @escaping @MainActor () -> Void) -> (success: Bool, error: String?) {
        unregister()
        self.onTrigger = onTrigger

        guard let config = preset.carbonConfig else {
            return (true, nil)
        }

        installHandlerIfNeeded()

        let hotKeyID = EventHotKeyID(signature: OSType(0x41584F4E), id: 1) // 'AXON'
        let status = RegisterEventHotKey(config.keyCode, config.modifiers, hotKeyID, GetApplicationEventTarget(), 0, &hotKeyRef)
        if status != noErr {
            let msg = status == eventHotKeyExistsErr
                ? "Hotkey combination is already registered by another application."
                : "Failed to register hotkey (OSStatus \(status))."
            return (false, msg)
        }
        return (true, nil)
    }

    private func installHandlerIfNeeded() {
        guard eventHandlerRef == nil else { return }
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let handler: EventHandlerUPP = { _, inEvent, _ in
            guard let inEvent else { return noErr }
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                inEvent,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            if status == noErr && (hotKeyID.signature == OSType(0x41584F4E) || hotKeyID.signature == OSType(0x4C415941)) {
                DispatchQueue.main.async {
                    HotkeyManager.shared.onTrigger?()
                }
            }
            return noErr
        }
        InstallEventHandler(GetApplicationEventTarget(), handler, 1, &eventType, nil, &eventHandlerRef)
    }

    func unregister() {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }
    }
}
