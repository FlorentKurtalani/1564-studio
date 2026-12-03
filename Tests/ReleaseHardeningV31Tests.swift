import AppKit
import XCTest
@testable import Studio

@MainActor
final class ReleaseHardeningV31Tests: XCTestCase {

    // MARK: - P0.1: Autosave External Modification / Replacement / Deletion Conflict Guard

    func testP0_1_AutosaveConflictGuardProtectsExternallyModifiedReplacedAndDeletedFiles() throws {
        _ = NSApplication.shared
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("1564-p01-conflict-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        func makeDoc(_ text: String, id: UUID = UUID()) -> StudioDocument {
            var doc = StudioDocument()
            doc.documentID = id
            doc.episodes[0].acts[0].scenes[0].elements = [
                ScriptElement(type: .action, runs: [TextRun(text: text)])
            ]
            return doc
        }

        // Case 1: In-place external modification (same inode, different hash)
        let modURL = tempDir.appendingPathComponent("Modified.1564")
        let baseDoc = makeDoc("Base version")
        try AtomicDocumentWriter.write(StudioFileCodec.encode(baseDoc), to: modURL)
        let modCoordinator = AutosaveCoordinator(file: modURL, journalDebounce: 0.05, commitDebounce: 0.1)
        _ = try modCoordinator.reopen()

        let localModDoc = makeDoc("Local unsaved edit", id: baseDoc.documentID)
        modCoordinator.changed(localModDoc)

        // Mutate file in-place (preserving inode) via FileHandle
        let externalModData = try StudioFileCodec.encode(makeDoc("External in-place edit", id: baseDoc.documentID))
        let fh = try FileHandle(forWritingTo: modURL)
        try fh.truncate(atOffset: 0)
        try fh.write(contentsOf: externalModData)
        try fh.close()

        XCTAssertThrowsError(try modCoordinator.flush()) { error in
            guard case AutosaveError.externalConflict(let url, .externallyModified) = error else {
                XCTFail("Expected externallyModified conflict, got \(error)")
                return
            }
            XCTAssertEqual(url, modURL.standardizedFileURL)
        }
        // External file must NOT be overwritten; local edits must be preserved in recovery journal.
        XCTAssertEqual(try Data(contentsOf: modURL), externalModData)
        XCTAssertTrue(FileManager.default.fileExists(atPath: modCoordinator.journal.url.path))
        let recoveredMod = try XCTUnwrap(try modCoordinator.journal.recover())
        XCTAssertEqual(recoveredMod.episodes[0].acts[0].scenes[0].elements[0].text, "Local unsaved edit")

        // Case 2: External atomic replacement (different inode)
        let repURL = tempDir.appendingPathComponent("Replaced.1564")
        let repBase = makeDoc("Original file")
        try AtomicDocumentWriter.write(StudioFileCodec.encode(repBase), to: repURL)
        let repWorkspace = try Workspace(fileURL: repURL)
        defer { repWorkspace.window?.close() }

        repWorkspace.textAdapter.replace(NSRange(location: 0, length: repWorkspace.textView.string.utf16.count), text: "Local draft")
        XCTAssertTrue(repWorkspace.hasUnsavedChanges)

        // Atomically replace on disk (new inode)
        let externalRepData = try StudioFileCodec.encode(makeDoc("Externally synced replacement", id: repBase.documentID))
        try AtomicDocumentWriter.write(externalRepData, to: repURL)

        XCTAssertThrowsError(try repWorkspace.flush()) { error in
            guard case AutosaveError.externalConflict(_, .externallyReplaced) = error else {
                XCTFail("Expected externallyReplaced conflict, got \(error)")
                return
            }
        }
        XCTAssertTrue(repWorkspace.hasUnsavedChanges)
        XCTAssertEqual(try Data(contentsOf: repURL), externalRepData)
        let repRecoveryURL = try XCTUnwrap(repWorkspace.recoveryJournalURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: repRecoveryURL.path))
        let repRecovered = try XCTUnwrap(try RecoveryJournal(url: repRecoveryURL).recover())
        XCTAssertEqual(repRecovered.episodes[0].acts[0].scenes[0].elements[0].text, "Local draft")

        // Case 3: External deletion
        let delURL = tempDir.appendingPathComponent("Deleted.1564")
        let delBase = makeDoc("Before deletion")
        try AtomicDocumentWriter.write(StudioFileCodec.encode(delBase), to: delURL)
        let delCoordinator = AutosaveCoordinator(file: delURL)
        _ = try delCoordinator.reopen()

        let localDelDoc = makeDoc("Local edit after deletion", id: delBase.documentID)
        delCoordinator.changed(localDelDoc)
        try FileManager.default.removeItem(at: delURL)

        XCTAssertThrowsError(try delCoordinator.flush()) { error in
            guard case AutosaveError.externalConflict(_, .externallyDeleted) = error else {
                XCTFail("Expected externallyDeleted conflict, got \(error)")
                return
            }
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: delURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: delCoordinator.journal.url.path))
        let delRecovered = try XCTUnwrap(try delCoordinator.journal.recover())
        XCTAssertEqual(delRecovered.episodes[0].acts[0].scenes[0].elements[0].text, "Local edit after deletion")

        // Explicit user override resolves conflict, writes primary, and clears recovery journal.
        try delCoordinator.forceOverwritePrimary(localDelDoc)
        XCTAssertTrue(FileManager.default.fileExists(atPath: delURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: delCoordinator.journal.url.path))
        XCTAssertNil(delCoordinator.lastConflict)
    }

    // MARK: - P0.2: Lossless Unknown-Field Preservation in customData (DevelopmentPacket & AVScriptTable)

    func testP0_2_LosslessUnknownFieldPreservationAcrossEditUndoAndSave() throws {
        _ = NSApplication.shared
        let row0ID = UUID()
        let row1ID = UUID()

        var doc = StudioDocument()
        doc.applyTemplate(.documentary)
        doc.customData["v4CloudSync"] = .object(["cursor": .string("sync-99"), "enabled": .bool(true)])
        doc.customData[StudioDocument.developmentPacketCustomDataKey] = .object([
            "logline": .string("Initial logline."),
            "synopsis": .string(""),
            "stepOutline": .string(""),
            "treatment": .string(""),
            "includeInPDFExport": .bool(false),
            "v4PitchDeckID": .string("deck-777")
        ])
        doc.customData[StudioDocument.avScriptTableCustomDataKey] = .object([
            "isTabularMode": .bool(true),
            "v4TableCursor": .string("tbl-rev-4"),
            "columns": .list([
                .object([
                    "id": .string(AVScriptColumn.visualsID),
                    "title": .string("Visuals"),
                    "isVisible": .bool(true),
                    "v4ColColor": .string("#EA7600")
                ]),
                .object([
                    "id": .string(AVScriptColumn.narrationID),
                    "title": .string("Narration"),
                    "isVisible": .bool(true),
                    "v4ColWidth": .number(320)
                ]),
                .object([
                    "id": .string(AVScriptColumn.soundID),
                    "title": .string("Sound / SFX"),
                    "isVisible": .bool(true)
                ])
            ]),
            "rows": .list([
                .object([
                    "id": .string(row0ID.uuidString),
                    "visuals": .string("WS — Dawn"),
                    "narration": .string("Opening"),
                    "sound": .string("Wind"),
                    "cells": .object([
                        AVScriptColumn.visualsID: .string("WS — Dawn"),
                        AVScriptColumn.narrationID: .string("Opening"),
                        AVScriptColumn.soundID: .string("Wind"),
                        "_v4CellMeta": .object(["locked": .bool(true)])
                    ]),
                    "v4RowDurationSec": .number(12)
                ]),
                .object([
                    "id": .string(row1ID.uuidString),
                    "visuals": .string("CU — Clock"),
                    "narration": .string("Ticking"),
                    "sound": .string("Tick"),
                    "cells": .object([
                        AVScriptColumn.visualsID: .string("CU — Clock"),
                        AVScriptColumn.narrationID: .string("Ticking"),
                        AVScriptColumn.soundID: .string("Tick")
                    ]),
                    "v4RowTag": .string("hero-shot")
                ])
            ])
        ])

        // 1. Clearing all known DevelopmentPacket fields must still preserve unknown keys inside developmentPacket.
        doc.developmentPacket = .empty
        if case .object(let packetDict) = doc.customData[StudioDocument.developmentPacketCustomDataKey] {
            XCTAssertEqual(packetDict["v4PitchDeckID"], .string("deck-777"))
            XCTAssertEqual(packetDict["logline"], .string(""))
        } else {
            XCTFail("Expected developmentPacket object with unknown key preserved")
        }

        // 2. Open -> edit cell -> delete row -> Undo -> rename column -> Undo -> encode/decode round-trip
        let workspace = Workspace(unsavedDocument: doc, hasUnsavedChanges: false)
        defer { workspace.close() }
        let avEditor = try XCTUnwrap(workspace.avTableView)

        avEditor.updateCellText("WS — Dawn edited", row: 0, columnID: AVScriptColumn.visualsID)
        avEditor.deleteRow(at: 1)
        XCTAssertEqual(workspace.currentDocument.avScriptTable?.rows.count, 1)
        workspace.undo(nil) // Restore deleted row 1 (must retain v4RowTag!)
        XCTAssertEqual(workspace.currentDocument.avScriptTable?.rows.count, 2)
        avEditor.renameColumn(id: AVScriptColumn.visualsID, to: "Picture")
        workspace.undo(nil) // Restore column title (must retain v4ColColor!)

        let encoded = try StudioFileCodec.encode(workspace.currentDocument)
        let decoded = try StudioFileCodec.decode(encoded)
        XCTAssertEqual(decoded.schemaVersion, 1)
        XCTAssertEqual(decoded.customData["v4CloudSync"], .object(["cursor": .string("sync-99"), "enabled": .bool(true)]))

        guard case .object(let devDict) = decoded.customData[StudioDocument.developmentPacketCustomDataKey] else {
            return XCTFail("Missing developmentPacket")
        }
        XCTAssertEqual(devDict["v4PitchDeckID"], .string("deck-777"))

        guard case .object(let tblDict) = decoded.customData[StudioDocument.avScriptTableCustomDataKey],
              case .list(let cols) = tblDict["columns"],
              case .object(let col0) = cols.first,
              case .object(let col1) = cols.dropFirst().first,
              case .list(let rows) = tblDict["rows"],
              case .object(let r0) = rows.first,
              case .object(let r0Cells) = r0["cells"],
              case .object(let r1) = rows.dropFirst().first else {
            return XCTFail("Missing preserved AV table JSON structure")
        }
        XCTAssertEqual(tblDict["v4TableCursor"], .string("tbl-rev-4"))
        XCTAssertEqual(col0["v4ColColor"], .string("#EA7600"))
        XCTAssertEqual(col1["v4ColWidth"], .number(320))
        XCTAssertEqual(r0["v4RowDurationSec"], .number(12))
        XCTAssertEqual(r0Cells["_v4CellMeta"], .object(["locked": .bool(true)]))
        XCTAssertEqual(r1["v4RowTag"], .string("hero-shot"))
        XCTAssertEqual(decoded.avScriptTable?.rows[0].visuals, "WS — Dawn edited")
    }

    // MARK: - P1.1: Guard FDX / Fountain Export on Tabular AV Documents

    func testP1_1_FDXAndFountainExportBlockedOnTabularAVWhilePDFRemainsEnabled() throws {
        _ = NSApplication.shared
        var avDoc = StudioDocument()
        avDoc.applyTemplate(.documentary)
        avDoc.avScriptTable = AVScriptTable(
            columns: AVScriptTable.defaultColumns(language: .en),
            rows: [AVScriptRow(visuals: "Shot 1", narration: "Voice", sound: "Ambience")],
            isTabularMode: true
        )

        // Core exporters reject tabular AV documents instead of silently writing empty scripts.
        XCTAssertThrowsError(try FDXExporter.export(avDoc)) { error in
            XCTAssertEqual(error as? FDXError, .unsupportedTabularAVMode)
        }
        XCTAssertThrowsError(try FountainExporter.export(avDoc)) { error in
            XCTAssertEqual(error as? FountainError, .unsupportedTabularAVMode)
        }

        let avWS = Workspace(unsavedDocument: avDoc, hasUnsavedChanges: false)
        defer { avWS.close() }

        // Main menu validation disables FDX & Fountain, keeps PDF & Print enabled.
        XCTAssertFalse(avWS.validateMenuItem(NSMenuItem(title: "FDX", action: #selector(Workspace.exportFDX), keyEquivalent: "")))
        XCTAssertFalse(avWS.validateMenuItem(NSMenuItem(title: "Fountain", action: #selector(Workspace.exportFountain), keyEquivalent: "")))
        XCTAssertTrue(avWS.validateMenuItem(NSMenuItem(title: "PDF", action: #selector(Workspace.exportPDF), keyEquivalent: "e")))
        XCTAssertTrue(avWS.validateMenuItem(NSMenuItem(title: "Print", action: #selector(Workspace.printDocument(_:)), keyEquivalent: "p")))

        // Toolbar export popup disables FDX & Fountain and keeps PDF enabled.
        let avMenu = avWS.buildExportMenu()
        XCTAssertEqual(avMenu.items.count, 3)
        XCTAssertTrue(avMenu.items[0].isEnabled)
        XCTAssertFalse(avMenu.items[1].isEnabled)
        XCTAssertFalse(avMenu.items[2].isEnabled)

        // Narrative workspace keeps all 3 export options enabled.
        let narrativeWS = Workspace(unsavedDocument: StudioDocument(), hasUnsavedChanges: false)
        defer { narrativeWS.close() }
        let narrativeMenu = narrativeWS.buildExportMenu()
        XCTAssertTrue(narrativeMenu.items.allSatisfy(\.isEnabled))
    }

    // MARK: - P1.2: Unified AV Table Undo / Redo Across Cell, Header, and Table Focus

    func testP1_2_UnifiedAVTableUndoRedoNeverDivergesOrWipesRedoStack() throws {
        _ = NSApplication.shared
        var doc = StudioDocument()
        doc.applyTemplate(.commercialAnimation)
        doc.avScriptTable = AVScriptTable(
            columns: AVScriptTable.defaultColumns(language: .en),
            rows: [AVScriptRow(visuals: "Initial", narration: "Line 1", sound: "FX 1")],
            isTabularMode: true
        )

        let workspace = Workspace(unsavedDocument: doc, hasUnsavedChanges: false)
        defer { workspace.close() }
        let window = try XCTUnwrap(workspace.window)
        window.contentView?.layoutSubtreeIfNeeded()
        let editor = try XCTUnwrap(workspace.avTableView)
        let tv = editor.backingTableView

        let cellView = try XCTUnwrap(tv.view(atColumn: 1, row: 0, makeIfNecessary: true))
        let cellField = try XCTUnwrap(cellView.subviews.first(where: { $0 is NSTextField }) as? NSTextField)
        let fieldEditor = try XCTUnwrap(workspace.windowWillReturnFieldEditor(window, to: cellField) as? NSTextView)

        let undoItem = NSMenuItem(title: "Undo", action: StudioMenuActions.undo, keyEquivalent: "z")
        let redoItem = NSMenuItem(title: "Redo", action: StudioMenuActions.redo, keyEquivalent: "z")

        // Edit inside cell -> immediate unified Undo availability (no shadow undo divergence)
        editor.controlTextDidBeginEditing(Notification(name: NSControl.textDidBeginEditingNotification, object: cellField))
        cellField.stringValue = "Edited Once"
        editor.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: cellField))
        XCTAssertTrue(fieldEditor.validateUserInterfaceItem(undoItem))
        XCTAssertTrue(workspace.validateMenuItem(undoItem))
        XCTAssertFalse(fieldEditor.validateUserInterfaceItem(redoItem))
        XCTAssertFalse(workspace.validateMenuItem(redoItem))

        // Undo while still inside cell -> restores "Initial" and enables Redo everywhere identically
        fieldEditor.perform(StudioMenuActions.undo, with: nil)
        XCTAssertEqual(workspace.currentDocument.avScriptTable?.rows[0].visuals, "Initial")
        XCTAssertTrue(fieldEditor.validateUserInterfaceItem(redoItem))
        XCTAssertTrue(workspace.validateMenuItem(redoItem))

        // Redo from field editor restores "Edited Once" without wiping redo stack
        fieldEditor.perform(StudioMenuActions.redo, with: nil)
        XCTAssertEqual(workspace.currentDocument.avScriptTable?.rows[0].visuals, "Edited Once")
        XCTAssertFalse(fieldEditor.validateUserInterfaceItem(redoItem))

        // Undo again -> start a diverging cell edit -> Redo MUST immediately become disabled across all responders
        workspace.undo(nil)
        XCTAssertTrue(fieldEditor.validateUserInterfaceItem(redoItem))
        let reloadedCellView = try XCTUnwrap(tv.view(atColumn: 1, row: 0, makeIfNecessary: true))
        let reloadedCellField = try XCTUnwrap(reloadedCellView.subviews.first(where: { $0 is NSTextField }) as? NSTextField)
        editor.controlTextDidBeginEditing(Notification(name: NSControl.textDidBeginEditingNotification, object: reloadedCellField))
        reloadedCellField.stringValue = "Diverging Edit"
        editor.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: reloadedCellField))
        XCTAssertFalse(fieldEditor.validateUserInterfaceItem(redoItem))
        XCTAssertFalse(workspace.validateMenuItem(redoItem))
        editor.controlTextDidEndEditing(Notification(name: NSControl.textDidEndEditingNotification, object: reloadedCellField))

        // Inline column rename shares the same unified field editor & Undo/Redo behavior
        editor.beginInlineColumnRename(atTableColumn: 1)
        let headerField = try XCTUnwrap(editor.activeInlineRenameField)
        let headerEditor = try XCTUnwrap(workspace.windowWillReturnFieldEditor(window, to: headerField) as? NSTextView)
        XCTAssertTrue(headerEditor === fieldEditor)
        headerField.stringValue = "Unsaved Draft"
        XCTAssertFalse(headerEditor.validateUserInterfaceItem(redoItem))
        headerEditor.perform(StudioMenuActions.undo, with: nil) // Cancels unsaved header draft cleanly
        XCTAssertNil(editor.activeInlineRenameField)
        XCTAssertEqual(workspace.currentDocument.avScriptTable?.visibleColumns[0].title, "Visuals")
        XCTAssertEqual(workspace.currentDocument.avScriptTable?.rows[0].visuals, "Diverging Edit")
    }

    // MARK: - P1.3: Duplicate UUID Sanitization on Decode

    func testP1_3_DuplicateRowUUIDsAndColumnIDsAreSanitizedOnDecode() throws {
        let collidingUUID = UUID()
        let rawJSON: JSONValue = .object([
            "isTabularMode": .bool(true),
            "columns": .list([
                .object(["id": .string("visuals"), "title": .string("Visuals"), "isVisible": .bool(true)]),
                .object(["id": .string("visuals"), "title": .string("Duplicate Visuals"), "isVisible": .bool(true)]),
                .object(["id": .string("narration"), "title": .string("Narration"), "isVisible": .bool(true)])
            ]),
            "rows": .list([
                .object(["id": .string(collidingUUID.uuidString), "visuals": .string("Short row")]),
                .object(["id": .string(collidingUUID.uuidString), "visuals": .string("Line 1\nLine 2\nLine 3\nLine 4")]),
                .object(["id": .string(collidingUUID.uuidString), "visuals": .string("Third row")])
            ])
        ])

        let decoded = try XCTUnwrap(AVScriptTable(jsonValue: rawJSON))
        XCTAssertEqual(decoded.columns.count, 2)
        XCTAssertEqual(Set(decoded.columns.map(\.id)).count, 2)
        XCTAssertEqual(decoded.rows.count, 3)
        XCTAssertEqual(Set(decoded.rows.map(\.id)).count, 3)
        XCTAssertEqual(decoded.rows[0].id, collidingUUID)
        XCTAssertEqual(decoded.rows[1].visuals, "Line 1\nLine 2\nLine 3\nLine 4")
        XCTAssertEqual(decoded.rows[2].visuals, "Third row")

        // Also verify Codable JSONDecoder path sanitizes colliding UUIDs
        let duplicatePayload = """
        {
          "isTabularMode": true,
          "columns": [
            {"id": "visuals", "title": "Visuals", "isVisible": true},
            {"id": "narration", "title": "Narration", "isVisible": true}
          ],
          "rows": [
            {"id": "\(collidingUUID.uuidString)", "visuals": "A"},
            {"id": "\(collidingUUID.uuidString)", "visuals": "B"}
          ]
        }
        """
        let codableDecoded = try JSONDecoder().decode(AVScriptTable.self, from: Data(duplicatePayload.utf8))
        XCTAssertEqual(codableDecoded.rows.count, 2)
        XCTAssertEqual(Set(codableDecoded.rows.map(\.id)).count, 2)
        XCTAssertEqual(codableDecoded.rows.map(\.visuals), ["A", "B"])
    }

    // MARK: - P1.4: Single-Pass SmartScreenplayParser.parseIfScreenplay

    func testP1_4_SinglePassParseIfScreenplayDetectsAndParsesOnce() throws {
        XCTAssertNil(SmartScreenplayParser.parseIfScreenplay("Single line without newline"))
        XCTAssertNil(SmartScreenplayParser.parseIfScreenplay("First ordinary prose sentence.\nSecond ordinary prose sentence."))

        let screenplayClip = """
        INT. STUDIO - NIGHT
        ARTA
        (quietly)
        Every word matters.
        """
        let parsed = try XCTUnwrap(SmartScreenplayParser.parseIfScreenplay(screenplayClip))
        XCTAssertEqual(parsed.map(\.type), [.sceneHeading, .character, .parenthetical, .dialogue])
        XCTAssertEqual(parsed.map(\.text), SmartScreenplayParser.parse(screenplayClip).map(\.text))
        XCTAssertTrue(SmartScreenplayParser.looksLikeScreenplay(screenplayClip))
    }

    // MARK: - P1.6 & P2: License Privacy Hygiene & Brandbook Paper Backdrop Tokens

    func testP1_6_And_P2_LicenseHygieneAndPaperBackdropTokens() {
        for lang in [AppLanguage.en, .sq] {
            let license = AppStrings.aboutLicenseBody(lang)
            XCTAssertTrue(license.contains("MIT License"))
            XCTAssertTrue(license.contains("Florent Kurtalani"))
            XCTAssertFalse(license.localizedCaseInsensitiveContains("vibe-coded"))
            XCTAssertFalse(license.localizedCaseInsensitiveContains("antigravity"))
            XCTAssertFalse(license.localizedCaseInsensitiveContains("codex"))
        }

        let dayWarm = StudioBrand.paperBackdropStyle(appMode: .day, warmPaper: true)
        let dayDark = StudioBrand.paperBackdropStyle(appMode: .day, warmPaper: false)
        let nightWarm = StudioBrand.paperBackdropStyle(appMode: .night, warmPaper: true)
        let nightDark = StudioBrand.paperBackdropStyle(appMode: .night, warmPaper: false)

        XCTAssertEqual(dayWarm.borderColor, StudioSheetPalette.day.borderColor)
        XCTAssertEqual(dayDark.borderColor, StudioSheetPalette.night.borderColor)
        XCTAssertEqual(nightWarm.borderColor, StudioSheetPalette.night.borderColor)
        XCTAssertEqual(nightDark.borderColor, StudioSheetPalette.night.borderColor)
        XCTAssertGreaterThan(nightWarm.shadowOpacity, dayWarm.shadowOpacity)
    }
}
