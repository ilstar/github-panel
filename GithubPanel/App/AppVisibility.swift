import AppKit

enum AppVisibility {
    /// Brings the app and its main window to the front.
    static func show() {
        NSApp.activate(ignoringOtherApps: true)
        if let mainWindow = NSApp.windows.first(where: { $0.title != "Settings" }) {
            mainWindow.makeKeyAndOrderFront(nil)
        }
    }
}
