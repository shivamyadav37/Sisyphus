import AppKit
import SwiftUI

@MainActor final class Delegate: NSObject, NSApplicationDelegate {
    let library = Library()
    var window: NSWindow?
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        let main = NSMenu(), appMenu = NSMenu(), file = NSMenu(), edit = NSMenu()
        main.addItem(withTitle: "Sisyphus", action: nil, keyEquivalent: "").submenu = appMenu
        appMenu.addItem(withTitle: "Quit Sisyphus", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        main.addItem(withTitle: "File", action: nil, keyEquivalent: "").submenu = file
        file.addItem(withTitle: "Open Books…", action: #selector(choose), keyEquivalent: "o").target = self
        file.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        main.addItem(withTitle: "Edit", action: nil, keyEquivalent: "").submenu = edit
        for (title, selector, key) in [("Cut","cut:","x"),("Copy","copy:","c"),("Paste","paste:","v"),("Select All","selectAll:","a")] {
            edit.addItem(withTitle: title, action: NSSelectorFromString(selector), keyEquivalent: key)
        }
        NSApp.mainMenu = main
        let window = NSWindow(contentRect: NSRect(x: 0,y: 0,width: 1030,height: 700), styleMask: [.titled,.closable,.resizable,.miniaturizable], backing: .buffered, defer: false)
        window.title = "Sisyphus"
        window.contentView = NSHostingView(rootView: RootView(library: library))
        window.center()
        window.setFrameAutosaveName("SisyphusReaderWindow")
        self.window = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    @objc func choose() { library.choose() }
    func application(_ application: NSApplication, open urls: [URL]) { library.ingest(urls) }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) { library.save() }
}

@main enum SisyphusApp {
    @MainActor static func main() {
        let app = NSApplication.shared, delegate = Delegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
