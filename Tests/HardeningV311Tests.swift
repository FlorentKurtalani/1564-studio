import AppKit
import XCTest
@testable import Studio

@MainActor
final class HardeningV311Tests: XCTestCase {
    private func makeIsolatedController(recoveryDir: URL) throws -> (StudioDocumentController, String, UserDefaults) {
        let suiteName = "studio.1564.test.v311.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        let store = RecentDocumentsStore(defaults: defaults, postNotifications: false)
        let controller = StudioDocumentController(recentStore: store, untitledRecoveryDirectory: recoveryDir)
        return (controller, suiteName, defaults)
    }

    // MARK: - M1: Stale & Foreign Recovery Variants Surfaced with Reveal Action

    func testM1_StaleAndForeignRecoveryVariantsSurfaceReasonAndRevealAction() throws {
        _ = NSApplication.shared
        let previousLang = AppLanguage.current
        defer { AppLanguage.current = previousLang }
        AppLanguage.current = .sq

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("1564-m1-variants-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // 1. Stale recovery variant
        let staleFile = tempDir.appendingPathComponent("StaleScript.1564")
        var v1 = StudioDocument()
        v1.titlePage.title = "V1"
        let v1Bytes = try StudioFileCodec.encode(v1)
        try AtomicDocumentWriter.write(v1Bytes, to: staleFile)
        var staleDraft = v1
        staleDraft.titlePage.title = "Old Recovery Draft"
        try RecoveryJournal(url: staleFile.appendingPathExtension("recovery")).record(
            document: staleDraft,
            baseModifiedTimestamp: nil,
            baseHash: StudioFileCodec.sha256Hex(v1Bytes)
        )
        var v2 = v1
        v2.titlePage.title = "Newer Saved V2"
        try AtomicDocumentWriter.write(StudioFileCodec.encode(v2), to: staleFile)

        let staleWS = try Workspace(fileURL: staleFile)
        defer { staleWS.window?.close() }

        XCTAssertEqual(staleWS.archivedRecoveryVariantReason, .stale)
        let staleArchivedURL = try XCTUnwrap(staleWS.archivedRecoveryVariantURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: staleArchivedURL.path))
        XCTAssertEqual(staleWS.statusTextForTesting, AppStrings.statusRecoveryVariantArchived(.stale, .sq))
        XCTAssertTrue(staleWS.isNoticeBannerVisibleForTesting)
        XCTAssertEqual(staleWS.noticeBannerActionTitleForTesting, AppStrings.revealVariantInFinderButton(.sq))
        XCTAssertTrue(staleWS.noticeBannerMessageForTesting.contains(staleArchivedURL.lastPathComponent))

        var revealedURL: URL?
        staleWS.onRevealRecoveryVariant = { url in revealedURL = url }
        staleWS.revealRecoveryVariantInFinder()
        XCTAssertEqual(revealedURL, staleArchivedURL)

        // 2. Foreign recovery variant (EN localization check)
        AppLanguage.current = .en
        let foreignFile = tempDir.appendingPathComponent("ForeignScript.1564")
        try AtomicDocumentWriter.write(StudioFileCodec.encode(v2), to: foreignFile)
        var otherDoc = StudioDocument()
        otherDoc.titlePage.title = "Different Document"
        try RecoveryJournal(url: foreignFile.appendingPathExtension("recovery")).record(
            document: otherDoc,
            baseModifiedTimestamp: nil,
            baseHash: nil
        )

        let foreignWS = try Workspace(fileURL: foreignFile)
        defer { foreignWS.window?.close() }

        XCTAssertEqual(foreignWS.archivedRecoveryVariantReason, .foreign)
        XCTAssertNotNil(foreignWS.archivedRecoveryVariantURL)
        XCTAssertEqual(foreignWS.statusTextForTesting, AppStrings.statusRecoveryVariantArchived(.foreign, .en))
        XCTAssertTrue(foreignWS.isNoticeBannerVisibleForTesting)
        XCTAssertEqual(foreignWS.noticeBannerActionTitleForTesting, AppStrings.revealVariantInFinderButton(.en))
    }

    // MARK: - H1 & Sticky Status Priority: Untitled Journal Failure + Save Error Not Overwritten by Export

    func testH1_UntitledRecoveryFailurePublishesDistinctStatusWithSaveAsActionAndStickyPriorityOverExport() throws {
        _ = NSApplication.shared
        let previousLang = AppLanguage.current
        defer { AppLanguage.current = previousLang }
        AppLanguage.current = .en

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("1564-h1-untitled-\(UUID().uuidString)", isDirectory: true)
        let blockedRecoveryDir = tempDir.appendingPathComponent("ReadOnlyRecovery", isDirectory: true)
        try FileManager.default.createDirectory(at: blockedRecoveryDir, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: blockedRecoveryDir.path)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: blockedRecoveryDir.path)
            try? FileManager.default.removeItem(at: tempDir)
        }

        let ws = Workspace(
            unsavedDocument: StudioDocument(),
            suggestedName: nil,
            hasUnsavedChanges: false,
            recoveryDirectory: blockedRecoveryDir
        )
        defer { ws.window?.close() }

        // Before any edit, status is cleanly "Unsaved" (not "Recovery failed").
        XCTAssertEqual(ws.statusTextForTesting, AppStrings.statusUnsaved(.en))
        XCTAssertFalse(ws.isNoticeBannerVisibleForTesting)

        // Typing triggers untitled journal write to the read-only directory -> must publish failure visibly.
        ws.textAdapter.replace(NSRange(location: 0, length: 0), text: "Draft in unwritable recovery dir")

        let exp = expectation(description: "Untitled recovery journal failure surfaces in Workspace")
        let deadline = Date().addingTimeInterval(3.0)
        func poll() {
            if ws.statusTextForTesting == AppStrings.statusUntitledRecoveryFailed(.en) {
                exp.fulfill()
            } else if Date() < deadline {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { poll() }
            }
        }
        poll()
        wait(for: [exp], timeout: 3.5)

        XCTAssertEqual(ws.statusTextForTesting, AppStrings.statusUntitledRecoveryFailed(.en))
        XCTAssertNotEqual(ws.statusTextForTesting, AppStrings.statusUnsaved(.en))
        XCTAssertTrue(ws.isNoticeBannerVisibleForTesting)
        XCTAssertEqual(ws.noticeBannerActionTitleForTesting, AppStrings.menuSaveAs(.en))

        // Transient .exported notification MUST NOT overwrite the active recovery-failed status!
        ws.markExportedStatus()
        XCTAssertEqual(ws.statusTextForTesting, AppStrings.statusUntitledRecoveryFailed(.en))

        // Saving to a valid destination via Save As clears the untitled recovery failure cleanly.
        let savedURL = tempDir.appendingPathComponent("RecoveredViaSaveAs.1564")
        try ws.saveDocumentAs(to: savedURL)
        XCTAssertEqual(ws.statusTextForTesting, AppStrings.statusSaved(.en))
        XCTAssertFalse(ws.isNoticeBannerVisibleForTesting)

        // Now trigger an external disk conflict on the file-backed workspace and verify .exported cannot overwrite it either.
        ws.textAdapter.replace(NSRange(location: 0, length: 0), text: "Local edit ")
        let externalDoc = StudioDocument()
        try AtomicDocumentWriter.write(StudioFileCodec.encode(externalDoc), to: savedURL)
        ws.errorPresenter = { _, _ in }
        ws.saveNow()

        XCTAssertEqual(ws.statusTextForTesting, AppStrings.statusExternalConflict(.en))
        ws.markExportedStatus()
        XCTAssertEqual(ws.statusTextForTesting, AppStrings.statusExternalConflict(.en))
    }

    // MARK: - M2 & H3 & L2: AppSupport Default Backups, Failure Tracking, Workspace Notice & Menu Labels

    func testM2_H3_L2_AppSupportDefaultBackupsErrorTrackingAndHonestCopy() throws {
        _ = NSApplication.shared
        let previousLang = AppLanguage.current
        defer { AppLanguage.current = previousLang }

        // H3: Default root lives inside Application Support/1564 Studio/Backups (never Documents/1564 Studio Backups).
        let defaultAppSupport = RollingBackupCoordinator.defaultApplicationSupportRootDirectory
        XCTAssertTrue(defaultAppSupport.path.contains("Application Support/1564 Studio/Backups"))
        XCTAssertFalse(defaultAppSupport.path.contains("Documents/1564 Studio Backups"))

        // H3: User-chosen custom backup directory preference is preserved.
        let prefSuite = "studio.1564.test.backupprefs.\(UUID().uuidString)"
        let prefDefaults = try XCTUnwrap(UserDefaults(suiteName: prefSuite))
        defer { prefDefaults.removePersistentDomain(forName: prefSuite) }
        let customDir = FileManager.default.temporaryDirectory.appendingPathComponent("CustomBackups", isDirectory: true)
        XCTAssertNil(RollingBackupPreferences.customRootDirectory(in: prefDefaults))
        RollingBackupPreferences.setCustomRootDirectory(customDir, in: prefDefaults)
        XCTAssertEqual(RollingBackupPreferences.customRootDirectory(in: prefDefaults), customDir.standardizedFileURL)
        RollingBackupPreferences.setCustomRootDirectory(nil, in: prefDefaults)
        XCTAssertNil(RollingBackupPreferences.customRootDirectory(in: prefDefaults))

        // H3 & L2: Bilingual copy mentions Application Support and aligns reveal vs open folder menu labels.
        XCTAssertTrue(AppStrings.rollingBackupSubtitle(.en).contains("Application Support"))
        XCTAssertTrue(AppStrings.rollingBackupSubtitle(.sq).contains("Application Support"))
        XCTAssertTrue(AppStrings.aboutPrivacyBody(.en).contains("Application Support/1564 Studio/"))
        XCTAssertTrue(AppStrings.aboutPrivacyBody(.sq).contains("Application Support/1564 Studio/"))
        XCTAssertEqual(AppStrings.menuRevealLatestBackup(.sq), "Shfaq kopjen e fundit")
        XCTAssertEqual(AppStrings.menuOpenBackupsFolder(.sq), "Hap dosjen e kopjeve rezervë")
        XCTAssertEqual(AppStrings.menuRevealLatestBackup(.en), "Reveal Latest Backup")
        XCTAssertEqual(AppStrings.menuOpenBackupsFolder(.en), "Open Backups Folder")

        // M2: RollingBackupCoordinator tracks lastBackupSuccessDate & lastBackupError and notifies Workspace with destination path.
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("1564-m2-backup-err-\(UUID().uuidString)", isDirectory: true)
        let readOnlyRoot = tempDir.appendingPathComponent("LockedBackupRoot", isDirectory: true)
        let writableRoot = tempDir.appendingPathComponent("WritableBackupRoot", isDirectory: true)
        try FileManager.default.createDirectory(at: readOnlyRoot, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: writableRoot, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: readOnlyRoot.path)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: readOnlyRoot.path)
            try? FileManager.default.removeItem(at: tempDir)
        }

        let failingCoord = RollingBackupCoordinator(
            projectName: "My Script",
            initialDocument: StudioDocument(),
            enabled: true,
            interval: 180,
            maxCopies: 20,
            primaryRootDirectory: readOnlyRoot,
            fallbackRootDirectory: readOnlyRoot
        )

        let failureExp = expectation(description: "Backup failure callback fires on main thread")
        var observedFailure: RollingBackupFailure?
        failingCoord.onBackupFailure = { failure in
            observedFailure = failure
            failureExp.fulfill()
        }

        XCTAssertThrowsError(try failingCoord.backupIfChanged(date: Date()))
        wait(for: [failureExp], timeout: 2.0)

        let recordedError = try XCTUnwrap(failingCoord.lastBackupError)
        XCTAssertNil(failingCoord.lastBackupSuccessDate)
        XCTAssertEqual(observedFailure, recordedError)
        XCTAssertTrue(recordedError.destinationURL.path.contains("LockedBackupRoot"))

        // Workspace displays the backup failure notice containing the destination path, and clears it on success.
        AppLanguage.current = .en
        let ws = Workspace(unsavedDocument: StudioDocument(), recoveryDirectory: tempDir.appendingPathComponent("UntRec"))
        defer { ws.window?.close() }

        ws.handleRollingBackupFailure(recordedError)
        XCTAssertEqual(ws.statusTextForTesting, AppStrings.statusBackupFailed(.en))
        XCTAssertTrue(ws.isNoticeBannerVisibleForTesting)
        XCTAssertTrue(ws.noticeBannerMessageForTesting.contains(recordedError.destinationURL.path))

        ws.handleRollingBackupSuccess()
        XCTAssertFalse(ws.isNoticeBannerVisibleForTesting)
        XCTAssertEqual(ws.statusTextForTesting, AppStrings.statusUnsaved(.en))

        // Successful backup coordinator records lastBackupSuccessDate and clears lastBackupError.
        let okCoord = RollingBackupCoordinator(
            projectName: "My Script",
            initialDocument: StudioDocument(),
            enabled: true,
            interval: 180,
            maxCopies: 20,
            primaryRootDirectory: writableRoot,
            fallbackRootDirectory: writableRoot
        )
        let successDate = Date(timeIntervalSince1970: 1_796_500_000)
        let result = try okCoord.backupIfChanged(date: successDate)
        if case .written = result {
            // expected
        } else {
            XCTFail("Expected backup to succeed, got \(result)")
        }
        XCTAssertEqual(okCoord.lastBackupSuccessDate, successDate)
        XCTAssertNil(okCoord.lastBackupError)
    }

    // MARK: - M5, L1 & Local-Only openFile(at:) Guard

    func testM5_L1_CustomTitleDirtyFlagNavigatorKeyboardFocusAndFileURLGuard() throws {
        _ = NSApplication.shared
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("1564-m5-l1-\(UUID().uuidString)", isDirectory: true)
        let recoveryDir = tempDir.appendingPathComponent("Recovery", isDirectory: true)
        try FileManager.default.createDirectory(at: recoveryDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let (controller, suiteName, defaults) = try makeIsolatedController(recoveryDir: recoveryDir)
        defer { defaults.removePersistentDomain(forName: suiteName) }

        // M5: Blank title ("Start Immediately") stays clean; custom title marks hasUnsavedChanges = true.
        let blankWS = try controller.createNewDocument(kind: .singleScript, title: "   ", saveURL: nil, activateWindow: false)
        defer { blankWS.window?.close() }
        XCTAssertFalse(blankWS.hasUnsavedChanges)

        let titledWS = try controller.createNewDocument(kind: .singleScript, title: "Nata e Tiranës", saveURL: nil, activateWindow: false)
        defer { titledWS.window?.close() }
        XCTAssertTrue(titledWS.hasUnsavedChanges)
        XCTAssertEqual(titledWS.currentDocument.titlePage.title, "Nata e Tiranës")

        // Local-only boundary: openFile(at:) rejects non-file URLs.
        let remoteURL = try XCTUnwrap(URL(string: "https://example.com/script.1564"))
        XCTAssertThrowsError(try controller.openFile(at: remoteURL, activateWindow: false)) { error in
            let cocoa = error as? CocoaError
            XCTAssertEqual(cocoa?.code, .fileReadUnsupportedScheme)
        }

        // L1: Toggling Navigator open focuses outline & selects active scene; toggling closed returns focus to editor.
        var doc = StudioDocument()
        let scene1 = ScriptElement(type: .sceneHeading, runs: [TextRun(text: "INT. KAFENEJA - DITË")])
        let action1 = ScriptElement(type: .action, runs: [TextRun(text: "Arta hyn.")])
        let scene2 = ScriptElement(type: .sceneHeading, runs: [TextRun(text: "EXT. BULEVARDI - NATË")])
        let action2 = ScriptElement(type: .action, runs: [TextRun(text: "Shiu bie mbi bulevard.")])
        doc.episodes[0].acts[0].scenes[0].elements = [scene1, action1, scene2, action2]

        let navWS = Workspace(unsavedDocument: doc, recoveryDirectory: recoveryDir)
        defer { navWS.window?.close() }

        // Place caret inside action2 (under scene2).
        let action2Start = navWS.textAdapter.projection.rows[3].start
        navWS.textView.setSelectedRange(NSRange(location: action2Start + 4, length: 0))

        // Open Navigator -> outline becomes first responder and scene2 is selected without moving editor caret!
        navWS.toggleDrawer()
        XCTAssertFalse(navWS.navigatorView.isHidden)
        XCTAssertTrue(navWS.window?.firstResponder === navWS.navigatorView.outlineViewForTesting)
        XCTAssertEqual(navWS.navigatorView.selectedNodeIDForTesting, scene2.id)
        XCTAssertEqual(navWS.textView.selectedRange().location, action2Start + 4)

        // Close Navigator -> screenplay editor regains first responder!
        navWS.toggleDrawer()
        XCTAssertTrue(navWS.navigatorView.isHidden)
        XCTAssertTrue(navWS.window?.firstResponder === navWS.textView)
    }

    // MARK: - Clean ~/Documents Policy (Zero Eager Folder Creation)

    func testCleanDocumentsPolicyNeverDefaultsToOrCreatesFoldersInDocuments() throws {
        _ = NSApplication.shared
        let fm = FileManager.default
        let docsRoot = (fm.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? fm.homeDirectoryForCurrentUser.appendingPathComponent("Documents", isDirectory: true))
            .standardizedFileURL

        let forbiddenStudioDir = docsRoot.appendingPathComponent("1564 Studio", isDirectory: true)
        let forbiddenBackupsDir = docsRoot.appendingPathComponent("1564 Studio Backups", isDirectory: true)
        let studioExistedBefore = fm.fileExists(atPath: forbiddenStudioDir.path)
        let backupsExistedBefore = fm.fileExists(atPath: forbiddenBackupsDir.path)

        // All internal app default directories must live strictly under ~/Library/Application Support/1564 Studio/.
        let internalDefaults: [URL] = [
            AutosaveCoordinator.defaultUntitledRecoveryDirectory,
            TemplateStore.defaultDirectoryURL,
            RollingBackupCoordinator.defaultApplicationSupportRootDirectory
        ]
        for dir in internalDefaults {
            let path = dir.standardizedFileURL.path
            XCTAssertTrue(path.contains("/Library/Application Support/1564 Studio/"), "Expected Application Support path, got: \(path)")
            XCTAssertFalse(path.hasPrefix(docsRoot.path + "/"), "Internal default directory must never live inside ~/Documents: \(path)")
        }

        // Initializing core stores and coordinators must NOT create folders in ~/Documents.
        let suiteName = "studio.1564.test.cleandocs.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let recentStore = RecentDocumentsStore(defaults: defaults, postNotifications: false)
        let controller = StudioDocumentController(recentStore: recentStore)
        _ = controller.recentStore.recentURLs()

        let templateStore = TemplateStore()
        _ = templateStore.loadAll()

        _ = AutosaveCoordinator.discoverUntitledRecoveries()

        let backupCoordinator = RollingBackupCoordinator(projectName: "CleanDocsCheck", enabled: false)
        XCTAssertNil(backupCoordinator.latestBackupURL())

        if !studioExistedBefore {
            XCTAssertFalse(fm.fileExists(atPath: forbiddenStudioDir.path), "Must not create ~/Documents/1564 Studio")
        }
        if !backupsExistedBefore {
            XCTAssertFalse(fm.fileExists(atPath: forbiddenBackupsDir.path), "Must not create ~/Documents/1564 Studio Backups")
        }
    }
}
