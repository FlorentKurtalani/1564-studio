import AppKit
import XCTest
@testable import Studio

@MainActor
final class P0DataSafetyTests: XCTestCase {
    private func makeIsolatedController(recoveryDir: URL) throws -> (StudioDocumentController, String, UserDefaults) {
        let suiteName = "studio.1564.test.p0.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        let store = RecentDocumentsStore(defaults: defaults, postNotifications: false)
        let controller = StudioDocumentController(recentStore: store, untitledRecoveryDirectory: recoveryDir)
        return (controller, suiteName, defaults)
    }

    // MARK: - P0-1: ⌘Q Must Never Drop Unsaved Untitled Projects

    func testP0_1_QuitWithDirtyUntitledReturnsTerminateLaterAndCancelAborts() throws {
        _ = NSApplication.shared
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("1564-p01-\(UUID().uuidString)")
        let recoveryDir = tempDir.appendingPathComponent("Recovery")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let (controller, suiteName, defaults) = try makeIsolatedController(recoveryDir: recoveryDir)
        defer { defaults.removePersistentDomain(forName: suiteName) }

        // Clean untitled workspace terminates immediately.
        let cleanWS = try controller.createNewDocument(kind: .singleScript, title: "", saveURL: nil, activateWindow: false)
        XCTAssertFalse(cleanWS.hasUnsavedChanges)
        let cleanReply = controller.handleApplicationTermination { _ in
            XCTFail("Immediate .terminateNow must not invoke async reply")
        }
        XCTAssertEqual(cleanReply, .terminateNow)

        // Make two dirty untitled workspaces.
        cleanWS.textAdapter.replace(NSRange(location: 0, length: 0), text: "Skena e pashkruar 1")
        XCTAssertTrue(cleanWS.hasUnsavedChanges)
        let secondWS = try controller.createNewDocument(kind: .singleScript, title: "Draft 2", saveURL: nil, activateWindow: false)
        secondWS.textAdapter.replace(NSRange(location: 0, length: 0), text: "Skena e pashkruar 2")
        XCTAssertTrue(secondWS.hasUnsavedChanges)
        defer {
            cleanWS.window?.close()
            secondWS.window?.close()
        }

        // Case 1: Cancel on first dirty window aborts quit immediately without prompting the second.
        var promptOrder: [Workspace] = []
        cleanWS.unsavedChangesPromptHandler = { ws, decide in
            promptOrder.append(ws)
            decide(.cancel)
        }
        secondWS.unsavedChangesPromptHandler = { ws, decide in
            promptOrder.append(ws)
            decide(.dontSave)
        }

        let cancelExp = expectation(description: "Cancel aborts termination")
        var cancelOutcome: Bool?
        let cancelReply = controller.handleApplicationTermination { shouldTerminate in
            cancelOutcome = shouldTerminate
            cancelExp.fulfill()
        }
        XCTAssertEqual(cancelReply, .terminateLater)
        wait(for: [cancelExp], timeout: 2.0)
        XCTAssertEqual(cancelOutcome, false)
        XCTAssertEqual(promptOrder.count, 1)
        XCTAssertTrue(promptOrder[0] === cleanWS)
        XCTAssertTrue(cleanWS.hasUnsavedChanges)

        // Case 2: Save on first window + Don't Save on second resolves sequentially and replies true.
        try secondWS.flush()
        let secondRecoveryURL = try XCTUnwrap(secondWS.recoveryJournalURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: secondRecoveryURL.path))

        let savedDestination = tempDir.appendingPathComponent("SavedOnQuit.1564")
        promptOrder.removeAll()
        cleanWS.unsavedChangesPromptHandler = { ws, decide in
            promptOrder.append(ws)
            decide(.save)
        }
        cleanWS.saveAsPromptHandler = { _, pick in
            pick(savedDestination)
        }
        secondWS.unsavedChangesPromptHandler = { ws, decide in
            promptOrder.append(ws)
            decide(.dontSave)
        }

        let allowExp = expectation(description: "Resolved windows allow termination")
        var allowOutcome: Bool?
        let allowReply = controller.handleApplicationTermination { shouldTerminate in
            allowOutcome = shouldTerminate
            allowExp.fulfill()
        }
        XCTAssertEqual(allowReply, .terminateLater)
        wait(for: [allowExp], timeout: 2.0)
        XCTAssertEqual(allowOutcome, true)
        XCTAssertEqual(promptOrder.count, 2)
        XCTAssertTrue(promptOrder[0] === cleanWS)
        XCTAssertTrue(promptOrder[1] === secondWS)
        XCTAssertEqual(cleanWS.fileURL, savedDestination.standardizedFileURL)
        XCTAssertFalse(cleanWS.hasUnsavedChanges)
        XCTAssertTrue(FileManager.default.fileExists(atPath: savedDestination.path))
        let persisted = try StudioFileCodec.decode(Data(contentsOf: savedDestination))
        XCTAssertTrue(persisted.episodes[0].acts[0].scenes[0].elements[0].text.contains("SKENA E PASHKRUAR 1"))
        // Don't Save cleaned up untitled recovery file.
        XCTAssertFalse(FileManager.default.fileExists(atPath: secondRecoveryURL.path))
    }

    // MARK: - P0-2: Failed Save As Must Not Kill Autosave on the Original File

    func testP0_2_FailedSaveAsPreservesOriginalAutosaveAndDirtyState() throws {
        _ = NSApplication.shared
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("1564-p02-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let originalURL = tempDir.appendingPathComponent("Original.1564")
        var initialDoc = StudioDocument()
        initialDoc.episodes[0].acts[0].scenes[0].elements = [
            ScriptElement(type: .action, runs: [TextRun(text: "Versioni fillestar.")])
        ]
        try AtomicDocumentWriter.write(StudioFileCodec.encode(initialDoc), to: originalURL)

        let workspace = try Workspace(fileURL: originalURL)
        defer { workspace.window?.close() }

        // Edit the document so AutosaveCoordinator has a pending dirty change.
        workspace.textAdapter.replace(NSRange(location: 0, length: workspace.textView.string.utf16.count), text: "Ndryshimi kritik që nuk duhet humbur.")
        XCTAssertTrue(workspace.hasUnsavedChanges)

        // Create a directory at the destination .1564 path so atomic write deterministically fails.
        let blockedDestination = tempDir.appendingPathComponent("Blocked.1564")
        try FileManager.default.createDirectory(at: blockedDestination, withIntermediateDirectories: true)

        XCTAssertThrowsError(try workspace.saveDocumentAs(to: blockedDestination))

        // Original URL, dirty state, and pending autosave must all remain intact.
        XCTAssertEqual(workspace.fileURL, originalURL.standardizedFileURL)
        XCTAssertTrue(workspace.hasUnsavedChanges)

        // Flushing the original workspace must still persist the pending edit to originalURL.
        try workspace.flush()
        XCTAssertFalse(workspace.hasUnsavedChanges)
        let savedOriginal = try StudioFileCodec.decode(Data(contentsOf: originalURL))
        XCTAssertEqual(
            savedOriginal.episodes[0].acts[0].scenes[0].elements[0].text,
            "Ndryshimi kritik që nuk duhet humbur."
        )
    }

    // MARK: - P0-3: Prevent Two Windows From Writing to the Same File

    func testP0_3_DualWindowFileOwnershipCanonicalizesSymlinksAndBlocksConflict() throws {
        _ = NSApplication.shared
        let folderName = "1564-p03-\(UUID().uuidString)"
        let privateDir = URL(fileURLWithPath: "/private/tmp/\(folderName)", isDirectory: true)
        let symlinkDir = URL(fileURLWithPath: "/tmp/\(folderName)", isDirectory: true)
        let recoveryDir = privateDir.appendingPathComponent("Recovery", isDirectory: true)
        try FileManager.default.createDirectory(at: privateDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: privateDir) }

        let (controller, suiteName, defaults) = try makeIsolatedController(recoveryDir: recoveryDir)
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let fileViaPrivate = privateDir.appendingPathComponent("Shared.1564")
        let fileViaTmp = symlinkDir.appendingPathComponent("Shared.1564")

        // Verify non-existent path canonicalization matches across /tmp and /private/tmp.
        let nonExistentA = symlinkDir.appendingPathComponent("FutureSubdir/Script.1564")
        let nonExistentB = privateDir.appendingPathComponent("FutureSubdir/Script.1564")
        XCTAssertTrue(StudioDocumentController.urlsReferToSameFile(nonExistentA, nonExistentB))

        // Window 1 creates and owns Shared.1564 via /private/tmp.
        let ws1 = try controller.createNewDocument(kind: .singleScript, title: "Origjinali", saveURL: fileViaPrivate, activateWindow: false)
        defer { ws1.window?.close() }
        ws1.textAdapter.replace(NSRange(location: 0, length: 0), text: "Teksti i Dritares 1")
        try ws1.flush()

        // Opening via /tmp/... must focus & return Window 1 instead of opening a second window.
        let reopened = try controller.openFile(at: fileViaTmp, activateWindow: false)
        XCTAssertTrue(reopened === ws1)
        XCTAssertEqual(controller.workspaces.count, 1)

        // Window 2 attempting Save As to /tmp/... (same underlying file) must be blocked.
        let ws2 = try controller.createNewDocument(kind: .singleScript, title: "Dritarja 2", saveURL: nil, activateWindow: false)
        defer { ws2.window?.close() }
        ws2.textAdapter.replace(NSRange(location: 0, length: 0), text: "Mbishkrim i rrezikshëm")
        XCTAssertThrowsError(try ws2.saveDocumentAs(to: fileViaTmp)) { error in
            guard case StudioDocumentError.fileAlreadyOpenInAnotherWindow = error else {
                XCTFail("Expected fileAlreadyOpenInAnotherWindow, got \(error)")
                return
            }
        }
        XCTAssertNil(ws2.fileURL)

        // Creating a new document at the same /tmp/... path must also be blocked.
        XCTAssertThrowsError(try controller.createNewDocument(kind: .singleScript, title: "Konflikt", saveURL: fileViaTmp, activateWindow: false)) { error in
            guard case StudioDocumentError.fileAlreadyOpenInAnotherWindow = error else {
                XCTFail("Expected fileAlreadyOpenInAnotherWindow, got \(error)")
                return
            }
        }

        // Confirm Window 1's file on disk was never overwritten.
        let onDisk = try StudioFileCodec.decode(Data(contentsOf: fileViaPrivate))
        XCTAssertEqual(onDisk.episodes[0].acts[0].scenes[0].elements[0].text, "TEKSTI I DRITARES 1")
    }

    // MARK: - P0-4: Bind .recovery Files to Document Identity & Base Revision

    func testP0_4_RecoveryIdentityBaseRevisionSaveAsCleanupAndIOErrorSeparation() throws {
        _ = NSApplication.shared
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("1564-p04-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let fileURL = tempDir.appendingPathComponent("Script.1564")
        let recoveryURL = fileURL.appendingPathExtension("recovery")

        // 1. Write v1, record recovery based on v1, then advance primary file to v2.
        var docV1 = StudioDocument()
        docV1.titlePage.title = "Draft V1"
        let v1Data = try StudioFileCodec.encode(docV1)
        try AtomicDocumentWriter.write(v1Data, to: fileURL)

        let coord1 = AutosaveCoordinator(file: fileURL)
        _ = try coord1.reopen()
        var crashedEdit = docV1
        crashedEdit.titlePage.title = "Stale Crash Edit"
        let baseMTime = (try? fileURL.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate?.timeIntervalSince1970
        try coord1.journal.record(
            document: crashedEdit,
            baseModifiedTimestamp: baseMTime,
            baseHash: StudioFileCodec.sha256Hex(v1Data)
        )

        var docV2 = docV1
        docV2.titlePage.title = "Newer Saved V2"
        try AtomicDocumentWriter.write(StudioFileCodec.encode(docV2), to: fileURL)

        let reopenStale = AutosaveCoordinator(file: fileURL)
        let loadedAfterStale = try reopenStale.reopen()
        XCTAssertEqual(loadedAfterStale.titlePage.title, "Newer Saved V2")
        XCTAssertNotNil(reopenStale.ignoredRecoveryURL)
        XCTAssertNil(reopenStale.quarantinedRecoveryURL)
        XCTAssertFalse(FileManager.default.fileExists(atPath: recoveryURL.path))

        // 2. Foreign .recovery with mismatched documentID is rejected and does not overwrite primary.
        var foreignDoc = StudioDocument()
        foreignDoc.titlePage.title = "Foreign Document"
        try RecoveryJournal(url: recoveryURL).record(
            document: foreignDoc,
            baseModifiedTimestamp: nil,
            baseHash: nil
        )
        let reopenForeign = AutosaveCoordinator(file: fileURL)
        let loadedAfterForeign = try reopenForeign.reopen()
        XCTAssertEqual(loadedAfterForeign.documentID, docV2.documentID)
        XCTAssertEqual(loadedAfterForeign.titlePage.title, "Newer Saved V2")
        XCTAssertNotNil(reopenForeign.ignoredRecoveryURL)
        XCTAssertFalse(FileManager.default.fileExists(atPath: recoveryURL.path))

        // 3. Save As archives and verifies any existing destination .recovery BEFORE clearing it so recovery edits remain recoverable.
        let saveAsTarget = tempDir.appendingPathComponent("TargetSaveAs.1564")
        let staleTargetRecovery = saveAsTarget.appendingPathExtension("recovery")
        try RecoveryJournal(url: staleTargetRecovery).record(
            document: foreignDoc,
            baseModifiedTimestamp: nil,
            baseHash: nil
        )
        let originalRecoveryBytes = try Data(contentsOf: staleTargetRecovery)
        XCTAssertTrue(FileManager.default.fileExists(atPath: staleTargetRecovery.path))

        let ws = Workspace(unsavedDocument: docV2, recoveryDirectory: tempDir.appendingPathComponent("UntitledRec"))
        defer { ws.window?.close() }
        try ws.saveDocumentAs(to: saveAsTarget)
        XCTAssertFalse(FileManager.default.fileExists(atPath: staleTargetRecovery.path))
        let archivedRecoveryURL = try XCTUnwrap(ws.lastDestinationArchive?.recoveryBackupURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: archivedRecoveryURL.path))
        XCTAssertEqual(try Data(contentsOf: archivedRecoveryURL), originalRecoveryBytes)
        let recoveredFromArchive = try XCTUnwrap(try RecoveryJournal(url: archivedRecoveryURL).recover())
        XCTAssertEqual(recoveredFromArchive.documentID, foreignDoc.documentID)
        XCTAssertEqual(recoveredFromArchive.titlePage.title, "Foreign Document")

        // 4. Write I/O error during recovery replay must NOT quarantine a valid recovery journal as corrupt.
        let ioDir = tempDir.appendingPathComponent("IOProtected")
        try FileManager.default.createDirectory(at: ioDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: ioDir.path) }

        let ioFile = ioDir.appendingPathComponent("Protected.1564")
        let ioRecovery = ioFile.appendingPathExtension("recovery")
        var baseDoc = StudioDocument()
        baseDoc.titlePage.title = "Base"
        let baseData = try StudioFileCodec.encode(baseDoc)
        try AtomicDocumentWriter.write(baseData, to: ioFile)
        let ioBaseMTime = (try? ioFile.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate?.timeIntervalSince1970

        var validRecovered = baseDoc
        validRecovered.titlePage.title = "Valid Uncommitted Edit"
        try RecoveryJournal(url: ioRecovery).record(
            document: validRecovered,
            baseModifiedTimestamp: ioBaseMTime,
            baseHash: StudioFileCodec.sha256Hex(baseData)
        )

        // Make directory read-only so AtomicDocumentWriter.write fails with a write I/O error.
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: ioDir.path)
        let failingReopen = AutosaveCoordinator(file: ioFile)
        XCTAssertThrowsError(try failingReopen.reopen())
        XCTAssertNil(failingReopen.quarantinedRecoveryURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: ioRecovery.path))

        // Restore write permissions and confirm the un-quarantined recovery replays cleanly.
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: ioDir.path)
        let recoveredDoc = try AutosaveCoordinator(file: ioFile).reopen()
        XCTAssertEqual(recoveredDoc.titlePage.title, "Valid Uncommitted Edit")
    }

    // MARK: - P0-5: Switching Episodes Must Never Leave Stale Find/Replace Ranges

    func testP0_5_SwitchingEpisodesClearsFindAndPreventsStaleReplace() {
        _ = NSApplication.shared
        var doc = StudioDocument()
        doc.episodes[0].title = "Episodi 1"
        doc.episodes[0].acts[0].scenes[0].elements = [
            ScriptElement(type: .action, runs: [TextRun(text: "Çelësi i artë ndodhet mbi tavolinë.")])
        ]
        var ep2 = Episode(title: "Episodi 2")
        ep2.acts[0].scenes[0].elements = [
            ScriptElement(type: .action, runs: [TextRun(text: "Besa ecën ngadalë përgjatë bulevardit.")])
        ]
        doc.episodes.append(ep2)

        let workspace = Workspace(unsavedDocument: doc)
        defer { workspace.window?.close() }

        workspace.showFindAndReplace()
        workspace.findReplaceBar.query = "Çelësi"
        workspace.findReplaceBar.replacementText = "Kyçi"
        XCTAssertEqual(workspace.findReplaceBar.matches.count, 1)

        // Switch from Episode 0 to Episode 1: highlights and matches must refresh immediately.
        workspace.selectEpisode(1)
        XCTAssertTrue(workspace.findReplaceBar.matches.isEmpty)
        XCTAssertNil(workspace.findReplaceBar.activeMatchIndex)

        // Triggering Replace after switching episodes must leave Episode 1 untouched.
        let episode1Before = workspace.currentDocument.episodes[1].acts[0].scenes[0].elements[0].text
        workspace.findReplaceBar.replaceCurrentAction()
        XCTAssertEqual(workspace.currentDocument.episodes[1].acts[0].scenes[0].elements[0].text, episode1Before)

        // Standalone defense-in-depth check: even without onEpisodeChange, stale episode/revision refuses to mutate Episode 1.
        let standaloneView = ScreenplayTextView(document: doc)
        let standaloneBar = FindReplaceBar(frame: NSRect(x: 0, y: 0, width: 640, height: 72))
        standaloneBar.editor = standaloneView
        standaloneBar.query = "Çelësi"
        standaloneBar.replacementText = "WRONG"
        XCTAssertEqual(standaloneBar.matches.count, 1)

        standaloneView.adapter.navigate(episode: 1, focus: false)
        standaloneBar.replaceCurrentAction()
        XCTAssertEqual(
            standaloneView.adapter.document.episodes[1].acts[0].scenes[0].elements[0].text,
            "Besa ecën ngadalë përgjatë bulevardit."
        )
        XCTAssertTrue(standaloneBar.matches.isEmpty)
    }

    // MARK: - P0-6: Finalize IME Marked Text BEFORE Snapshotting Model

    func testP0_6_IMEMarkedTextPreservedAcrossSceneNumbersTypographyAndTitlePage() {
        _ = NSApplication.shared
        var doc = StudioDocument()
        doc.episodes[0].acts[0].scenes[0].elements = [
            ScriptElement(type: .action, runs: [TextRun(text: "Skena: ")])
        ]

        let workspace = Workspace(unsavedDocument: doc)
        defer { workspace.window?.close() }
        let editor = workspace.textView

        // 1. Active IME composition preserved across Scene Numbers toggle.
        let end0 = editor.string.utf16.count
        editor.setSelectedRange(NSRange(location: end0, length: 0))
        editor.setMarkedText("dritëç", selectedRange: NSRange(location: 6, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertTrue(editor.hasMarkedText())

        workspace.applySceneNumbering(SceneNumberingConfig(mode: .both, startNumber: 5))
        XCTAssertFalse(editor.hasMarkedText())
        XCTAssertEqual(workspace.currentDocument.sceneNumbering, SceneNumberingConfig(mode: .both, startNumber: 5))
        XCTAssertEqual(workspace.currentDocument.episodes[0].acts[0].scenes[0].elements[0].text, "Skena: dritëç")

        // 2. Active IME composition preserved across TypographyProfile apply.
        let end1 = editor.string.utf16.count
        editor.setSelectedRange(NSRange(location: end1, length: 0))
        editor.setMarkedText(" ëndërr", selectedRange: NSRange(location: 7, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertTrue(editor.hasMarkedText())

        var customProfile = TypographyProfile.a4Standard
        customProfile.update(.general, style: ResolvedTypographyStyle(
            fontFamily: "Georgia",
            fontSize: 13,
            isBold: false,
            isItalic: false,
            isUnderline: false,
            capitalization: .normal
        ))
        workspace.applyTypographyProfile(customProfile)
        XCTAssertFalse(editor.hasMarkedText())
        XCTAssertEqual(workspace.currentDocument.typographyProfile, customProfile)
        XCTAssertEqual(workspace.currentDocument.episodes[0].acts[0].scenes[0].elements[0].text, "Skena: dritëç ëndërr")

        // 3. Active IME composition preserved across Title Page apply.
        let end2 = editor.string.utf16.count
        editor.setSelectedRange(NSRange(location: end2, length: 0))
        editor.setMarkedText(" çelës", selectedRange: NSRange(location: 6, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertTrue(editor.hasMarkedText())

        var titlePage = TitlePage()
        titlePage.title = "Nata e Qetë"
        titlePage.author = "Arta Çela"
        workspace.applyTitlePage(titlePage)
        XCTAssertFalse(editor.hasMarkedText())
        XCTAssertEqual(workspace.currentDocument.titlePage, titlePage)
        XCTAssertEqual(workspace.currentDocument.episodes[0].acts[0].scenes[0].elements[0].text, "Skena: dritëç ëndërr çelës")
    }

    // MARK: - P0-7: Prevent Continuous Typing From Starving Recovery + Untitled Recovery

    func testP0_7_ContinuousTypingFlushesRecoveryBeforeMaxAgeAndUntitledRecoveryLifecycle() throws {
        _ = NSApplication.shared
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("1564-p07-\(UUID().uuidString)")
        let recoveryDir = tempDir.appendingPathComponent("Recovery")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // Default max-age deadline is 2.0s.
        let fileURL = tempDir.appendingPathComponent("Continuous.1564")
        XCTAssertEqual(AutosaveCoordinator(file: fileURL).maxJournalAge, 2.0, accuracy: 0.001)

        // Continuous 100ms typing must still flush .recovery before max-age deadline (0.6s here) even though 0.25s debounce keeps resetting.
        let coordinator = AutosaveCoordinator(
            file: fileURL,
            journalDebounce: 0.25,
            commitDebounce: 0.45,
            maxJournalAge: 0.60
        )
        defer { coordinator.cancelPending() }

        var doc = StudioDocument()
        let recoveryURL = coordinator.journal.url
        for step in 1...10 {
            doc.titlePage.title = "Keystroke \(step)"
            coordinator.changed(doc)
            Thread.sleep(forTimeInterval: 0.10)
        }

        // After 1.0s of unbroken 100ms typing, max-age (0.60s) must have flushed .recovery while primary commit debounce (0.45s) stayed deferred.
        XCTAssertTrue(FileManager.default.fileExists(atPath: recoveryURL.path))
        let recovered = try XCTUnwrap(coordinator.journal.recover())
        XCTAssertTrue(recovered.titlePage.title.hasPrefix("Keystroke "))

        // Untitled recovery lifecycle: write -> explicit Save cleans up, Don't Save cleans up, clean close cleans up.
        let wsSave = Workspace(unsavedDocument: StudioDocument(), recoveryDirectory: recoveryDir)
        let wsSaveRecovery = try XCTUnwrap(wsSave.recoveryJournalURL)
        XCTAssertEqual(wsSaveRecovery, recoveryDir.appendingPathComponent("\(wsSave.currentDocument.documentID.uuidString).recovery"))
        wsSave.textAdapter.replace(NSRange(location: 0, length: 0), text: "Untitled text before Save")
        try wsSave.flush()
        XCTAssertTrue(FileManager.default.fileExists(atPath: wsSaveRecovery.path))
        let savedPath = tempDir.appendingPathComponent("SavedFromUntitled.1564")
        try wsSave.saveDocumentAs(to: savedPath)
        XCTAssertFalse(FileManager.default.fileExists(atPath: wsSaveRecovery.path))
        wsSave.window?.close()

        let wsDiscard = Workspace(unsavedDocument: StudioDocument(), recoveryDirectory: recoveryDir)
        let wsDiscardRecovery = try XCTUnwrap(wsDiscard.recoveryJournalURL)
        wsDiscard.textAdapter.replace(NSRange(location: 0, length: 0), text: "Untitled text before Don't Save")
        try wsDiscard.flush()
        XCTAssertTrue(FileManager.default.fileExists(atPath: wsDiscardRecovery.path))
        wsDiscard.discardUnsavedChanges()
        XCTAssertFalse(FileManager.default.fileExists(atPath: wsDiscardRecovery.path))
        wsDiscard.window?.close()

        let wsClose = Workspace(unsavedDocument: StudioDocument(), recoveryDirectory: recoveryDir)
        let wsCloseRecovery = try XCTUnwrap(wsClose.recoveryJournalURL)
        wsClose.textAdapter.replace(NSRange(location: 0, length: 0), text: "Untitled text before clean close")
        try wsClose.flush()
        XCTAssertTrue(FileManager.default.fileExists(atPath: wsCloseRecovery.path))
        wsClose.window?.close()
        XCTAssertFalse(FileManager.default.fileExists(atPath: wsCloseRecovery.path))
    }

    // MARK: - C1: Paired Safety Archive for Destination Primary + Orphaned Recovery Across Save As, New, and Rename

    func testC1_OrphanedAndPairedDestinationRecoveryJournalsAreArchivedAndVerifiedBeforeRemoval() throws {
        _ = NSApplication.shared
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("1564-c1-dest-recovery-\(UUID().uuidString)", isDirectory: true)
        let recoveryDir = tempDir.appendingPathComponent("UntitledRec", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let (controller, suiteName, defaults) = try makeIsolatedController(recoveryDir: recoveryDir)
        defer { defaults.removePersistentDomain(forName: suiteName) }

        func makeDoc(_ title: String, _ text: String) -> StudioDocument {
            var doc = StudioDocument()
            doc.titlePage.title = title
            doc.episodes[0].acts[0].scenes[0].elements = [
                ScriptElement(type: .action, runs: [TextRun(text: text)])
            ]
            return doc
        }

        // 1. Orphaned destination .recovery WITHOUT primary on Save As -> verified archive created before journal removal.
        let orphanSaveAsTarget = tempDir.appendingPathComponent("OrphanSaveAs.1564")
        let orphanSaveAsRecovery = orphanSaveAsTarget.appendingPathExtension("recovery")
        let orphanDoc = makeDoc("Orphaned Draft", "Uncommitted orphaned scene.")
        try RecoveryJournal(url: orphanSaveAsRecovery).record(
            document: orphanDoc,
            baseModifiedTimestamp: nil,
            baseHash: nil
        )
        let orphanBackupDir = tempDir.appendingPathComponent("OrphanBackups", isDirectory: true)
        try FileManager.default.createDirectory(at: orphanBackupDir, withIntermediateDirectories: true)

        // If backup directory is read-only, Save As MUST fail and preserve the orphaned destination .recovery untouched.
        let readOnlyBackupDir = tempDir.appendingPathComponent("ReadOnlyBackups", isDirectory: true)
        try FileManager.default.createDirectory(at: readOnlyBackupDir, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: readOnlyBackupDir.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: readOnlyBackupDir.path) }

        let wsOrphan = Workspace(unsavedDocument: makeDoc("New Script", "Fresh text."), recoveryDirectory: recoveryDir)
        defer { wsOrphan.window?.close() }

        XCTAssertThrowsError(try wsOrphan.saveDocumentAs(to: orphanSaveAsTarget, allowOverwrite: false, backupDirectory: readOnlyBackupDir)) { error in
            guard case AutosaveError.backupRequiredBeforeOverwrite = error else {
                XCTFail("Expected backupRequiredBeforeOverwrite, got \(error)")
                return
            }
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: orphanSaveAsRecovery.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: orphanSaveAsTarget.path))

        // With writable backup directory, Save As archives the orphaned journal, verifies it, writes target, and clears active journal.
        try wsOrphan.saveDocumentAs(to: orphanSaveAsTarget, allowOverwrite: false, backupDirectory: orphanBackupDir)
        XCTAssertFalse(FileManager.default.fileExists(atPath: orphanSaveAsRecovery.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: orphanSaveAsTarget.path))
        let orphanArchiveURL = try XCTUnwrap(wsOrphan.lastDestinationArchive?.recoveryBackupURL)
        XCTAssertNil(wsOrphan.lastDestinationArchive?.primaryBackupURL)
        let restoredOrphan = try XCTUnwrap(try RecoveryJournal(url: orphanArchiveURL).recover())
        XCTAssertEqual(restoredOrphan.documentID, orphanDoc.documentID)
        XCTAssertEqual(restoredOrphan.episodes[0].acts[0].scenes[0].elements[0].text, "Uncommitted orphaned scene.")

        // 2. Paired primary + .recovery on explicit overwrite Save As -> BOTH archived as a matched pair.
        let pairedTarget = tempDir.appendingPathComponent("PairedTarget.1564")
        let pairedPrimaryDoc = makeDoc("Existing Primary", "Primary text.")
        let pairedRecoveryDoc = makeDoc("Existing Recovery", "Newer unsaved recovery text.")
        let pairedPrimaryBytes = try StudioFileCodec.encode(pairedPrimaryDoc)
        try AtomicDocumentWriter.write(pairedPrimaryBytes, to: pairedTarget)
        try RecoveryJournal(url: pairedTarget.appendingPathExtension("recovery")).record(
            document: pairedRecoveryDoc,
            baseModifiedTimestamp: nil,
            baseHash: nil
        )
        let pairedBackupDir = tempDir.appendingPathComponent("PairedBackups", isDirectory: true)
        try FileManager.default.createDirectory(at: pairedBackupDir, withIntermediateDirectories: true)

        let wsOverwrite = Workspace(unsavedDocument: makeDoc("Replacement", "Overwriting text."), recoveryDirectory: recoveryDir)
        defer { wsOverwrite.window?.close() }
        try wsOverwrite.saveDocumentAs(to: pairedTarget, allowOverwrite: true, backupDirectory: pairedBackupDir)

        let archive = try XCTUnwrap(wsOverwrite.lastDestinationArchive)
        let primaryArchive = try XCTUnwrap(archive.primaryBackupURL)
        let recoveryArchive = try XCTUnwrap(archive.recoveryBackupURL)
        XCTAssertEqual(try Data(contentsOf: primaryArchive), pairedPrimaryBytes)
        XCTAssertEqual(try RecoveryJournal(url: recoveryArchive).recover()?.titlePage.title, "Existing Recovery")
        // Verify paired prefix matches (same stem, label, timestamp, and UUID suffix).
        let primaryPrefix = primaryArchive.lastPathComponent.replacingOccurrences(of: ".1564.backup", with: "")
        let recoveryPrefix = recoveryArchive.lastPathComponent.replacingOccurrences(of: ".1564.recovery.backup", with: "")
        XCTAssertEqual(primaryPrefix, recoveryPrefix)
        XCTAssertFalse(FileManager.default.fileExists(atPath: pairedTarget.appendingPathExtension("recovery").path))

        // 3. Orphaned destination .recovery on createNewDocument -> archived and recoverable.
        let newDir = tempDir.appendingPathComponent("NewDir", isDirectory: true)
        try FileManager.default.createDirectory(at: newDir, withIntermediateDirectories: true)
        let newTarget = newDir.appendingPathComponent("BrandNew.1564")
        let newOrphanRec = newTarget.appendingPathExtension("recovery")
        let newOrphanDoc = makeDoc("New Target Orphan", "Saved from New overwrite.")
        try RecoveryJournal(url: newOrphanRec).record(document: newOrphanDoc, baseModifiedTimestamp: nil, baseHash: nil)

        let createdWS = try controller.createNewDocument(kind: .singleScript, title: "Fresh", saveURL: newTarget, activateWindow: false)
        defer { createdWS.window?.close() }
        XCTAssertFalse(FileManager.default.fileExists(atPath: newOrphanRec.path))
        let newArchives = try FileManager.default.contentsOfDirectory(at: newDir, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasSuffix(".1564.recovery.backup") }
        XCTAssertEqual(newArchives.count, 1)
        XCTAssertEqual(try RecoveryJournal(url: newArchives[0]).recover()?.titlePage.title, "New Target Orphan")

        // 4. Orphaned destination .recovery on renameFileOnDisk -> archived and recoverable.
        let renameOrphanTarget = newDir.appendingPathComponent("RenamedScript.1564")
        let renameOrphanRec = renameOrphanTarget.appendingPathExtension("recovery")
        let renameOrphanDoc = makeDoc("Rename Orphan", "Saved before rename.")
        try RecoveryJournal(url: renameOrphanRec).record(document: renameOrphanDoc, baseModifiedTimestamp: nil, baseHash: nil)

        try createdWS.renameFileOnDisk(to: "RenamedScript")
        XCTAssertFalse(FileManager.default.fileExists(atPath: renameOrphanRec.path))
        let renameArchiveURL = try XCTUnwrap(createdWS.lastDestinationArchive?.recoveryBackupURL)
        XCTAssertEqual(try RecoveryJournal(url: renameArchiveURL).recover()?.titlePage.title, "Rename Orphan")
    }
}
