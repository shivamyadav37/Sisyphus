import AppKit
import SwiftUI

@MainActor final class Delegate: NSObject, NSApplicationDelegate {
    let library = Library()
    let catalog = OnlineCatalog()
    var window: NSWindow?
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        let main = NSMenu(), appMenu = NSMenu(), file = NSMenu(), edit = NSMenu(), view = NSMenu(), windowMenu = NSMenu(), help = NSMenu()
        main.addItem(withTitle: "Sisyphus", action: nil, keyEquivalent: "").submenu = appMenu
        appMenu.addItem(withTitle: "About Sisyphus", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        menuItem(appMenu, "Settings…", .settings, ",")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide Sisyphus", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = appMenu.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Sisyphus", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        main.addItem(withTitle: "File", action: nil, keyEquivalent: "").submenu = file
        file.addItem(withTitle: "Open Books…", action: #selector(choose), keyEquivalent: "o").target = self
        file.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        main.addItem(withTitle: "Edit", action: nil, keyEquivalent: "").submenu = edit
        for (title, selector, key) in [("Undo","undo:","z"),("Redo","redo:","Z"),("Cut","cut:","x"),("Copy","copy:","c"),("Paste","paste:","v"),("Select All","selectAll:","a")] {
            if title == "Cut" { edit.addItem(.separator()) }
            edit.addItem(withTitle: title, action: NSSelectorFromString(selector), keyEquivalent: key)
        }
        main.addItem(withTitle: "View", action: nil, keyEquivalent: "").submenu = view
        menuItem(view, "Find…", .find, "f")
        menuItem(view, "Bookmark Position", .bookmark, "d")
        menuItem(view, "Table of Contents", .contents, "t")
        view.addItem(.separator())
        menuItem(view, "Zoom In", .zoomIn, "+")
        menuItem(view, "Zoom Out", .zoomOut, "-")
        menuItem(view, "Actual Size", .zoomReset, "0")
        menuItem(view, "Go to Page…", .goToPage, "g")
        view.addItem(.separator())
        menuItem(view, "Previous Page", .previousPage, String(UnicodeScalar(NSLeftArrowFunctionKey)!))
        menuItem(view, "Next Page", .nextPage, String(UnicodeScalar(NSRightArrowFunctionKey)!))
        view.addItem(.separator())
        let themes = NSMenu()
        let current = UserDefaults.standard.string(forKey: "readingTheme") ?? ReadingTheme.parchment.rawValue
        for reading in ReadingTheme.allCases {
            let item = menuItem(themes, reading.name, .zoomReset, "")
            item.action = #selector(chooseTheme(_:))
            item.representedObject = reading.rawValue
            item.state = current == reading.rawValue ? .on : .off
        }
        let themeItem = NSMenuItem(title: "Theme", action: nil, keyEquivalent: "")
        themeItem.submenu = themes
        view.addItem(themeItem)

        main.addItem(withTitle: "Window", action: nil, keyEquivalent: "").submenu = windowMenu
        main.addItem(withTitle: "Help", action: nil, keyEquivalent: "").submenu = help
        menuItem(help, "Keyboard Shortcuts", .shortcuts, "/")
        help.addItem(withTitle: "Sisyphus on GitHub", action: #selector(github), keyEquivalent: "").target = self
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windowMenu.addItem(.separator())
        let fullScreen = windowMenu.addItem(withTitle: "Enter Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
        fullScreen.keyEquivalentModifierMask = [.control, .command]
        NSApp.mainMenu = main
        NSApp.windowsMenu = windowMenu
        let window = NSWindow(contentRect: NSRect(x: 0,y: 0,width: 1030,height: 700), styleMask: [.titled,.closable,.resizable,.miniaturizable], backing: .buffered, defer: false)
        window.title = "Sisyphus"
        window.contentView = NSHostingView(rootView: RootView(library: library, catalog: catalog))
        window.center()
        window.setFrameAutosaveName("SisyphusReaderWindow")
        self.window = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    @discardableResult
    private func menuItem(_ menu: NSMenu, _ title: String, _ kind: ReaderCommand, _ key: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(fire(_:)), keyEquivalent: key)
        item.target = self
        item.representedObject = kind.rawValue
        menu.addItem(item)
        return item
    }
    @objc private func fire(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let kind = ReaderCommand(rawValue: raw) else { return }
        if kind == .settings || kind == .shortcuts { showSettings(kind) } else { post(kind) }
    }
    @objc private func chooseTheme(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String else { return }
        UserDefaults.standard.set(raw, forKey: "readingTheme")
    }
    private func showSettings(_ kind: ReaderCommand) {
        if NSApp.windows.contains(where: { $0.identifier?.rawValue == "sisyphus.settings" }) {
            NSApp.windows.first { $0.identifier?.rawValue == "sisyphus.settings" }?.makeKeyAndOrderFront(nil)
            return
        }
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 460, height: 600),
                            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        panel.identifier = NSUserInterfaceItemIdentifier("sisyphus.settings")
        panel.title = kind == .shortcuts ? "Keyboard Shortcuts" : "Settings"
        panel.isReleasedWhenClosed = false
        panel.contentView = NSHostingView(rootView: SettingsWindow(library: library, focus: kind == .shortcuts ? .shortcuts : .general))
        panel.center()
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        settingsPanel = panel
    }
    var settingsPanel: NSPanel?
    @objc func github() {
        if let url = URL(string: "https://github.com/shivamyadav37/Sisyphus") { NSWorkspace.shared.open(url) }
    }
    @objc func choose() { library.choose() }
    func application(_ application: NSApplication, open urls: [URL]) { library.ingest(urls) }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) { library.save() }
}

@main enum SisyphusApp {
    @MainActor static func main() {
        let app = NSApplication.shared, delegate = Delegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
