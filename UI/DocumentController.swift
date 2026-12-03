import AppKit
import UniformTypeIdentifiers

public enum StudioDocumentError: LocalizedError, Equatable {
    case fileAlreadyOpenInAnotherWindow(URL)

    public var errorDescription: String? {
        switch self {
        case .fileAlreadyOpenInAnotherWindow:
            return AppStrings.fileOpenInAnotherWindowTitle()
        }
    }

    public var recoverySuggestion: String? {
        switch self {
        case .fileAlreadyOpenInAnotherWindow(let url):
            return AppStrings.fileOpenInAnotherWindowMessage(url.lastPathComponent)
        }
    }
}

@MainActor
public final class StudioDocumentController {
    public static let shared = StudioDocumentController()

    public let recentStore: RecentDocumentsStore
    public let templateStore: TemplateStore
    public let untitledRecoveryDirectory: URL
    public private(set) var workspaces: [Workspace] = []
    private var activeNewProjectSheet: NewProjectSheet?
    private var welcomeHub: NewProjectSheet?
    private var cascadePoint = NSPoint.zero

    public var isWelcomeHubVisible: Bool { welcomeHub?.isVisible == true }

    public init(
        recentStore: RecentDocumentsStore = RecentDocumentsStore(),
        templateStore: TemplateStore = .shared,
        untitledRecoveryDirectory: URL? = nil
    ) {
        self.recentStore = recentStore
        self.templateStore = templateStore
        self.untitledRecoveryDirectory = untitledRecoveryDirectory ?? AutosaveCoordinator.defaultUntitledRecoveryDirectory
    }

    // MARK: - Canonical File Identity & Ownership

    public static func canonicalFileURL(for url: URL) -> URL {
        let standardized = url.standardizedFileURL
        let fm = FileManager.default
        if fm.fileExists(atPath: standardized.path) {
            return standardized.resolvingSymlinksInPath().standardizedFileURL
        }
        var tail: [String] = []
        var cursor = standardized
        while !fm.fileExists(atPath: cursor.path) {
            let parent = cursor.deletingLastPathComponent()
            if parent.path == cursor.path { break }
            tail.append(cursor.lastPathComponent)
            cursor = parent
        }
        var resolved = cursor.resolvingSymlinksInPath().standardizedFileURL
        for component in tail.reversed() {
            resolved.appendPathComponent(component)
        }
        return resolved.standardizedFileURL
    }

    public static func urlsReferToSameFile(_ lhs: URL, _ rhs: URL) -> Bool {
        let a = lhs.standardizedFileURL
        let b = rhs.standardizedFileURL
        let keys: Set<URLResourceKey> = [.fileResourceIdentifierKey, .volumeIdentifierKey]
        if let va = try? a.resourceValues(forKeys: keys),
           let vb = try? b.resourceValues(forKeys: keys),
           let idA = va.fileResourceIdentifier as? NSObject,
           let idB = vb.fileResourceIdentifier as? NSObject,
           let volA = va.volumeIdentifier as? NSObject,
           let volB = vb.volumeIdentifier as? NSObject {
            return idA.isEqual(idB) && volA.isEqual(volB)
        }

        let canonA = canonicalFileURL(for: a)
        let canonB = canonicalFileURL(for: b)
        if canonA.path == canonB.path {
            return true
        }
        if isCaseInsensitiveVolume(for: canonA) && isCaseInsensitiveVolume(for: canonB) {
            return canonA.path.caseInsensitiveCompare(canonB.path) == .orderedSame
        }
        return false
    }

    private static func isCaseInsensitiveVolume(for url: URL) -> Bool {
        let fm = FileManager.default
        var cursor = url
        while !fm.fileExists(atPath: cursor.path) {
            let parent = cursor.deletingLastPathComponent()
            if parent.path == cursor.path { break }
            cursor = parent
        }
        if let values = try? cursor.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey]),
           let caseSensitive = values.volumeSupportsCaseSensitiveNames {
            return !caseSensitive
        }
        return false
    }

    public func workspaceOwning(url: URL, excluding excluded: Workspace? = nil) -> Workspace? {
        workspaces.first { workspace in
            if let excluded, workspace === excluded { return false }
            guard let existingURL = workspace.fileURL else { return false }
            return Self.urlsReferToSameFile(existingURL, url)
        }
    }

    public var activeWorkspace: Workspace? {
        if let key = NSApp.keyWindow?.windowController as? Workspace {
            return key
        }
        if let main = NSApp.mainWindow?.windowController as? Workspace {
            return main
        }
        return workspaces.last
    }

    public func openInitialWorkspace() {
        guard workspaces.isEmpty else { return }
        _ = restoreUntitledRecoveries(activateWindows: true)
        if workspaces.isEmpty {
            showWelcomeHub()
        }
    }

    @discardableResult
    public func restoreUntitledRecoveries(activateWindows: Bool = true) -> [Workspace] {
        let candidates = AutosaveCoordinator.discoverUntitledRecoveries(in: untitledRecoveryDirectory)
        guard !candidates.isEmpty else { return [] }

        var restored: [Workspace] = []
        var openIDs = Set(workspaces.map { $0.currentDocument.documentID })
        for candidate in candidates {
            let doc = candidate.entry.document
            guard openIDs.insert(doc.documentID).inserted else { continue }
            let workspace = makeUnsavedWorkspace(
                document: doc,
                suggestedName: nil,
                hasUnsavedChanges: true
            )
            if let canonicalURL = workspace.recoveryJournalURL?.standardizedFileURL,
               candidate.url.standardizedFileURL != canonicalURL {
                if (try? workspace.flush()) != nil {
                    try? FileManager.default.removeItem(at: candidate.url)
                }
            }
            if activateWindows {
                present(workspace, activateWindow: true)
            }
            restored.append(workspace)
        }
        return restored
    }

    public func showWelcomeHub() {
        if let welcomeHub, welcomeHub.isVisible {
            welcomeHub.focus()
            return
        }
        let hub = NewProjectSheet(templateStore: templateStore, recentStore: recentStore)
        self.welcomeHub = hub
        hub.showWelcomeHub(onClose: { [weak self] in
            self?.welcomeHub = nil
        }) { [weak self] action in
            guard let self else { return }
            self.handleHubAction(action, parentWindow: nil)
        }
    }

    public func closeWelcomeHub() {
        guard let hub = welcomeHub else { return }
        welcomeHub = nil
        hub.close()
    }

    @discardableResult
    public func openFile(at url: URL, activateWindow: Bool = true) throws -> Workspace {
        guard url.isFileURL else {
            throw CocoaError(.fileReadUnsupportedScheme)
        }
        let standardized = url.standardizedFileURL
        let ext = standardized.pathExtension.lowercased()

        switch ext {
        case "1564":
            if let existing = workspaceOwning(url: standardized) {
                if activateWindow {
                    closeWelcomeHub()
                    existing.showWindow(nil)
                    existing.window?.makeKeyAndOrderFront(nil)
                    NSApp.activate(ignoringOtherApps: true)
                }
                recentStore.record(existing.fileURL ?? standardized)
                return existing
            }
            let workspace = try Workspace(fileURL: standardized, recentStore: recentStore)
            register(workspace)
            recentStore.record(standardized)
            if activateWindow { present(workspace, activateWindow: true) }
            return workspace

        case "fdx":
            let data = try Data(contentsOf: standardized)
            let baseName = standardized.deletingPathExtension().lastPathComponent
            let result = try FDXImporter.importWithReport(data, episodeTitle: baseName)
            let workspace = makeUnsavedWorkspace(document: result.document, suggestedName: baseName, hasUnsavedChanges: true)
            if result.report.hasNotices {
                workspace.markImportReport(result.report)
            }
            if activateWindow { present(workspace, activateWindow: true) }
            return workspace

        case "fountain":
            let data = try Data(contentsOf: standardized)
            let baseName = standardized.deletingPathExtension().lastPathComponent
            let result = try FountainImporter.importWithReport(data, episodeTitle: baseName)
            let workspace = makeUnsavedWorkspace(document: result.document, suggestedName: baseName, hasUnsavedChanges: true)
            if result.report.hasNotices {
                workspace.markImportReport(result.report)
            }
            if activateWindow { present(workspace, activateWindow: true) }
            return workspace

        case "txt":
            let data = try Data(contentsOf: standardized)
            let baseName = standardized.deletingPathExtension().lastPathComponent
            let plan = try ScreenplayNormalizer.plan(data)
            var doc = StudioDocument()
            doc.titlePage.title = baseName
            doc.episodes[0].title = baseName
            if !plan.isEmpty {
                let scenes = ScreenplayNormalizer.scenes(plan)
                if !scenes.isEmpty {
                    doc.episodes[0].acts[0].scenes = scenes
                }
            }
            try doc.validate()
            let workspace = makeUnsavedWorkspace(document: doc, suggestedName: baseName, hasUnsavedChanges: true)
            if activateWindow { present(workspace, activateWindow: true) }
            return workspace

        default:
            throw CocoaError(.fileReadUnknown)
        }
    }

    @discardableResult
    public func createNewDocument(kind: ProjectKind, title: String, saveURL: URL?, activateWindow: Bool = true) throws -> Workspace {
        let template: DocumentTemplate = (kind == .series) ? .tvSeries : .screenplay
        return try createNewDocument(template: template, title: title, saveURL: saveURL, activateWindow: activateWindow)
    }

    @discardableResult
    public func createNewDocument(
        template: DocumentTemplate,
        title: String,
        saveURL: URL?,
        activateWindow: Bool = true,
        includeStarterGuide: Bool? = nil,
        useTabularAVMode: Bool = false,
        language: AppLanguage = .current,
        allowOverwrite: Bool = false
    ) throws -> Workspace {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        var doc = StudioDocument()
        doc.applyTemplate(template)
        if !trimmed.isEmpty {
            doc.titlePage.title = trimmed
        }
        if template.isMultiEpisode {
            doc.episodes[0].title = template.layoutMode.usesChapterLabels
                ? AppStrings.chapterDefault(1, language)
                : AppStrings.episodeDefault(1, language)
        } else if template.layoutMode.isLiterary {
            doc.episodes[0].title = trimmed.isEmpty ? template.localizedName(language) : trimmed
        }

        let useStarterGuide = includeStarterGuide ?? StudioTemplatePreferences.includeStarterGuide
        if useTabularAVMode && template.supportsTabularAVMode {
            let rows = useStarterGuide
                ? TemplateStarterGuides.avTableRows(for: template, language: language)
                : AVScriptTable.defaultBlankRows()
            doc.avScriptTable = AVScriptTable(
                columns: AVScriptTable.defaultColumns(language: language),
                rows: rows,
                isTabularMode: true
            )
        } else if useStarterGuide {
            let guideElements = TemplateStarterGuides.elements(for: template, language: language)
            if !guideElements.isEmpty {
                doc.episodes[0].acts[0].scenes[0].elements = guideElements
            }
        } else if template.kind == .shortStory || template.kind == .poetry {
            doc.episodes[0].acts[0].scenes[0].elements = [ScriptElement(type: .action)]
        }

        if var targetURL = saveURL?.standardizedFileURL {
            if targetURL.pathExtension.lowercased() != "1564" {
                targetURL = targetURL.appendingPathExtension("1564")
            }
            if workspaceOwning(url: targetURL) != nil {
                throw StudioDocumentError.fileAlreadyOpenInAnotherWindow(targetURL)
            }
            if doc.titlePage.title.isEmpty {
                doc.titlePage.title = targetURL.deletingPathExtension().lastPathComponent
            }
            _ = try AtomicDocumentWriter.acquireDestination(
                StudioFileCodec.encode(doc),
                to: targetURL,
                allowOverwrite: allowOverwrite,
                backupDirectory: nil,
                backupLabel: "pre-new"
            )
            return try openFile(at: targetURL, activateWindow: activateWindow)
        } else {
            let workspace = makeUnsavedWorkspace(
                document: doc,
                suggestedName: trimmed.isEmpty ? nil : trimmed,
                hasUnsavedChanges: !trimmed.isEmpty
            )
            if activateWindow { present(workspace, activateWindow: true) }
            return workspace
        }
    }

    @discardableResult
    func duplicate(document: StudioDocument, sourceURL: URL?, activateWindow: Bool = true) throws -> Workspace {
        var copy = document
        copy.documentID = UUID()

        if let sourceURL = sourceURL?.standardizedFileURL {
            let targetURL = uniqueCopyURL(for: sourceURL)
            _ = try AtomicDocumentWriter.acquireDestination(
                StudioFileCodec.encode(copy),
                to: targetURL,
                allowOverwrite: false,
                backupDirectory: nil,
                backupLabel: "pre-duplicate"
            )
            return try openFile(at: targetURL, activateWindow: activateWindow)
        } else {
            let base = copy.titlePage.title.isEmpty ? AppStrings.untitledDocument() : copy.titlePage.title
            let suffix = AppStrings.duplicateSuffix()
            let suggested = "\(base) \(suffix)"
            if !copy.titlePage.title.isEmpty {
                copy.titlePage.title = suggested
            }
            let workspace = makeUnsavedWorkspace(document: copy, suggestedName: suggested, hasUnsavedChanges: true)
            if activateWindow { present(workspace, activateWindow: true) }
            return workspace
        }
    }

    public func showNewProjectSheet() {
        guard let parentWindow = activeWorkspace?.window else {
            showWelcomeHub()
            return
        }
        let sheet = NewProjectSheet(templateStore: templateStore, recentStore: recentStore)
        activeNewProjectSheet = sheet
        sheet.show(from: parentWindow) { [weak self] action in
            guard let self else { return }
            self.activeNewProjectSheet = nil
            self.handleHubAction(action, parentWindow: parentWindow)
        }
    }

    private func handleHubAction(_ action: NewProjectSheet.Action, parentWindow: NSWindow?) {
        switch action {
        case .startImmediately(let template, let name, let useTabularAVMode):
            welcomeHub = nil
            do {
                _ = try createNewDocument(
                    template: template,
                    title: name,
                    saveURL: nil,
                    activateWindow: true,
                    useTabularAVMode: useTabularAVMode
                )
            } catch {
                NSApp.presentError(error)
            }
        case .chooseLocation(let template, let name, let useTabularAVMode):
            welcomeHub = nil
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.studio1564]
            let defaultBase = name.isEmpty ? AppStrings.untitledDocument() : name
            panel.nameFieldStringValue = defaultBase + ".1564"
            let finish: (NSApplication.ModalResponse) -> Void = { [weak self] response in
                guard let self, response == .OK, let url = panel.url else { return }
                do {
                    _ = try self.createNewDocument(
                        template: template,
                        title: name,
                        saveURL: url,
                        activateWindow: true,
                        useTabularAVMode: useTabularAVMode,
                        allowOverwrite: true
                    )
                } catch {
                    NSApp.presentError(error)
                }
            }
            if let parent = parentWindow ?? activeWorkspace?.window {
                panel.beginSheetModal(for: parent, completionHandler: finish)
            } else {
                panel.begin(completionHandler: finish)
            }
        case .openRecent(let url):
            welcomeHub = nil
            if !FileManager.default.fileExists(atPath: url.path) {
                recentStore.remove(url)
                NSApp.presentError(CocoaError(.fileReadNoSuchFile))
                if workspaces.isEmpty { showWelcomeHub() }
                return
            }
            do {
                _ = try openFile(at: url, activateWindow: true)
            } catch {
                NSApp.presentError(error)
                if workspaces.isEmpty { showWelcomeHub() }
            }
        case .openFilePanel:
            showOpenPanel()
        }
    }

    public func showOpenPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.studio1564, .fdx, .fountain, .plainText]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        let finish: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard let self, response == .OK else { return }
            for url in panel.urls {
                do {
                    _ = try self.openFile(at: url, activateWindow: true)
                } catch {
                    NSApp.presentError(error)
                }
            }
        }
        if let parent = activeWorkspace?.window {
            panel.beginSheetModal(for: parent, completionHandler: finish)
        } else {
            panel.begin(completionHandler: finish)
        }
    }

    public func flushAll() throws {
        for workspace in workspaces {
            try workspace.flush()
        }
    }

    public func handleApplicationTermination(reply: @escaping (Bool) -> Void) -> NSApplication.TerminateReply {
        let snapshot = workspaces
        for workspace in snapshot {
            workspace.commitMarkedTextIfNeeded()
        }
        let hasDirtyWorkspace = snapshot.contains { $0.hasDirtyStateForTermination }
        if !hasDirtyWorkspace {
            do {
                try flushAll()
                for workspace in snapshot where workspace.fileURL == nil {
                    workspace.discardUnsavedChanges()
                }
                return .terminateNow
            } catch {
                NSApp.presentError(error)
                return .terminateCancel
            }
        }

        var deferredDiscardWorkspaces: [Workspace] = []

        func resolveNext(_ index: Int) {
            guard index < snapshot.count else {
                for workspace in deferredDiscardWorkspaces
                where workspaces.contains(where: { $0 === workspace }) && workspace.fileURL == nil {
                    workspace.discardUnsavedChanges()
                }
                reply(true)
                return
            }
            let workspace = snapshot[index]
            guard workspaces.contains(where: { $0 === workspace }) else {
                resolveNext(index + 1)
                return
            }
            workspace.resolveDirtyStateBeforeClosing(deferDiscard: true) { outcome in
                switch outcome {
                case .proceed:
                    resolveNext(index + 1)
                case .proceedDeferredDiscard:
                    deferredDiscardWorkspaces.append(workspace)
                    resolveNext(index + 1)
                case .cancel:
                    reply(false)
                }
            }
        }

        DispatchQueue.main.async {
            resolveNext(0)
        }
        return .terminateLater
    }

    private func makeUnsavedWorkspace(document: StudioDocument, suggestedName: String?, hasUnsavedChanges: Bool) -> Workspace {
        let workspace = Workspace(
            unsavedDocument: document,
            suggestedName: suggestedName,
            hasUnsavedChanges: hasUnsavedChanges,
            recentStore: recentStore,
            recoveryDirectory: untitledRecoveryDirectory
        )
        register(workspace)
        return workspace
    }

    private func register(_ workspace: Workspace) {
        workspaces.append(workspace)
        workspace.onClose = { [weak self] closed in
            self?.workspaces.removeAll { $0 === closed }
        }
        workspace.onBecomeKey = { [weak self] active in
            if let url = active.fileURL {
                self?.recentStore.setLastActive(url)
            }
        }
        workspace.onCheckFileOwnership = { [weak self] requesting, targetURL in
            self?.workspaceOwning(url: targetURL, excluding: requesting)
        }
        workspace.onDuplicateRequest = { [weak self] doc, sourceURL in
            guard let self else { return }
            do {
                _ = try self.duplicate(document: doc, sourceURL: sourceURL, activateWindow: true)
            } catch {
                NSApp.presentError(error)
            }
        }
    }

    private func present(_ workspace: Workspace, activateWindow: Bool) {
        if activateWindow {
            closeWelcomeHub()
        }
        if let window = workspace.window {
            if workspaces.count > 1 {
                cascadePoint = window.cascadeTopLeft(from: cascadePoint)
            } else {
                window.center()
                cascadePoint = NSPoint(x: window.frame.minX, y: window.frame.maxY)
            }
        }
        if activateWindow {
            workspace.showWindow(nil)
            workspace.window?.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private func uniqueCopyURL(for sourceURL: URL) -> URL {
        let directory = sourceURL.deletingLastPathComponent()
        let base = sourceURL.deletingPathExtension().lastPathComponent
        let suffix = AppStrings.duplicateSuffix()
        var candidate = directory.appendingPathComponent("\(base) \(suffix).1564")
        var counter = 2
        while FileManager.default.fileExists(atPath: candidate.path) || workspaceOwning(url: candidate) != nil {
            candidate = directory.appendingPathComponent("\(base) \(suffix) \(counter).1564")
            counter += 1
        }
        return candidate
    }
}
