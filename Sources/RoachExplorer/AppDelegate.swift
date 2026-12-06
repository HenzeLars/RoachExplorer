import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    var windowControllers: [WindowController] = []
    private var helpWindow: HelpWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMenus()
        NSApp.activate(ignoringOtherApps: true)
        // Shares mounted by Finder or a login item before this app started
        // are worth remembering too, so a favourite can reconnect to them.
        ShareOrigins.refresh()

        let startPath = ProcessInfo.processInfo.environment["ROACH_START_PATH"].map { URL(fileURLWithPath: $0) }
        openWindow(startingAt: startPath)
    }

    @objc func newWindow(_ sender: Any?) {
        let current = (NSApp.keyWindow?.windowController as? WindowController)?.currentFolder
        openWindow(startingAt: current)
    }

    /// The standard About panel: icon, name, version from the bundle, and a
    /// short description with the repository as a link.
    @objc func showAbout(_ sender: Any?) {
        let repository = "https://github.com/HenzeLars/RoachExplorer"
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let text = NSMutableAttributedString(string: """
        A small, native file manager for macOS. Browse, move, copy, and change \
        permissions without leaving the keyboard.

        \(repository)
        MIT licensed.
        """)
        text.addAttribute(
            .font,
            value: NSFont.systemFont(ofSize: 11),
            range: NSRange(location: 0, length: text.length)
        )
        if let range = text.string.range(of: repository) {
            text.addAttribute(.link, value: repository, range: NSRange(range, in: text.string))
        }
        var options: [NSApplication.AboutPanelOptionKey: Any] = [
            .applicationName: "Roach Explorer",
            .credits: text,
            // No build number: the version line would read "0.1.2 (0.1.2)".
            .version: "",
        ]
        if let version, !version.isEmpty {
            options[.applicationVersion] = version
        }
        NSApp.orderFrontStandardAboutPanel(options: options)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Keyboard shortcuts reference panel.
    @objc func showHelp(_ sender: Any?) {
        if helpWindow == nil {
            helpWindow = HelpWindow()
        }
        helpWindow?.showWindow(nil)
        helpWindow?.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func openWindow(startingAt url: URL?) {
        let controller = WindowController(startingURL: url)
        controller.onOpenWindow = { [weak self] url in
            self?.openWindow(startingAt: url)
        }
        windowControllers.append(controller)
        controller.showWindow(nil)
    }

    /// Closing the last window quits the app. Confirmed in the plan.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return true
    }

    private func installMenus() {
        let mainMenu = NSMenu()

        // App menu.
        let appItem = NSMenuItem()
        mainMenu.addItem(appItem)
        let appMenu = NSMenu()
        appItem.submenu = appMenu
        let about = appMenu.addItem(
            withTitle: "About Roach Explorer",
            action: #selector(showAbout(_:)),
            keyEquivalent: ""
        )
        about.target = self
        appMenu.addItem(.separator())
        let servicesMenu = NSMenu(title: "Services")
        let servicesItem = NSMenuItem(title: "Services", action: nil, keyEquivalent: "")
        servicesItem.submenu = servicesMenu
        NSApp.servicesMenu = servicesMenu
        appMenu.addItem(servicesItem)
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide Roach Explorer", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = NSMenuItem(title: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(hideOthers)
        appMenu.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Roach Explorer", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        // File menu.
        let fileItem = NSMenuItem()
        mainMenu.addItem(fileItem)
        let fileMenu = NSMenu(title: "File")
        fileItem.submenu = fileMenu
        fileMenu.addItem(withTitle: "New Window", action: #selector(newWindow(_:)), keyEquivalent: "n")
        fileMenu.addItem(withTitle: "New Folder", action: #selector(WindowController.newFolder(_:)), keyEquivalent: "N")
        fileMenu.addItem(withTitle: "New File", action: #selector(WindowController.newFile(_:)), keyEquivalent: "")
        let rename = fileMenu.addItem(
            withTitle: "Rename",
            action: #selector(WindowController.renameSelection(_:)),
            keyEquivalent: "\u{F705}"
        )
        rename.keyEquivalentModifierMask = []
        fileMenu.addItem(withTitle: "Open", action: #selector(WindowController.openSelection(_:)), keyEquivalent: "o")
        fileMenu.addItem(withTitle: "Get Info", action: #selector(WindowController.showInfo(_:)), keyEquivalent: "i")
        let openFolder = fileMenu.addItem(
            withTitle: "Open Folder",
            action: #selector(WindowController.openFocusedFolder(_:)),
            keyEquivalent: "\u{F701}"
        )
        openFolder.keyEquivalentModifierMask = .command
        fileMenu.addItem(
            withTitle: "Duplicate",
            action: #selector(WindowController.duplicateSelection(_:)),
            keyEquivalent: "d"
        )
        fileMenu.addItem(
            withTitle: "Make Alias",
            action: #selector(WindowController.makeAlias(_:)),
            keyEquivalent: ""
        )
        fileMenu.addItem(
            withTitle: "Compress…",
            action: #selector(WindowController.archiveSelection(_:)),
            keyEquivalent: ""
        )
        fileMenu.addItem(.separator())
        fileMenu.addItem(
            withTitle: "Connect to Server…",
            action: #selector(WindowController.connectToServer(_:)),
            keyEquivalent: "k"
        )

        // Edit menu. Standard text actions, routed through the responder chain.
        // Undo and Redo cover the app's paste and move, not text typing.
        let editItem = NSMenuItem()
        mainMenu.addItem(editItem)
        let editMenu = NSMenu(title: "Edit")
        editItem.submenu = editMenu
        editMenu.addItem(
            withTitle: "Undo",
            action: #selector(WindowController.undoLastAction(_:)),
            keyEquivalent: "z"
        )
        let redo = editMenu.addItem(
            withTitle: "Redo",
            action: #selector(WindowController.redoLastAction(_:)),
            keyEquivalent: "Z"
        )
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        let copyPath = editMenu.addItem(
            withTitle: "Copy Path",
            action: #selector(WindowController.copyPath(_:)),
            keyEquivalent: "c"
        )
        copyPath.keyEquivalentModifierMask = [.command, .option]
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenu.addItem(.separator())
        editMenu.addItem(
            withTitle: "Filter",
            action: #selector(WindowController.focusFilter(_:)),
            keyEquivalent: "f"
        )

        // Go menu. Cmd+L focuses the path field that is already on screen.
        let goItem = NSMenuItem()
        mainMenu.addItem(goItem)
        let goMenu = NSMenu(title: "Go")
        goItem.submenu = goMenu
        goMenu.addItem(withTitle: "Back", action: #selector(WindowController.goBack(_:)), keyEquivalent: "[")
        goMenu.addItem(withTitle: "Forward", action: #selector(WindowController.goForward(_:)), keyEquivalent: "]")
        let up = goMenu.addItem(
            withTitle: "Enclosing Folder",
            action: #selector(WindowController.goUp(_:)),
            keyEquivalent: "\u{F700}"
        )
        up.keyEquivalentModifierMask = .command
        goMenu.addItem(withTitle: "Reload", action: #selector(WindowController.reload(_:)), keyEquivalent: "r")
        goMenu.addItem(.separator())
        goMenu.addItem(withTitle: "Path", action: #selector(WindowController.focusPath(_:)), keyEquivalent: "l")

        // Window menu.
        let windowItem = NSMenuItem()
        mainMenu.addItem(windowItem)
        let windowMenu = NSMenu(title: "Window")
        windowItem.submenu = windowMenu
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windowMenu.addItem(.separator())
        windowMenu.addItem(withTitle: "Bring All to Front", action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        NSApp.windowsMenu = windowMenu

        // Suppress the system Spotlight-for-Help search field: assign an unused,
        // off-screen menu to NSApp.helpMenu so AppKit stops injecting it into
        // any visible menu bar menu.
        let unusedHelpMenu = NSMenu(title: "Unused")
        NSApp.helpMenu = unusedHelpMenu

        // Help menu.
        let helpItem = NSMenuItem()
        mainMenu.addItem(helpItem)
        let helpMenu = NSMenu(title: "Roach Info")
        helpItem.submenu = helpMenu
        helpMenu.addItem(
            withTitle: "Keyboard Shortcuts",
            action: #selector(showHelp(_:)),
            keyEquivalent: ""
        )
        helpMenu.items.first?.target = self
        helpMenu.addItem(.separator())
        helpMenu.addItem(
            withTitle: "About Roach Explorer",
            action: #selector(showAbout(_:)),
            keyEquivalent: ""
        )
        helpMenu.items.last?.target = self

        NSApp.mainMenu = mainMenu
    }
}
