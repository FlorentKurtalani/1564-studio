import AppKit
import XCTest
@testable import Studio

@MainActor
final class RCBlockerFixTests: XCTestCase {
    private func makeIsolatedController(recoveryDir: URL) throws -> (StudioDocumentController, String, UserDefaults) {
        let suiteName = "studio.1564.test.rc.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        let store = RecentDocumentsStore(defaults: defaults, postNotifications: false)
        let controller = StudioDocumentController(recentStore: store, untitledRecoveryDirectory: recoveryDir)
        return (controller, suiteName, defaults)
    }

    // MARK: - 1. Cancelled ⌘Q Protection (Deferred Don't Save Discard)

    func testCancelledQuitPreservesWindow1RecoveryAndDirtyStateAfterDontSave() throws {
        _ = NSApplication.shared
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("1564-rc-cancel-quit-\(UUID().uuidString)", isDirectory: true)
        let recoveryDir = tempDir.appendingPathComponent("Recovery", isDirectory: true)
        try FileManager.default.createDirectory(at: recoveryDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let (controller, suiteName, defaults) = try makeIsolatedController(recoveryDir: recoveryDir)
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let ws1 = try controller.createNewDocument(kind: .singleScript, title: "Draft 1", saveURL: nil, activateWindow: false)
        let ws2 = try controller.createNewDocument(kind: .singleScript, title: "Draft 2", saveURL: nil, activateWindow: false)
        defer {
            ws1.window?.close()
            ws2.window?.close()
        }

        ws1.textAdapter.replace(NSRange(location: 0, length: 0), text: "Teksti i dritares 1")
        ws2.textAdapter.replace(NSRange(location: 0, length: 0), text: "Teksti i dritares 2")
        try ws1.flush()
        try ws2.flush()

        let rec1 = try XCTUnwrap(ws1.recoveryJournalURL)
        let rec2 = try XCTUnwrap(ws2.recoveryJournalURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: rec1.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: rec2.path))

        // Window 1: Don't Save; Window 2: Cancel -> Quit aborts, Window 1 keeps dirty state & .recovery!
        ws1.unsavedChangesPromptHandler = { _, decide in decide(.dontSave) }
        ws2.unsavedChangesPromptHandler = { _, decide in decide(.cancel) }

        let cancelExp = expectation(description: "Quit cancelled on second window")
        var cancelOutcome: Bool?
        let cancelReply = controller.handleApplicationTermination { shouldTerminate in
            cancelOutcome = shouldTerminate
            cancelExp.fulfill()
        }
        XCTAssertEqual(cancelReply, .terminateLater)
        wait(for: [cancelExp], timeout: 2.0)

        XCTAssertEqual(cancelOutcome, false)
        XCTAssertTrue(controller.workspaces.contains(where: { $0 === ws1 }))
        XCTAssertTrue(controller.workspaces.contains(where: { $0 === ws2 }))
        XCTAssertTrue(ws1.hasUnsavedChanges)
        XCTAssertTrue(ws2.hasUnsavedChanges)
        XCTAssertTrue(FileManager.default.fileExists(atPath: rec1.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: rec2.path))

        // Now resolve BOTH with Don't Save -> termination proceeds and both recoveries are cleaned up.
        ws1.unsavedChangesPromptHandler = { _, decide in decide(.dontSave) }
        ws2.unsavedChangesPromptHandler = { _, decide in decide(.dontSave) }

        let proceedExp = expectation(description: "Quit proceeds after all windows resolve")
        var proceedOutcome: Bool?
        let proceedReply = controller.handleApplicationTermination { shouldTerminate in
            proceedOutcome = shouldTerminate
            proceedExp.fulfill()
        }
        XCTAssertEqual(proceedReply, .terminateLater)
        wait(for: [proceedExp], timeout: 2.0)

        XCTAssertEqual(proceedOutcome, true)
        XCTAssertFalse(ws1.hasUnsavedChanges)
        XCTAssertFalse(ws2.hasUnsavedChanges)
        XCTAssertFalse(FileManager.default.fileExists(atPath: rec1.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: rec2.path))
    }

    // MARK: - 2. Untitled .recovery Restore & Corrupted Primary Fallback

    func testUntitledRecoveryDiscoveryRestoreAndCorruptedPrimaryFallback() throws {
        _ = NSApplication.shared
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("1564-rc-recovery-\(UUID().uuidString)", isDirectory: true)
        let recoveryDir = tempDir.appendingPathComponent("Recovery", isDirectory: true)
        try FileManager.default.createDirectory(at: recoveryDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let (controller, suiteName, defaults) = try makeIsolatedController(recoveryDir: recoveryDir)
        defer { defaults.removePersistentDomain(forName: suiteName) }

        // 2a. Untitled .recovery discovery and reopen on launch.
        var crashedUntitled = StudioDocument()
        crashedUntitled.titlePage.title = "Skenari i Rikuperuar"
        crashedUntitled.episodes[0].acts[0].scenes[0].elements = [
            ScriptElement(type: .action, runs: [TextRun(text: "Ky tekst mbijetoi pas mbylljes së papritur.")])
        ]
        let untitledRecURL = AutosaveCoordinator.untitledRecoveryURL(for: crashedUntitled.documentID, directory: recoveryDir)
        try RecoveryJournal(url: untitledRecURL).record(
            document: crashedUntitled,
            baseModifiedTimestamp: nil,
            baseHash: nil
        )
        // Also place a corrupt untitled recovery file that must be quarantined without blocking valid restore.
        let corruptUntitledURL = recoveryDir.appendingPathComponent("broken.recovery")
        try Data("{{{not-json".utf8).write(to: corruptUntitledURL, options: .atomic)

        let restored = controller.restoreUntitledRecoveries(activateWindows: false)
        defer { restored.forEach { $0.window?.close() } }
        XCTAssertEqual(restored.count, 1)
        XCTAssertNil(restored[0].fileURL)
        XCTAssertTrue(restored[0].hasUnsavedChanges)
        XCTAssertEqual(restored[0].currentDocument.documentID, crashedUntitled.documentID)
        XCTAssertEqual(restored[0].currentDocument.titlePage.title, "Skenari i Rikuperuar")
        XCTAssertEqual(
            restored[0].currentDocument.episodes[0].acts[0].scenes[0].elements[0].text,
            "Ky tekst mbijetoi pas mbylljes së papritur."
        )
        XCTAssertFalse(FileManager.default.fileExists(atPath: corruptUntitledURL.path))

        // Second call does not duplicate already-open recovered document.
        let duplicateRestore = controller.restoreUntitledRecoveries(activateWindows: false)
        XCTAssertTrue(duplicateRestore.isEmpty)

        // 2b. Opening a .1564 file whose primary is corrupted falls back to a valid sibling .recovery payload.
        let primaryURL = tempDir.appendingPathComponent("Damaged.1564")
        let siblingRecoveryURL = primaryURL.appendingPathExtension("recovery")
        try Data("{\"schemaVersion\":1, CORRUPT_TRUNCATED".utf8).write(to: primaryURL, options: .atomic)

        var validBackupDoc = StudioDocument()
        validBackupDoc.titlePage.title = "Rikuperimi i Vlefshëm"
        validBackupDoc.episodes[0].acts[0].scenes[0].elements = [
            ScriptElement(type: .sceneHeading, runs: [TextRun(text: "INT. STUDIO - NATË")]),
            ScriptElement(type: .action, runs: [TextRun(text: "Dokumenti u shpëtua nga skedari recovery.")])
        ]
        try RecoveryJournal(url: siblingRecoveryURL).record(
            document: validBackupDoc,
            baseModifiedTimestamp: Date().timeIntervalSince1970 - 10,
            baseHash: "stale-or-broken-primary-hash"
        )

        let openedWS = try controller.openFile(at: primaryURL, activateWindow: false)
        defer { openedWS.window?.close() }
        XCTAssertEqual(openedWS.currentDocument.documentID, validBackupDoc.documentID)
        XCTAssertEqual(openedWS.currentDocument.titlePage.title, "Rikuperimi i Vlefshëm")
        XCTAssertEqual(
            openedWS.currentDocument.episodes[0].acts[0].scenes[0].elements[1].text,
            "Dokumenti u shpëtua nga skedari recovery."
        )
        // Primary file on disk is repaired and sibling .recovery is consumed cleanly.
        let repairedOnDisk = try StudioFileCodec.decode(Data(contentsOf: primaryURL))
        XCTAssertEqual(repairedOnDisk, validBackupDoc)
        XCTAssertFalse(FileManager.default.fileExists(atPath: siblingRecoveryURL.path))

        // 2c. Corrupt primary with NO valid recovery still throws (never silently opens an empty doc).
        let unrecoverableURL = tempDir.appendingPathComponent("TrulyBroken.1564")
        try Data("<<<not-valid-json>>>".utf8).write(to: unrecoverableURL, options: .atomic)
        XCTAssertThrowsError(try controller.openFile(at: unrecoverableURL, activateWindow: false))
    }

    // MARK: - 3. Full-UUID Backup Isolation (Same 8-Char Prefix Never Collides)

    func testFullUUIDBackupFolderPreventsPrefixCollisionAndEviction() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("1564-rc-uuid-backups-\(UUID().uuidString)", isDirectory: true)
        let fallback = FileManager.default.temporaryDirectory
            .appendingPathComponent("1564-rc-uuid-backups-fb-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: root)
            try? FileManager.default.removeItem(at: fallback)
        }

        let uuidA = try XCTUnwrap(UUID(uuidString: "AAAAAAAA-1111-4111-8111-111111111111"))
        let uuidB = try XCTUnwrap(UUID(uuidString: "AAAAAAAA-2222-4222-8222-222222222222"))
        XCTAssertEqual(String(uuidA.uuidString.prefix(8)), String(uuidB.uuidString.prefix(8)))

        var docA = StudioDocument()
        docA.documentID = uuidA
        var docB = StudioDocument()
        docB.documentID = uuidB

        let folderA = RollingBackupCoordinator.projectFolderName(projectName: "Untitled", documentID: uuidA)
        let folderB = RollingBackupCoordinator.projectFolderName(projectName: "Untitled", documentID: uuidB)
        XCTAssertEqual(folderA, "Untitled-\(uuidA.uuidString)")
        XCTAssertEqual(folderB, "Untitled-\(uuidB.uuidString)")
        XCTAssertNotEqual(folderA, folderB)

        let coordA = RollingBackupCoordinator(
            projectName: "Untitled",
            initialDocument: docA,
            enabled: true,
            interval: 180,
            maxCopies: 20,
            primaryRootDirectory: root,
            fallbackRootDirectory: fallback
        )
        let coordB = RollingBackupCoordinator(
            projectName: "Untitled",
            initialDocument: docB,
            enabled: true,
            interval: 180,
            maxCopies: 20,
            primaryRootDirectory: root,
            fallbackRootDirectory: fallback
        )

        let baseDate = Date(timeIntervalSince1970: 1_796_400_000)
        for i in 1...2 {
            docA.episodes[0].acts[0].scenes[0].elements = [
                ScriptElement(type: .action, runs: [TextRun(text: "Doc A v\(i)")])
            ]
            _ = try coordA.backupIfChanged(docA, projectName: "Untitled", date: baseDate.addingTimeInterval(TimeInterval(i * 180)))
        }

        for i in 1...21 {
            docB.episodes[0].acts[0].scenes[0].elements = [
                ScriptElement(type: .action, runs: [TextRun(text: "Doc B v\(i)")])
            ]
            _ = try coordB.backupIfChanged(docB, projectName: "Untitled", date: baseDate.addingTimeInterval(TimeInterval((10 + i) * 180)))
        }

        let filesA = try FileManager.default.contentsOfDirectory(
            at: root.appendingPathComponent(folderA, isDirectory: true),
            includingPropertiesForKeys: nil
        ).filter { $0.pathExtension == "1564" }
        let filesB = try FileManager.default.contentsOfDirectory(
            at: root.appendingPathComponent(folderB, isDirectory: true),
            includingPropertiesForKeys: nil
        ).filter { $0.pathExtension == "1564" }

        XCTAssertEqual(filesA.count, 2)
        XCTAssertEqual(filesB.count, 20)

        // Rename lookup still resolves exclusively by full UUID suffix.
        coordA.updateProjectName("Renamed A")
        XCTAssertTrue(coordA.latestBackupURL()?.path.contains(uuidA.uuidString) == true)
    }

    // MARK: - 4. Fountain Literal Escaping (\, *, _)

    func testFountainExportEscapesLiteralBackslashAsteriskAndUnderscore() throws {
        var doc = StudioDocument()
        var boldRun = TextRun(text: "bold_with*chars")
        boldRun.isBold = true

        doc.episodes[0].acts[0].scenes[0].elements = [
            ScriptElement(type: .sceneHeading, runs: [TextRun(text: "INT. LAB_1 - DITË")]),
            ScriptElement(type: .action, runs: [
                TextRun(text: "Formula: 2 * 3 = 6, path C:\\scripts\\test_file_1, dhe "),
                boldRun,
                TextRun(text: " pa *italic* apo _nënvizim_ të rremë.")
            ])
        ]

        let exported = try FountainExporter.exportString(doc)
        XCTAssertTrue(exported.contains(#"2 \* 3 = 6"#))
        XCTAssertTrue(exported.contains(#"C:\\scripts\\test\_file\_1"#))
        XCTAssertTrue(exported.contains(#"**bold\_with\*chars**"#))
        XCTAssertTrue(exported.contains(#"pa \*italic\* apo \_nënvizim\_ të rremë."#))

        let reimported = try FountainImporter.importDocument(Data(exported.utf8))
        let elements = reimported.episodes[0].acts[0].scenes[0].elements
        XCTAssertEqual(elements[0].text, "INT. LAB_1 - DITË")
        XCTAssertEqual(
            elements[1].text,
            "Formula: 2 * 3 = 6, path C:\\scripts\\test_file_1, dhe bold_with*chars pa *italic* apo _nënvizim_ të rremë."
        )
        XCTAssertEqual(elements[1].runs.count, 3)
        XCTAssertFalse(elements[1].runs[0].isBold || elements[1].runs[0].isItalic || elements[1].runs[0].isUnderline)
        XCTAssertTrue(elements[1].runs[1].isBold)
        XCTAssertEqual(elements[1].runs[1].text, "bold_with*chars")
        XCTAssertFalse(elements[1].runs[2].isBold || elements[1].runs[2].isItalic || elements[1].runs[2].isUnderline)
    }

    // MARK: - 5. Import Preserves documentID & metadata (and includes metadata.isEmpty in isDefaultBlank)

    func testImportPreservesDocumentIDAndMetadataOnBlankAndMetadataDocuments() throws {
        _ = NSApplication.shared
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("1564-rc-import-meta-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        // Case A: Blank script body WITH metadata must not be treated as default-blank; metadata & documentID survive.
        var existingWithMeta = StudioDocument()
        existingWithMeta.metadata["projectCode"] = .string("1564-AL")
        existingWithMeta.metadata["sharedKey"] = .string("keep-original")
        let originalIDWithMeta = existingWithMeta.documentID

        let wsWithMeta = Workspace(
            unsavedDocument: existingWithMeta,
            suggestedName: "Untitled",
            hasUnsavedChanges: false,
            recoveryDirectory: dir
        )
        defer { wsWithMeta.window?.close() }

        var imported = StudioDocument()
        imported.metadata["sharedKey"] = .string("overwrite-attempt")
        imported.metadata["importedTag"] = .string("from-fountain")
        imported.titlePage.title = "Skenar i Importuar"
        imported.episodes[0].acts[0].scenes[0].elements = [
            ScriptElement(type: .sceneHeading, runs: [TextRun(text: "INT. SALLA - DITË")])
        ]

        wsWithMeta.applyImportedDocument(imported)
        XCTAssertEqual(wsWithMeta.currentDocument.documentID, originalIDWithMeta)
        XCTAssertEqual(wsWithMeta.currentDocument.metadata["projectCode"], .string("1564-AL"))
        XCTAssertEqual(wsWithMeta.currentDocument.metadata["sharedKey"], .string("keep-original"))
        XCTAssertEqual(wsWithMeta.currentDocument.metadata["importedTag"], .string("from-fountain"))
        XCTAssertEqual(wsWithMeta.currentDocument.episodes.count, 1)
        XCTAssertEqual(wsWithMeta.currentDocument.episodes[0].acts[0].scenes[0].elements[0].text, "INT. SALLA - DITË")

        // Case B: Completely default blank workspace STILL preserves its own documentID on import.
        let blankDoc = StudioDocument()
        let blankID = blankDoc.documentID
        let wsBlank = Workspace(
            unsavedDocument: blankDoc,
            suggestedName: "Untitled",
            hasUnsavedChanges: false,
            recoveryDirectory: dir
        )
        defer { wsBlank.window?.close() }

        wsBlank.applyImportedDocument(imported)
        XCTAssertEqual(wsBlank.currentDocument.documentID, blankID)
        XCTAssertNotEqual(wsBlank.currentDocument.documentID, imported.documentID)
        XCTAssertEqual(wsBlank.currentDocument.metadata["importedTag"], .string("from-fountain"))
    }

    // MARK: - 6. Decoded .1564 v1 Text Runs Normalize to Unicode NFC on Load

    func testDecodedV1DocumentNormalizesTextRunsToNFC() throws {
        // Construct a raw v1 document containing NFD decomposed Albanian diacritics (e + U+0308, c + U+0327).
        let nfdText = "C\u{0327}ele\u{0308}si i e\u{0308}ndrrave ne\u{0308} Prishtine\u{0308}"
        let nfcExpected = nfdText.precomposedStringWithCanonicalMapping
        XCTAssertFalse(Array(nfdText.utf8) == Array(nfcExpected.utf8), "Test fixture must start in NFD")

        var doc = StudioDocument()
        doc.episodes[0].acts[0].scenes[0].elements = [
            ScriptElement(type: .action, runs: [TextRun(text: nfdText)])
        ]
        let rawEncoded = try StudioFileCodec.encode(doc)

        // Confirm raw JSON bytes actually hold the NFD sequence before decode.
        let rawString = try XCTUnwrap(String(data: rawEncoded, encoding: .utf8))
        XCTAssertTrue(rawString.unicodeScalars.contains("\u{0308}"))
        XCTAssertTrue(rawString.unicodeScalars.contains("\u{0327}"))

        let decoded = try StudioFileCodec.decode(rawEncoded)
        let loadedRunText = decoded.episodes[0].acts[0].scenes[0].elements[0].runs[0].text
        XCTAssertEqual(Array(loadedRunText.utf8), Array(nfcExpected.utf8))
        XCTAssertFalse(loadedRunText.unicodeScalars.contains("\u{0308}"))
        XCTAssertFalse(loadedRunText.unicodeScalars.contains("\u{0327}"))
    }
}
