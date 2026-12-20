import XCTest
import KeyboardShortcuts
@testable import GithubPanel

final class ShowAppShortcutTests: XCTestCase {
    /// Keeps the old key so a shortcut recorded for Show/Hide App still works.
    func testShowAppKeepsStoredShortcutKey() {
        XCTAssertEqual(KeyboardShortcuts.Name.showApp.rawValue, "toggleApp")
        XCTAssertEqual(KeyboardShortcuts.Name.showApp.defaultShortcut,
                       .init(.g, modifiers: [.control, .option, .command]))
    }
}
