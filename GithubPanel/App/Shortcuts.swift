import KeyboardShortcuts

extension KeyboardShortcuts.Name {
    /// ⌃⌥⌘G by default, so it works before anyone visits Settings. Change or clear it in Settings.
    /// Stored as "toggleApp" so shortcuts recorded before it stopped hiding the app keep working.
    static let showApp = Self("toggleApp", default: .init(.g, modifiers: [.control, .option, .command]))
}
