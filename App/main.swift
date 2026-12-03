import AppKit
import Studio

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    private let controller = StudioDocumentController.shared
    private var didFinishLaunching = false
    private var pendingOpenURLs: [URL] = []
    private var recentMenu: NSMenu?
    private var formatElementItems: [NSMenuItem] = []
    private var appearanceDayItem: NSMenuItem?
    private var appearanceNightItem: NSMenuItem?
    private var openBackupsItem: NSMenuItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        didFinishLaunching = true
        NSApp.appearance = AppThemeMode.current.nsAppearance
        rebuildMainMenu()
        NotificationCenter.default.addObserver(self, selector: #selector(languageDidChange), name: .studioLanguageDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(themeDidChange), name: .studioThemeDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(recentDocumentsDidChange), name: .studioRecentDocumentsDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(refreshFormatMenuTitles), name: NSWindow.didBecomeKeyNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(refreshFormatMenuTitles), name: .studioLayoutModeDidChange, object: nil)

        if !pendingOpenURLs.isEmpty {
            let urls = pendingOpenURLs
            pendingOpenURLs.removeAll()
            openURLs(urls)
        }
        _ = controller.restoreUntitledRecoveries(activateWindows: true)
        if controller.workspaces.isEmpty {
            controller.showWelcomeHub()
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard didFinishLaunching else {
            pendingOpenURLs.append(contentsOf: urls)
            return
        }
        openURLs(urls)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            controller.showWelcomeHub()
        }
        return true
    }

    private func openURLs(_ urls: [URL]) {
        for url in urls {
            do {
                _ = try controller.openFile(at: url, activateWindow: true)
            } catch {
                NSApp.presentError(error)
            }
        }
    }

    @objc private func languageDidChange() {
        rebuildMainMenu()
    }

    @objc private func themeDidChange() {
        NSApp.appearance = AppThemeMode.current.nsAppearance
        syncAppearanceMenuState()
    }

    private func syncAppearanceMenuState() {
        let mode = AppThemeMode.current
        appearanceDayItem?.state = mode == .day ? .on : .off
        appearanceNightItem?.state = mode == .night ? .on : .off
    }

    @objc private func setDayTheme() {
        AppThemeMode.current = .day
    }

    @objc private func setNightTheme() {
        AppThemeMode.current = .night
    }

    @objc private func recentDocumentsDidChange() {
        populateRecentMenu()
    }

    @objc private func refreshFormatMenuTitles() {
        let lang = AppLanguage.current
        let mode = controller.activeWorkspace?.activeLayoutMode ?? .screenplayA4
        let titles = AppStrings.formatElements(lang, layoutMode: mode)
        for (index, item) in formatElementItems.enumerated() where titles.indices.contains(index) {
            if item.title != titles[index] {
                item.title = titles[index]
            }
        }
    }

    @objc private func showAboutPanel() {
        AboutWindowController.shared.show()
    }

    @objc private func checkForUpdates() {
        AboutWindowController.shared.checkForUpdates()
    }

    @objc private func newDocument() {
        controller.showNewProjectSheet()
    }

    @objc private func openDocument() {
        controller.showOpenPanel()
    }

    @objc private func openRecentItem(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        if !FileManager.default.fileExists(atPath: url.path) {
            controller.recentStore.remove(url)
            NSApp.presentError(CocoaError(.fileReadNoSuchFile))
            return
        }
        do {
            _ = try controller.openFile(at: url, activateWindow: true)
        } catch {
            NSApp.presentError(error)
        }
    }

    @objc private func clearRecentDocuments() {
        controller.recentStore.clear()
    }

    @objc private func openBackupsFolder() {
        if let latestBackup = controller.activeWorkspace?.latestRollingBackupURL,
           FileManager.default.fileExists(atPath: latestBackup.path) {
            NSWorkspace.shared.activateFileViewerSelecting([latestBackup])
            return
        }
        let folderURL = RollingBackupCoordinator.resolveWritableRootDirectory()
        NSWorkspace.shared.open(folderURL)
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(openBackupsFolder) {
            let lang = AppLanguage.current
            if let latestBackup = controller.activeWorkspace?.latestRollingBackupURL,
               FileManager.default.fileExists(atPath: latestBackup.path) {
                menuItem.title = AppStrings.menuRevealLatestBackup(lang)
            } else {
                menuItem.title = AppStrings.menuOpenBackupsFolder(lang)
            }
        }
        return true
    }

    private func populateRecentMenu() {
        guard let recentMenu else { return }
        recentMenu.removeAllItems()
        let lang = AppLanguage.current
        let urls = controller.recentStore.recentURLs()
        if urls.isEmpty {
            let empty = NSMenuItem(title: AppStrings.menuNoRecent(lang), action: nil, keyEquivalent: "")
            empty.isEnabled = false
            recentMenu.addItem(empty)
            return
        }
        let nameCounts = Dictionary(grouping: urls, by: { $0.lastPathComponent }).mapValues(\.count)
        for url in urls {
            let name = url.lastPathComponent
            let title: String
            if (nameCounts[name] ?? 0) > 1 {
                let parent = url.deletingLastPathComponent().lastPathComponent
                title = "\(name) — \(parent)"
            } else {
                title = name
            }
            let item = NSMenuItem(title: title, action: #selector(openRecentItem(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = url
            recentMenu.addItem(item)
        }
        recentMenu.addItem(.separator())
        let clear = NSMenuItem(title: AppStrings.menuClearRecent(lang), action: #selector(clearRecentDocuments), keyEquivalent: "")
        clear.target = self
        recentMenu.addItem(clear)
    }

    private func rebuildMainMenu() {
        let lang = AppLanguage.current
        let menu = NSMenu()

        let app = NSMenu()
        menu.addItem(withTitle: "1564 Studio", action: nil, keyEquivalent: "").submenu = app
        let about = app.addItem(withTitle: AppStrings.menuAboutApp(lang), action: #selector(showAboutPanel), keyEquivalent: "")
        about.target = self
        let updates = app.addItem(withTitle: AppStrings.menuCheckForUpdates(lang), action: #selector(checkForUpdates), keyEquivalent: "")
        updates.target = self
        app.addItem(.separator())
        app.addItem(withTitle: AppStrings.menuHideApp(lang), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = app.addItem(withTitle: AppStrings.menuHideOthers(lang), action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        app.addItem(withTitle: AppStrings.menuShowAll(lang), action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: AppStrings.menuQuit(lang), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let file = NSMenu(title: AppStrings.menuFile(lang))
        menu.addItem(withTitle: AppStrings.menuFile(lang), action: nil, keyEquivalent: "").submenu = file

        let newItem = file.addItem(withTitle: AppStrings.menuNew(lang), action: #selector(newDocument), keyEquivalent: "n")
        newItem.target = self
        let openItem = file.addItem(withTitle: AppStrings.menuOpen(lang), action: #selector(openDocument), keyEquivalent: "o")
        openItem.target = self

        let recent = NSMenu(title: AppStrings.menuOpenRecent(lang))
        recent.autoenablesItems = false
        self.recentMenu = recent
        file.addItem(withTitle: AppStrings.menuOpenRecent(lang), action: nil, keyEquivalent: "").submenu = recent
        populateRecentMenu()

        file.addItem(.separator())
        file.addItem(withTitle: AppStrings.menuSave(lang), action: #selector(Workspace.saveNow), keyEquivalent: "s")
        let saveAs = file.addItem(withTitle: AppStrings.menuSaveAs(lang), action: #selector(Workspace.saveAs), keyEquivalent: "s")
        saveAs.keyEquivalentModifierMask = [.command, .shift]
        file.addItem(withTitle: AppStrings.menuSaveAsTemplate(lang), action: #selector(Workspace.saveAsTemplate), keyEquivalent: "")
        let openBackups = file.addItem(withTitle: AppStrings.menuOpenBackupsFolder(lang), action: #selector(openBackupsFolder), keyEquivalent: "")
        openBackups.target = self
        openBackupsItem = openBackups
        file.addItem(.separator())
        file.addItem(withTitle: AppStrings.menuTitlePage(lang), action: #selector(Workspace.editCover), keyEquivalent: "")

        let importMenu = NSMenu(title: AppStrings.importMenuTitle(lang))
        file.addItem(withTitle: AppStrings.importMenuTitle(lang), action: nil, keyEquivalent: "").submenu = importMenu
        importMenu.addItem(withTitle: AppStrings.importFile(lang), action: #selector(Workspace.importFile), keyEquivalent: "i")
        importMenu.addItem(.separator())
        importMenu.addItem(withTitle: AppStrings.importFDX(lang), action: #selector(Workspace.importFDX), keyEquivalent: "")
        importMenu.addItem(withTitle: AppStrings.importFountain(lang), action: #selector(Workspace.importFountain), keyEquivalent: "")
        importMenu.addItem(withTitle: AppStrings.importLegacyText(lang), action: #selector(Workspace.importLegacy), keyEquivalent: "")

        let exportMenu = NSMenu(title: AppStrings.exportMenuTitle(lang))
        file.addItem(withTitle: AppStrings.exportMenuTitle(lang), action: nil, keyEquivalent: "").submenu = exportMenu
        exportMenu.addItem(withTitle: AppStrings.exportPDF(lang), action: #selector(Workspace.exportPDF), keyEquivalent: "e")
        exportMenu.addItem(withTitle: AppStrings.exportFDX(lang), action: #selector(Workspace.exportFDX), keyEquivalent: "")
        exportMenu.addItem(withTitle: AppStrings.exportFountain(lang), action: #selector(Workspace.exportFountain), keyEquivalent: "")

        file.addItem(.separator())
        file.addItem(withTitle: AppStrings.menuPrint(lang), action: #selector(Workspace.printDocument(_:)), keyEquivalent: "p")

        file.addItem(.separator())
        file.addItem(withTitle: AppStrings.menuCloseWindow(lang), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")

        let edit = NSMenu(title: AppStrings.menuEdit(lang))
        menu.addItem(withTitle: AppStrings.menuEdit(lang), action: nil, keyEquivalent: "").submenu = edit
        edit.addItem(withTitle: AppStrings.menuUndo(lang), action: StudioMenuActions.undo, keyEquivalent: "z")
        let redo = edit.addItem(withTitle: AppStrings.menuRedo(lang), action: StudioMenuActions.redo, keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        for (name, action, key) in [
            (AppStrings.menuCut(lang), #selector(NSText.cut(_:)), "x"),
            (AppStrings.menuCopy(lang), #selector(NSText.copy(_:)), "c"),
            (AppStrings.menuPaste(lang), #selector(NSText.paste(_:)), "v")
        ] {
            edit.addItem(withTitle: name, action: action, keyEquivalent: key)
        }
        let pastePlain = edit.addItem(
            withTitle: AppStrings.menuPasteAsPlainText(lang),
            action: #selector(NSTextView.pasteAsPlainText(_:)),
            keyEquivalent: "v"
        )
        pastePlain.keyEquivalentModifierMask = [.command, .option, .shift]
        edit.addItem(withTitle: AppStrings.menuSelectAll(lang), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.addItem(.separator())
        edit.addItem(withTitle: AppStrings.menuFind(lang), action: #selector(Workspace.showFind), keyEquivalent: "f")
        let findReplace = edit.addItem(withTitle: AppStrings.menuFindAndReplace(lang), action: #selector(Workspace.showFindAndReplace), keyEquivalent: "f")
        findReplace.keyEquivalentModifierMask = [.command, .option]
        edit.addItem(withTitle: AppStrings.menuFindNext(lang), action: #selector(Workspace.findNext), keyEquivalent: "g")
        let findPrev = edit.addItem(withTitle: AppStrings.menuFindPrevious(lang), action: #selector(Workspace.findPrevious), keyEquivalent: "g")
        findPrev.keyEquivalentModifierMask = [.command, .shift]

        let format = NSMenu(title: AppStrings.menuFormat(lang))
        menu.addItem(withTitle: AppStrings.menuFormat(lang), action: nil, keyEquivalent: "").submenu = format
        let activeLayoutMode = controller.activeWorkspace?.activeLayoutMode ?? .screenplayA4
        formatElementItems = []
        for (index, title) in AppStrings.formatElements(lang, layoutMode: activeLayoutMode).enumerated() {
            let item = format.addItem(withTitle: title, action: StudioMenuActions.applyElementFormat, keyEquivalent: "\(index + 1)")
            item.tag = index
            formatElementItems.append(item)
        }
        format.addItem(.separator())
        let formatAssistant = format.addItem(
            withTitle: AppStrings.formatAssistantMenuItem(lang),
            action: #selector(Workspace.showFormatAssistant),
            keyEquivalent: "r"
        )
        formatAssistant.keyEquivalentModifierMask = [.command, .shift]
        format.addItem(.separator())
        format.addItem(withTitle: AppStrings.fontsAndElementsButton(lang), action: #selector(Workspace.showFontManager), keyEquivalent: "")
        format.addItem(withTitle: AppStrings.smartTypeManagerButton(lang), action: #selector(Workspace.showSmartTypeManager), keyEquivalent: "")

        let viewMenu = NSMenu(title: AppStrings.menuView(lang))
        menu.addItem(withTitle: AppStrings.menuView(lang), action: nil, keyEquivalent: "").submenu = viewMenu
        viewMenu.addItem(withTitle: AppStrings.menuToggleNavigator(lang), action: #selector(Workspace.toggleDrawer), keyEquivalent: "\\")

        let appearanceMenu = NSMenu(title: AppStrings.menuAppearance(lang))
        viewMenu.addItem(withTitle: AppStrings.menuAppearance(lang), action: nil, keyEquivalent: "").submenu = appearanceMenu
        let dayItem = appearanceMenu.addItem(withTitle: AppStrings.menuAppearanceDay(lang), action: #selector(setDayTheme), keyEquivalent: "")
        dayItem.target = self
        let nightItem = appearanceMenu.addItem(withTitle: AppStrings.menuAppearanceNight(lang), action: #selector(setNightTheme), keyEquivalent: "")
        nightItem.target = self
        appearanceDayItem = dayItem
        appearanceNightItem = nightItem
        syncAppearanceMenuState()

        let paper = viewMenu.addItem(withTitle: AppStrings.menuTogglePaper(lang), action: #selector(Workspace.togglePaper), keyEquivalent: "l")
        paper.keyEquivalentModifierMask = [.command, .shift]
        viewMenu.addItem(.separator())
        viewMenu.addItem(withTitle: AppStrings.menuZoomIn(lang), action: #selector(Workspace.zoomIn), keyEquivalent: "=")
        viewMenu.addItem(withTitle: AppStrings.menuZoomOut(lang), action: #selector(Workspace.zoomOut), keyEquivalent: "-")
        viewMenu.addItem(withTitle: AppStrings.menuZoomActual(lang), action: #selector(Workspace.resetZoom), keyEquivalent: "0")
        viewMenu.addItem(.separator())
        let fullScreen = viewMenu.addItem(withTitle: AppStrings.menuFullScreen(lang), action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
        fullScreen.keyEquivalentModifierMask = [.command, .control]

        let windowMenu = NSMenu(title: AppStrings.menuWindow(lang))
        menu.addItem(withTitle: AppStrings.menuWindow(lang), action: nil, keyEquivalent: "").submenu = windowMenu
        windowMenu.addItem(withTitle: AppStrings.menuMinimize(lang), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: AppStrings.menuZoomWindow(lang), action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")

        NSApp.mainMenu = menu
        NSApp.windowsMenu = windowMenu
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        controller.handleApplicationTermination { shouldTerminate in
            sender.reply(toApplicationShouldTerminate: shouldTerminate)
        }
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.regular)
    withExtendedLifetime(delegate) { app.run() }
}
