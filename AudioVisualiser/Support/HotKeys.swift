import Carbon.HIToolbox

/// Shortcuts that work from any app. Carbon hot keys need no Accessibility permission.
@MainActor
final class HotKeys {
    enum Action: UInt32, CaseIterable {
        case fullScreen = 1, lyrics, border, disc, shuffle, displays

        var keyCode: Int {
            switch self {
            case .fullScreen: return kVK_ANSI_F
            case .lyrics: return kVK_ANSI_L
            case .border: return kVK_ANSI_B
            case .disc: return kVK_ANSI_D
            case .shuffle: return kVK_ANSI_S
            case .displays: return kVK_ANSI_P
            }
        }
    }

    static let summary = "⌃⌥⌘ with F full screen, L lyrics, B border, D disc, S surprise me, P play on displays"

    private var references: [EventHotKeyRef] = []
    private var handler: EventHandlerRef?
    private let perform: (Action) -> Void

    init(perform: @escaping (Action) -> Void) {
        self.perform = perform
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard let context, let action = Action(rawValue: id.id) else { return noErr }
            let keys = Unmanaged<HotKeys>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { keys.perform(action) }
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    func setEnabled(_ enabled: Bool) {
        references.forEach { UnregisterEventHotKey($0) }
        references = []
        guard enabled else { return }
        for action in Action.allCases {
            var reference: EventHotKeyRef?
            let id = EventHotKeyID(signature: 0x50554C53, id: action.rawValue)
            RegisterEventHotKey(UInt32(action.keyCode), UInt32(controlKey | optionKey | cmdKey), id, GetApplicationEventTarget(), 0, &reference)
            if let reference { references.append(reference) }
        }
    }
}
