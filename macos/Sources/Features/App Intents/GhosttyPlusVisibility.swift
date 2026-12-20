#if GHOSTTY_PLUS
import AppIntents

// Keep terminal actions out of Spotlight and the Shortcuts action catalog.
// App Intents metadata extraction requires concrete, constant declarations.
@available(macOS 14.0, *)
extension CloseTerminalIntent {
    static let isDiscoverable = false
}

@available(macOS 14.0, *)
extension CommandPaletteIntent {
    static let isDiscoverable = false
}

@available(macOS 14.0, *)
extension FocusTerminalIntent {
    static let isDiscoverable = false
}

@available(macOS 14.0, *)
extension GetTerminalDetailsIntent {
    static let isDiscoverable = false
}

@available(macOS 14.0, *)
extension InputTextIntent {
    static let isDiscoverable = false
}

@available(macOS 14.0, *)
extension KeyEventIntent {
    static let isDiscoverable = false
}

@available(macOS 14.0, *)
extension KeybindIntent {
    static let isDiscoverable = false
}

@available(macOS 14.0, *)
extension MouseButtonIntent {
    static let isDiscoverable = false
}

@available(macOS 14.0, *)
extension MousePosIntent {
    static let isDiscoverable = false
}

@available(macOS 14.0, *)
extension MouseScrollIntent {
    static let isDiscoverable = false
}

@available(macOS 15.0, *)
extension NewTerminalIntent {
    static let isDiscoverable = false
}

@available(macOS 14.0, *)
extension QuickTerminalIntent {
    static let isDiscoverable = false
}
#endif
