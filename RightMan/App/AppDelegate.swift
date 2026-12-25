import AppKit
import SwiftUI
import RightManKit

@main
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow?
    private var settingsModel: SettingsModel?

    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.servicesProvider = delegate
        app.setActivationPolicy(.regular)
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMainMenu()

        let model = SettingsModel()
        settingsModel = model
        let hosting = NSHostingController(rootView: SettingsView().environmentObject(model))
        let window = NSWindow(contentViewController: hosting)
        window.title = L10n.string(.settingsWindowTitle)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.minSize = NSSize(width: 720, height: 520)
        window.setContentSize(NSSize(width: 900, height: 640))
        window.isReleasedWhenClosed = false
        window.identifier = NSUserInterfaceItemIdentifier("RightManSettingsWindow")
        window.center()
        window.setFrameAutosaveName("RightManSettingsWindow")
        self.window = window
        showWindow()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        // SwiftUI text fields keep an uncommitted local draft while focused.
        // Give the field a chance to resign and run its normal commit path
        // before the process exits. The delegate callback is synchronous, so
        // unlike a queue-based notification observer it can still save.
        if let window, let responder = window.firstResponder, responder is NSTextView {
            window.makeFirstResponder(nil)
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
        }
    }

    @objc func showMainWindow() {
        showWindow()
    }

    private func showWindow() {
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: Main menu (standard editing shortcuts are needed by the text fields)

    private func buildMainMenu() {
        let mainMenu = NSMenu()

        let appItem = NSMenuItem()
        mainMenu.addItem(appItem)
        let appMenu = NSMenu(title: L10n.string(.appName))
        appMenu.addItem(withTitle: L10n.string(.menuAbout),
                        action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
                        keyEquivalent: "")
        appMenu.addItem(.separator())
        let settingsItem = NSMenuItem(title: L10n.string(.menuSettings),
                                      action: #selector(showMainWindow), keyEquivalent: ",")
        settingsItem.target = self
        appMenu.addItem(settingsItem)
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: L10n.string(.menuHideApp),
                        action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: L10n.string(.menuQuitApp),
                        action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu

        let editItem = NSMenuItem()
        mainMenu.addItem(editItem)
        let editMenu = NSMenu(title: L10n.string(.menuEdit))
        editMenu.addItem(withTitle: L10n.string(.menuUndo), action: Selector(("undo:")), keyEquivalent: "z")
        let redo = NSMenuItem(title: L10n.string(.menuRedo), action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redo)
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: L10n.string(.menuCut), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: L10n.string(.menuCopy), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: L10n.string(.menuPaste), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: L10n.string(.menuSelectAll), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu

        let windowItem = NSMenuItem()
        mainMenu.addItem(windowItem)
        let windowMenu = NSMenu(title: L10n.string(.menuWindow))
        windowMenu.addItem(withTitle: L10n.string(.menuCloseWindow),
                           action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenu.addItem(withTitle: L10n.string(.menuMinimize),
                           action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowItem.submenu = windowMenu
        NSApp.windowsMenu = windowMenu

        NSApp.mainMenu = mainMenu
    }
}
