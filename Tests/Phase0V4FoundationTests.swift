import AppKit
import Darwin
import XCTest
@testable import Studio

@MainActor
final class Phase0V4FoundationTests: XCTestCase {
    private static var packageRootURL: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func makeDoc(_ text: String, id: UUID = UUID()) -> StudioDocument {
        var doc = StudioDocument()
        doc.documentID = id
        doc.episodes[0].acts[0].scenes[0].elements = [
            ScriptElement(type: .action, runs: [TextRun(text: text)])
        ]
        return doc
    }

    // MARK: - Phase 0a: Persistence Write Guards

    func testPhase0a_StatIOErrorDistinctFromENOENTFailedJournalVerifiedBackupAndGuardedSaveAsReplay() throws {
        _ = NSApplication.shared
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("1564-phase0a-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // 1. Distinguish ENOENT (missing) from EACCES (permission/I/O error) on stat/read.
        let missingURL = tempDir.appendingPathComponent("DoesNotExist.1564")
        XCTAssertEqual(try AtomicDocumentWriter.readRevision(of: missingURL), .missing)

        let lockedDir = tempDir.appendingPathComponent("LockedDir", isDirectory: true)
        try FileManager.default.createDirectory(at: lockedDir, withIntermediateDirectories: true)
        let lockedFile = lockedDir.appendingPathComponent("Locked.1564")
        let lockedDoc = makeDoc("Locked content")
        try AtomicDocumentWriter.write(StudioFileCodec.encode(lockedDoc), to: lockedFile)

        let lockedCoord = AutosaveCoordinator(file: lockedFile)
        _ = try lockedCoord.reopen()
        lockedCoord.changed(makeDoc("Pending edit before chmod", id: lockedDoc.documentID))

        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: lockedDir.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: lockedDir.path) }

        // readRevision must throw EACCES instead of returning .missing.
        XCTAssertThrowsError(try AtomicDocumentWriter.readRevision(of: lockedFile)) { error in
            let nsErr = error as NSError
            XCTAssertEqual(nsErr.domain, NSPOSIXErrorDomain)
            XCTAssertEqual(nsErr.code, Int(EACCES))
        }
        // reopen() on an unreadable directory must throw EACCES, never return a blank document.
        XCTAssertThrowsError(try AutosaveCoordinator(file: lockedFile).reopen()) { error in
            let nsErr = error as NSError
            XCTAssertEqual(nsErr.domain, NSPOSIXErrorDomain)
            XCTAssertEqual(nsErr.code, Int(EACCES))
        }
        // flush() must surface the real I/O error instead of misclassifying it as .externallyDeleted.
        XCTAssertThrowsError(try lockedCoord.flush()) { error in
            if case AutosaveError.externalConflict(_, .externallyDeleted) = error {
                XCTFail("I/O permission failure must never be misclassified as externallyDeleted")
            }
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: lockedDir.path)

        // 2. Failed journal write in conflict path must NOT advance journaledGeneration and must surface error explicitly.
        let conflictFile = tempDir.appendingPathComponent("JournalFail.1564")
        let baseDoc = makeDoc("Base text")
        try AtomicDocumentWriter.write(StudioFileCodec.encode(baseDoc), to: conflictFile)
        let conflictCoord = AutosaveCoordinator(file: conflictFile, journalDebounce: 10, commitDebounce: 10)
        _ = try conflictCoord.reopen()

        let localEdit = makeDoc("Local draft", id: baseDoc.documentID)
        conflictCoord.changed(localEdit)
        XCTAssertEqual(conflictCoord.currentJournaledGeneration, 0)

        // Externally modify primary file on disk.
        let externalDoc = makeDoc("External disk version", id: baseDoc.documentID)
        let externalData = try StudioFileCodec.encode(externalDoc)
        try AtomicDocumentWriter.write(externalData, to: conflictFile)

        // Block journal path with a directory so journal.record(...) fails deterministically.
        try FileManager.default.createDirectory(at: conflictCoord.journal.url, withIntermediateDirectories: true)

        XCTAssertThrowsError(try conflictCoord.flush()) { error in
            guard case AutosaveError.conflictJournalWriteFailed(let url, .externallyReplaced, _) = error else {
                XCTFail("Expected conflictJournalWriteFailed, got \(error)")
                return
            }
            XCTAssertEqual(url, conflictFile.standardizedFileURL)
        }
        // journaledGeneration MUST NOT advance when journal write failed.
        XCTAssertEqual(conflictCoord.currentJournaledGeneration, 0)
        XCTAssertGreaterThan(conflictCoord.currentGeneration, 0)
        XCTAssertEqual(try Data(contentsOf: conflictFile), externalData)

        // Unblock journal path -> conflict now journals cleanly and advances journaledGeneration.
        try FileManager.default.removeItem(at: conflictCoord.journal.url)
        XCTAssertThrowsError(try conflictCoord.flush()) { error in
            guard case AutosaveError.externalConflict(_, .externallyReplaced) = error else {
                XCTFail("Expected externalConflict after unblocking journal, got \(error)")
                return
            }
        }
        XCTAssertEqual(conflictCoord.currentJournaledGeneration, conflictCoord.currentGeneration)

        // 3. Verified local backup copy is required before forceOverwritePrimary can replace an existing primary file.
        let unwritableBackupDir = tempDir.appendingPathComponent("ReadOnlyBackups", isDirectory: true)
        try FileManager.default.createDirectory(at: unwritableBackupDir, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: unwritableBackupDir.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: unwritableBackupDir.path) }

        XCTAssertThrowsError(try conflictCoord.forceOverwritePrimary(localEdit, backupDirectory: unwritableBackupDir)) { error in
            guard case AutosaveError.backupRequiredBeforeOverwrite(let url, _) = error else {
                XCTFail("Expected backupRequiredBeforeOverwrite, got \(error)")
                return
            }
            XCTAssertEqual(url, conflictFile.standardizedFileURL)
        }
        // Primary file MUST remain untouched when backup creation fails.
        XCTAssertEqual(try Data(contentsOf: conflictFile), externalData)

        let validBackupDir = tempDir.appendingPathComponent("VerifiedBackups", isDirectory: true)
        try FileManager.default.createDirectory(at: validBackupDir, withIntermediateDirectories: true)
        let backupURL = try XCTUnwrap(try conflictCoord.forceOverwritePrimary(localEdit, backupDirectory: validBackupDir))
        XCTAssertTrue(FileManager.default.fileExists(atPath: backupURL.path))
        XCTAssertEqual(try Data(contentsOf: backupURL), externalData)
        XCTAssertEqual(try StudioFileCodec.decode(Data(contentsOf: conflictFile)), localEdit)
        XCTAssertFalse(FileManager.default.fileExists(atPath: conflictCoord.journal.url.path))

        // 4. Guarded Save As must not silently overwrite an unexpected existing file, and explicit overwrite creates a verified backup.
        let existingTarget = tempDir.appendingPathComponent("ExistingTarget.1564")
        let existingData = try StudioFileCodec.encode(makeDoc("Pre-existing file"))
        try AtomicDocumentWriter.write(existingData, to: existingTarget)

        let ws = Workspace(unsavedDocument: makeDoc("New workspace draft"), recoveryDirectory: tempDir.appendingPathComponent("UntRec"))
        defer { ws.window?.close() }
        XCTAssertThrowsError(try ws.saveDocumentAs(to: existingTarget)) { error in
            guard case AutosaveError.externalConflict(let url, .externallyReplaced) = error else {
                XCTFail("Expected Save As conflict guard, got \(error)")
                return
            }
            XCTAssertEqual(url, existingTarget.standardizedFileURL)
        }
        XCTAssertNil(ws.fileURL)
        XCTAssertEqual(try Data(contentsOf: existingTarget), existingData)

        let saveAsBackupDir = tempDir.appendingPathComponent("SaveAsBackups", isDirectory: true)
        try FileManager.default.createDirectory(at: saveAsBackupDir, withIntermediateDirectories: true)
        try ws.saveDocumentAs(to: existingTarget, allowOverwrite: true, backupDirectory: saveAsBackupDir)
        XCTAssertEqual(ws.fileURL, existingTarget.standardizedFileURL)
        let saveAsBackups = try FileManager.default.contentsOfDirectory(at: saveAsBackupDir, includingPropertiesForKeys: nil)
        XCTAssertEqual(saveAsBackups.count, 1)
        XCTAssertEqual(try Data(contentsOf: saveAsBackups[0]), existingData)

        // 5. Recovery replay routes through guarded writer and catches mid-reopen external modification without losing recovery.
        let replayFile = tempDir.appendingPathComponent("ReplayRace.1564")
        let replayBase = makeDoc("Replay base")
        let replayBaseData = try StudioFileCodec.encode(replayBase)
        try AtomicDocumentWriter.write(replayBaseData, to: replayFile)
        let replayBaseRev = try AtomicDocumentWriter.readRevision(of: replayFile, precomputedHash: StudioFileCodec.sha256Hex(replayBaseData))

        let recoveredEdit = makeDoc("Recovered crash edit", id: replayBase.documentID)
        try RecoveryJournal(url: replayFile.appendingPathExtension("recovery")).record(
            document: recoveredEdit,
            baseModifiedTimestamp: replayBaseRev.modifiedTimestamp,
            baseHash: replayBaseRev.hash
        )

        let racingExternalData = try StudioFileCodec.encode(makeDoc("Concurrent external save", id: replayBase.documentID))
        let raceCoord = AutosaveCoordinator(file: replayFile)
        raceCoord.onBeforeRecoveryReplayWrite = {
            try? AtomicDocumentWriter.write(racingExternalData, to: replayFile)
        }

        XCTAssertThrowsError(try raceCoord.reopen()) { error in
            guard case AutosaveError.externalConflict(_, .externallyReplaced) = error else {
                XCTFail("Expected guarded recovery replay conflict, got \(error)")
                return
            }
        }
        // Concurrent external file is untouched and recovery journal is NOT deleted or quarantined.
        XCTAssertEqual(try Data(contentsOf: replayFile), racingExternalData)
        XCTAssertTrue(FileManager.default.fileExists(atPath: raceCoord.journal.url.path))
        XCTAssertNil(raceCoord.quarantinedRecoveryURL)
    }

    // MARK: - Phase 0b: Lossless TypographyProfile + Undo/Redo

    func testPhase0b_LosslessTypographyProfilePreservesUnknownKeysAcrossEditsResetUndoRedoAndSave() throws {
        _ = NSApplication.shared
        let exactDecimal = try XCTUnwrap(Decimal(string: "9007199254740993"))

        var doc = StudioDocument()
        doc.customData[StudioDocument.typographyCustomDataKey] = .object([
            "general": .object([
                "fontFamily": .string("Georgia"),
                "fontSize": .number(12),
                "bold": .bool(false),
                "italic": .bool(false),
                "underline": .bool(false),
                "capitalization": .string("normal"),
                "v4Tracking": .number(Decimal(string: "0.04")!),
                "v4ExactID": .number(exactDecimal)
            ]),
            "overrides": .object([
                "sceneHeading": .object([
                    "bold": .bool(true),
                    "v4BadgeColor": .string("#EA7600")
                ]),
                "v4Footnote": .object([
                    "fontSize": .number(9.5),
                    "nested": .list([.string("keep"), .bool(true)])
                ])
            ]),
            "v4LineSpacingPreset": .string("editorial-air"),
            "v4Meta": .object(["owner": .string("pwa-v4"), "rev": .number(7)])
        ])

        let workspace = Workspace(unsavedDocument: doc, hasUnsavedChanges: false)
        defer { workspace.window?.close() }

        // 1. Apply typography edit changing general font and clearing sceneHeading bold override.
        var edited = workspace.currentDocument.typographyProfile
        edited.update(.general, style: ResolvedTypographyStyle(
            fontFamily: "Charter",
            fontSize: 13,
            isBold: false,
            isItalic: false,
            isUnderline: false,
            capitalization: .normal
        ))
        edited.overrides.removeValue(forKey: .sceneHeading)
        edited.overrides[.dialogue] = ElementStyleOverride(isItalic: true)
        workspace.applyTypographyProfile(edited)

        // Verify all unknown keys survive edit, including inside cleared sceneHeading override.
        func assertUnknownTypographyKeysIntact(in document: StudioDocument, file: StaticString = #filePath, line: UInt = #line) {
            guard case .object(let root) = document.customData[StudioDocument.typographyCustomDataKey],
                  case .object(let general) = root["general"],
                  case .object(let overrides) = root["overrides"],
                  case .object(let sceneHeading) = overrides["sceneHeading"],
                  case .object(let futureTarget) = overrides["v4Footnote"] else {
                XCTFail("Missing preserved typography JSON structure", file: file, line: line)
                return
            }
            XCTAssertEqual(root["v4LineSpacingPreset"], .string("editorial-air"), file: file, line: line)
            XCTAssertEqual(root["v4Meta"], .object(["owner": .string("pwa-v4"), "rev": .number(7)]), file: file, line: line)
            XCTAssertEqual(general["v4Tracking"], .number(Decimal(string: "0.04")!), file: file, line: line)
            XCTAssertEqual(general["v4ExactID"], .number(exactDecimal), file: file, line: line)
            XCTAssertEqual(sceneHeading["v4BadgeColor"], .string("#EA7600"), file: file, line: line)
            XCTAssertEqual(futureTarget["fontSize"], .number(9.5), file: file, line: line)
            XCTAssertEqual(futureTarget["nested"], .list([.string("keep"), .bool(true)]), file: file, line: line)
        }

        assertUnknownTypographyKeysIntact(in: workspace.currentDocument)
        if case .object(let root) = workspace.currentDocument.customData[StudioDocument.typographyCustomDataKey],
           case .object(let overrides) = root["overrides"],
           case .object(let sceneHeading) = overrides["sceneHeading"] {
            XCTAssertNil(sceneHeading["bold"], "Cleared owned override key must be removed while keeping unknown sibling key")
        }

        // 2. Reset to A4 Standard must still preserve all unknown keys!
        workspace.applyTypographyProfile(.a4Standard)
        XCTAssertEqual(workspace.currentDocument.typographyProfile, .a4Standard)
        assertUnknownTypographyKeysIntact(in: workspace.currentDocument)

        // 3. Undo back to edited profile -> Redo back to A4 Standard -> Undo twice back to original.
        workspace.undo(nil)
        XCTAssertEqual(workspace.currentDocument.typographyProfile.general.fontSize, 13)
        XCTAssertEqual(workspace.currentDocument.typographyProfile.overrides[.dialogue]?.isItalic, true)
        assertUnknownTypographyKeysIntact(in: workspace.currentDocument)

        workspace.redo(nil)
        XCTAssertEqual(workspace.currentDocument.typographyProfile, .a4Standard)
        assertUnknownTypographyKeysIntact(in: workspace.currentDocument)

        workspace.undo(nil)
        workspace.undo(nil)
        XCTAssertEqual(workspace.currentDocument.typographyProfile.overrides[.sceneHeading]?.isBold, true)
        assertUnknownTypographyKeysIntact(in: workspace.currentDocument)

        // 4. Codec round-trip preserves schemaVersion == 1 and all unknown typography fields.
        let decoded = try StudioFileCodec.decode(try StudioFileCodec.encode(workspace.currentDocument))
        XCTAssertEqual(decoded.schemaVersion, 1)
        assertUnknownTypographyKeysIntact(in: decoded)

        // 5. Clean document without unknown keys still omits customData["typography"] when reset to A4 Standard.
        var cleanDoc = StudioDocument()
        cleanDoc.typographyProfile = .literaryProse
        XCTAssertNotNil(cleanDoc.customData[StudioDocument.typographyCustomDataKey])
        cleanDoc.typographyProfile = .a4Standard
        XCTAssertNil(cleanDoc.customData[StudioDocument.typographyCustomDataKey])
    }

    // MARK: - Phase 0b: Legacy AV Row UUID Migration Stability

    func testPhase0b_LegacyAVRowUUIDMigrationArchivesOriginalBytesAndStaysStableAcrossSaveAndReload() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("1564-phase0b-av-\(UUID().uuidString)", isDirectory: true)
        let archiveDir = tempDir.appendingPathComponent("Archive", isDirectory: true)
        try FileManager.default.createDirectory(at: archiveDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let preservedRowID = UUID()
        var legacyDoc = StudioDocument()
        legacyDoc.applyTemplate(.documentary)
        legacyDoc.customData[StudioDocument.avScriptTableCustomDataKey] = .object([
            "isTabularMode": .bool(true),
            "v4TableMeta": .string("keep-table-meta"),
            "columns": .list([
                .object(["id": .string("visuals"), "title": .string("Visuals"), "isVisible": .bool(true)]),
                .object(["id": .string("narration"), "title": .string("Narration"), "isVisible": .bool(true)]),
                .object(["id": .string("sound"), "title": .string("Sound / SFX"), "isVisible": .bool(true)])
            ]),
            "rows": .list([
                .object([
                    "visuals": .string("WS — Tirana në agim"),
                    "narration": .string("Çelësi i kujtesës."),
                    "sound": .string("Era e mëngjesit"),
                    "v4RowCustom": .string("row-0-meta")
                ]),
                .object([
                    "id": .string(preservedRowID.uuidString),
                    "visuals": .string("CU — Ora e vjetër"),
                    "narration": .string("Tik-tak."),
                    "sound": .string("Tik-tak SFX")
                ]),
                .object([
                    "id": .string("not-a-valid-uuid"),
                    "visuals": .string("MS — Studio"),
                    "cells": .object([
                        "visuals": .string("MS — Studio"),
                        "_v4Anchor": .object(["locked": .bool(true)])
                    ])
                ])
            ])
        ])

        let fileURL = tempDir.appendingPathComponent("LegacyAV.1564")
        let originalBytes = try StudioFileCodec.encode(legacyDoc)
        try AtomicDocumentWriter.write(originalBytes, to: fileURL)

        // Migrate in single pass on disk with verified original-byte archiving.
        let artifact = try XCTUnwrap(try AVScriptTable.migrateLegacyRowIDs(fileAt: fileURL, archiveDirectory: archiveDir))
        XCTAssertEqual(artifact.migratedRowCount, 2)
        XCTAssertEqual(artifact.originalBytesArchive, originalBytes)
        XCTAssertEqual(artifact.originalSHA256, StudioFileCodec.sha256Hex(originalBytes))
        let archiveURL = try XCTUnwrap(artifact.archiveFileURL)
        XCTAssertEqual(try Data(contentsOf: archiveURL), originalBytes)

        let expectedRow0ID = AVScriptTable.deterministicLegacyRowUUID(documentID: legacyDoc.documentID, rowIndex: 0)
        let expectedRow2ID = AVScriptTable.deterministicLegacyRowUUID(documentID: legacyDoc.documentID, rowIndex: 2)
        let migratedTable = try XCTUnwrap(artifact.migratedDocument.avScriptTable)
        XCTAssertEqual(migratedTable.rows.map(\.id), [expectedRow0ID, preservedRowID, expectedRow2ID])

        // Reload via StudioFileCodec & AutosaveCoordinator -> UUIDs must stay identical across save -> reload.
        let reloaded1 = try StudioFileCodec.decode(Data(contentsOf: fileURL))
        XCTAssertEqual(reloaded1.avScriptTable?.rows.map(\.id), [expectedRow0ID, preservedRowID, expectedRow2ID])

        let coord = AutosaveCoordinator(file: fileURL)
        var reopened = try coord.reopen()
        XCTAssertEqual(reopened.avScriptTable?.rows.map(\.id), [expectedRow0ID, preservedRowID, expectedRow2ID])

        // Mutate a cell, save, and reload -> row UUIDs AND unknown fields remain 100% stable.
        var tableEdit = try XCTUnwrap(reopened.avScriptTable)
        tableEdit.rows[0].visuals = "WS — Tirana në agim (redaktuar)"
        reopened.avScriptTable = tableEdit
        coord.changed(reopened)
        try coord.flush()

        let reloaded2 = try StudioFileCodec.decode(Data(contentsOf: fileURL))
        XCTAssertEqual(reloaded2.avScriptTable?.rows.map(\.id), [expectedRow0ID, preservedRowID, expectedRow2ID])
        if case .object(let tbl) = reloaded2.customData[StudioDocument.avScriptTableCustomDataKey],
           case .list(let rows) = tbl["rows"],
           case .object(let r0) = rows.first,
           case .object(let r2) = rows.last,
           case .object(let r2Cells) = r2["cells"] {
            XCTAssertEqual(tbl["v4TableMeta"], .string("keep-table-meta"))
            XCTAssertEqual(r0["v4RowCustom"], .string("row-0-meta"))
            XCTAssertEqual(r2Cells["_v4Anchor"], .object(["locked": .bool(true)]))
        } else {
            XCTFail("Expected unknown AV fields to remain intact after migration + save + reload")
        }

        // Running migration a second time is a no-op (single-pass idempotent).
        XCTAssertNil(try AVScriptTable.migrateLegacyRowIDs(fileAt: fileURL, archiveDirectory: archiveDir))
    }

    // MARK: - Phase 0c: Clean Core Boundary & NFC/POSIX Casing Parity

    func testPhase0c_CoreBoundaryAndNFCPOSIXCasingParity() throws {
        // 1. Core/DocumentModel/TypographyProfile.swift must have zero AppKit imports while preserving font & fingerprint parity.
        let typoSourceURL = Self.packageRootURL.appendingPathComponent("Core/DocumentModel/TypographyProfile.swift")
        let typoSource = try String(contentsOf: typoSourceURL, encoding: .utf8)
        XCTAssertFalse(typoSource.contains("import AppKit"))

        let avSourceURL = Self.packageRootURL.appendingPathComponent("Core/DocumentModel/AVScriptTable.swift")
        let avSource = try String(contentsOf: avSourceURL, encoding: .utf8)
        XCTAssertFalse(avSource.contains("AppStrings"))
        XCTAssertFalse(avSource.contains("AppLanguage"))

        XCTAssertEqual(TypographyProfile.a4Standard.fingerprint, ElementMetrics.fingerprint)
        let resolvedStandard = TypographyProfile.a4Standard.resolved(for: TypographyTarget.action)
        XCTAssertEqual(CTFontCopyPostScriptName(resolvedStandard.ctFont) as String, CTFontCopyPostScriptName(ElementMetrics.font) as String)
        XCTAssertEqual(resolvedStandard.nsFont.fontName, (ElementMetrics.font as NSFont).fontName)

        // 2. AVScriptTable Core defaults stay pure English independent of UI AppLanguage.current.
        let previousLang = AppLanguage.current
        defer { AppLanguage.current = previousLang }
        AppLanguage.current = .sq

        let coreCols = AVScriptTable.defaultColumns()
        XCTAssertEqual(coreCols.map(\.title), ["Visuals", "Narration", "Sound / SFX"])
        let localizedSQCols = AVScriptTable.defaultColumns(language: .sq)
        XCTAssertEqual(localizedSQCols.map(\.title), ["Pamjet", "Naracioni", "Zëri / SFX"])

        var coreTable = AVScriptTable(columns: coreCols)
        let addedDefault = try XCTUnwrap(coreTable.addColumn())
        XCTAssertEqual(addedDefault.title, "Column 4")
        let addedLocalized = try XCTUnwrap(coreTable.addColumn(defaultTitle: "Kolona 5"))
        XCTAssertEqual(addedLocalized.title, "Kolona 5")

        // 3. Validate NFC normalization & en_US_POSIX casing parity (Albanian ë/ç, combining NFD, emoji ZWJ, CRLF).
        struct ParityCase {
            let name: String
            let input: String
            let expectedNFC: String
            let expectedUpperPOSIX: String
            let expectedNormalizedNewlinesNFC: String
            let expectedUTF16Length: Int
        }

        let cases: [ParityCase] = [
            ParityCase(
                name: "albanian-nfc-diacritics",
                input: "Çelësi i ëndrrave në Prishtinë — ëçËÇ",
                expectedNFC: "Çelësi i ëndrrave në Prishtinë — ëçËÇ",
                expectedUpperPOSIX: "ÇELËSI I ËNDRRAVE NË PRISHTINË — ËÇËÇ",
                expectedNormalizedNewlinesNFC: "Çelësi i ëndrrave në Prishtinë — ëçËÇ",
                expectedUTF16Length: 37
            ),
            ParityCase(
                name: "albanian-nfd-combining-sequences",
                input: "C\u{0327}ele\u{0308}si i e\u{0308}ndrrave ne\u{0308} Prishtine\u{0308} — e\u{0308}c\u{0327}E\u{0308}C\u{0327}",
                expectedNFC: "Çelësi i ëndrrave në Prishtinë — ëçËÇ",
                expectedUpperPOSIX: "ÇELËSI I ËNDRRAVE NË PRISHTINË — ËÇËÇ",
                expectedNormalizedNewlinesNFC: "Çelësi i ëndrrave në Prishtinë — ëçËÇ",
                expectedUTF16Length: 37
            ),
            ParityCase(
                name: "emoji-zwj-family-and-technologist",
                input: "Skena 👨‍👩‍👧‍👦 dhe 👩‍💻 në studio",
                expectedNFC: "Skena 👨‍👩‍👧‍👦 dhe 👩‍💻 në studio",
                expectedUpperPOSIX: "SKENA 👨‍👩‍👧‍👦 DHE 👩‍💻 NË STUDIO",
                expectedNormalizedNewlinesNFC: "Skena 👨‍👩‍👧‍👦 dhe 👩‍💻 në studio",
                expectedUTF16Length: 37
            ),
            ParityCase(
                name: "crlf-and-cr-normalization-with-combining-marks",
                input: "Rreshti 1: c\u{0327}ele\u{0308}si\r\nRreshti 2: e\u{0308}ndrra\rRreshti 3: 👨‍👩‍👧‍👦",
                expectedNFC: "Rreshti 1: çelësi\r\nRreshti 2: ëndrra\rRreshti 3: 👨‍👩‍👧‍👦",
                expectedUpperPOSIX: "RRESHTI 1: ÇELËSI\r\nRRESHTI 2: ËNDRRA\rRRESHTI 3: 👨‍👩‍👧‍👦",
                expectedNormalizedNewlinesNFC: "Rreshti 1: çelësi\nRreshti 2: ëndrra\nRreshti 3: 👨‍👩‍👧‍👦",
                expectedUTF16Length: 59
            ),
            ParityCase(
                name: "posix-locale-stable-i-casing",
                input: "int. kafeneja e vjete\u{0308}r - dite\u{0308} / iI",
                expectedNFC: "int. kafeneja e vjetër - ditë / iI",
                expectedUpperPOSIX: "INT. KAFENEJA E VJETËR - DITË / II",
                expectedNormalizedNewlinesNFC: "int. kafeneja e vjetër - ditë / iI",
                expectedUTF16Length: 34
            )
        ]

        let posix = Locale(identifier: "en_US_POSIX")
        let allCapsStyle = ResolvedTypographyStyle(capitalization: .allCaps)
        let normalStyle = ResolvedTypographyStyle(capitalization: .normal)

        for testCase in cases {
            let nfc = testCase.input.precomposedStringWithCanonicalMapping
            XCTAssertEqual(Array(nfc.utf8), Array(testCase.expectedNFC.utf8), "NFC mismatch for \(testCase.name)")
            XCTAssertEqual(nfc.utf16.count, testCase.expectedUTF16Length, "UTF-16 length mismatch for \(testCase.name)")

            let upperPOSIX = testCase.input.uppercased(with: posix).precomposedStringWithCanonicalMapping
            XCTAssertEqual(Array(upperPOSIX.utf8), Array(testCase.expectedUpperPOSIX.utf8), "POSIX upper mismatch for \(testCase.name)")
            XCTAssertEqual(Array(allCapsStyle.formatText(testCase.input).utf8), Array(testCase.expectedUpperPOSIX.utf8), "Style allCaps mismatch for \(testCase.name)")
            XCTAssertEqual(Array(normalStyle.formatText(testCase.input).utf8), Array(testCase.expectedNFC.utf8), "Style normal mismatch for \(testCase.name)")
            XCTAssertEqual(Array(ElementType.sceneHeading.normalize(testCase.input).utf8), Array(testCase.expectedUpperPOSIX.utf8), "ElementType.sceneHeading mismatch for \(testCase.name)")

            // Verify CRLF/CR normalization + NFC parity (matching AVScriptRow cell normalization).
            let avRow = AVScriptRow(visuals: testCase.input)
            XCTAssertEqual(Array(avRow.visuals.utf8), Array(testCase.expectedNormalizedNewlinesNFC.utf8), "CRLF/NFC mismatch for \(testCase.name)")
        }
    }

    // MARK: - H2: Corrupt-Primary Recovery Must Match Observed Base Revision (Never Overwrite Externally Repaired Primary)

    func testH2_CorruptPrimaryRecoveryRejectsConcurrentlyRepairedPrimaryAndPreservesBoth() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("1564-h2-corrupt-race-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let targetFile = tempDir.appendingPathComponent("CorruptRace.1564")
        let recoveryURL = targetFile.appendingPathExtension("recovery")

        // 1. Start with a corrupt primary file and a valid older recovery journal.
        try Data("{\"schemaVersion\":1, CORRUPT_BYTES".utf8).write(to: targetFile, options: .atomic)
        let olderJournalDoc = makeDoc("Older journal edit")
        try RecoveryJournal(url: recoveryURL).record(
            document: olderJournalDoc,
            baseModifiedTimestamp: Date().timeIntervalSince1970 - 120,
            baseHash: "old-hash"
        )

        // 2. Simulate an external repair replacing the corrupt primary right before recovery replay writes.
        let externallyRepairedDoc = makeDoc("Externally repaired primary", id: olderJournalDoc.documentID)
        let externallyRepairedData = try StudioFileCodec.encode(externallyRepairedDoc)

        let racingCoord = AutosaveCoordinator(file: targetFile)
        racingCoord.onBeforeRecoveryReplayWrite = {
            try? AtomicDocumentWriter.write(externallyRepairedData, to: targetFile)
        }

        XCTAssertThrowsError(try racingCoord.reopen()) { error in
            guard case AutosaveError.externalConflict(let url, .externallyReplaced) = error else {
                XCTFail("Expected externalConflict when corrupt primary was externally repaired mid-reopen, got \(error)")
                return
            }
            XCTAssertEqual(url, targetFile.standardizedFileURL)
        }

        // Externally repaired primary MUST stay intact and recovery journal MUST remain preserved on disk.
        XCTAssertEqual(try Data(contentsOf: targetFile), externallyRepairedData)
        XCTAssertTrue(FileManager.default.fileExists(atPath: recoveryURL.path))
        XCTAssertNil(racingCoord.quarantinedRecoveryURL)
        XCTAssertFalse(racingCoord.recoveredFromCorruptPrimary)

        // 3. Control: without concurrent external repair, corrupt-primary recovery backs up corrupt bytes and repairs cleanly.
        let cleanCorruptFile = tempDir.appendingPathComponent("CorruptClean.1564")
        let corruptBytes = Data("<<<corrupt-primary>>>".utf8)
        try corruptBytes.write(to: cleanCorruptFile, options: .atomic)
        try RecoveryJournal(url: cleanCorruptFile.appendingPathExtension("recovery")).record(
            document: olderJournalDoc,
            baseModifiedTimestamp: nil,
            baseHash: nil
        )
        let cleanCoord = AutosaveCoordinator(file: cleanCorruptFile)
        let recovered = try cleanCoord.reopen()
        XCTAssertEqual(recovered, olderJournalDoc)
        XCTAssertTrue(cleanCoord.recoveredFromCorruptPrimary)
        let corruptBackupURL = try XCTUnwrap(cleanCoord.lastOverrideBackupURL)
        XCTAssertEqual(try Data(contentsOf: corruptBackupURL), corruptBytes)
        XCTAssertFalse(FileManager.default.fileExists(atPath: cleanCoord.journal.url.path))
    }
}
