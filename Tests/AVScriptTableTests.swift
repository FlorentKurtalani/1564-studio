import AppKit
import PDFKit
import XCTest
@testable import Studio

@MainActor
final class AVScriptTableTests: XCTestCase {
    func testAVScriptTableRoundTripsThroughStudioFileCodecPreservingSchemaV1AndOtherCustomData() throws {
        var doc = StudioDocument()
        doc.applyTemplate(.documentary)
        doc.metadata["director"] = .string("Arbër Çela")
        doc.developmentPacket = DevelopmentPacket(
            logline: "Një dokumentar mbi arkivat e humbura.",
            synopsis: "Sinopsisi i plotë.",
            includeInPDFExport: true
        )
        var table = AVScriptTable(
            columns: [
                AVScriptColumn(id: AVScriptColumn.visualsID, title: "Pamjet", isVisible: true),
                AVScriptColumn(id: AVScriptColumn.narrationID, title: "Naracioni", isVisible: true),
                AVScriptColumn(id: AVScriptColumn.soundID, title: "Zëri / SFX", isVisible: false)
            ],
            rows: [
                AVScriptRow(
                    visuals: "PG — Shtëpia e vjetër në shi.",
                    narration: "Çdo mur ruan një kujtim të heshtur.",
                    sound: "Shiu mbi çati (SFX) — ruhet edhe kur kolona fshihet."
                )
            ],
            isTabularMode: true
        )
        let notesCol = try XCTUnwrap(table.addColumn(title: "Shënime Regjie"))
        table.rows[0].setText("Kamerë në dorë — 50mm", for: notesCol.id)
        doc.avScriptTable = table

        XCTAssertEqual(doc.schemaVersion, 1)
        let encoded = try StudioFileCodec.encode(doc)
        let decoded = try StudioFileCodec.decode(encoded)

        XCTAssertEqual(decoded.schemaVersion, 1)
        XCTAssertEqual(decoded.metadata["director"], .string("Arbër Çela"))
        XCTAssertEqual(decoded.developmentPacket.logline, "Një dokumentar mbi arkivat e humbura.")
        XCTAssertEqual(decoded.developmentPacket.synopsis, "Sinopsisi i plotë.")
        XCTAssertTrue(decoded.isTabularAVMode)
        XCTAssertEqual(decoded.avScriptTable, table)
        XCTAssertEqual(decoded.avScriptTable?.rows[0].sound, "Shiu mbi çati (SFX) — ruhet edhe kur kolona fshihet.")
        XCTAssertEqual(decoded.avScriptTable?.rows[0].text(for: notesCol.id), "Kamerë në dorë — 50mm")

        // Backward-compatible decoding of legacy AVScriptRow JSON (without "cells" dictionary)
        let legacyJSON: JSONValue = .object([
            "isTabularMode": .bool(true),
            "columns": .list([
                .object(["id": .string("visuals"), "title": .string("Visuals"), "isVisible": .bool(true)]),
                .object(["id": .string("narration"), "title": .string("Narration"), "isVisible": .bool(true)]),
                .object(["id": .string("sound"), "title": .string("Sound / SFX"), "isVisible": .bool(true)])
            ]),
            "rows": .list([
                .object([
                    "id": .string(UUID().uuidString),
                    "visuals": .string("WS — Bridge at dawn"),
                    "narration": .string("Legacy row narration"),
                    "sound": .string("Wind SFX")
                ])
            ])
        ])
        let legacyTable = try XCTUnwrap(AVScriptTable(jsonValue: legacyJSON))
        XCTAssertEqual(legacyTable.rows.count, 1)
        XCTAssertEqual(legacyTable.rows[0].visuals, "WS — Bridge at dawn")
        XCTAssertEqual(legacyTable.rows[0].narration, "Legacy row narration")
        XCTAssertEqual(legacyTable.rows[0].sound, "Wind SFX")
    }

    func testDynamicColumnsAndRowsEnforceMinTwoMaxSixEditableColumnsAndMinOneRow() throws {
        // Default blank table starts with 2 empty rows and 3 editable columns
        var table = AVScriptTable(columns: AVScriptTable.defaultColumns(language: .en))
        XCTAssertEqual(table.rows.count, 2)
        XCTAssertEqual(table.visibleColumns.count, 3)
        XCTAssertTrue(table.canAddColumn)
        XCTAssertTrue(table.canDeleteColumn)
        XCTAssertTrue(table.canDeleteRow)

        // Add columns up to max 6 editable columns
        let col4 = try XCTUnwrap(table.addColumn(title: "Camera"))
        let col5 = try XCTUnwrap(table.addColumn(title: "Timing"))
        let col6 = try XCTUnwrap(table.addColumn(title: "Notes"))
        XCTAssertEqual(table.visibleColumns.count, 6)
        XCTAssertFalse(table.canAddColumn)
        XCTAssertNil(table.addColumn(title: "Overflow"))
        XCTAssertEqual(table.visibleColumns.count, 6)

        table.rows[0].setText("35mm Dolly", for: col4.id)
        table.rows[0].setText("00:05", for: col5.id)
        table.rows[0].setText("Golden hour", for: col6.id)
        XCTAssertEqual(table.rows[0].text(for: col4.id), "35mm Dolly")

        // Delete columns down to min 2 editable columns
        XCTAssertTrue(table.deleteColumn(at: 5))
        XCTAssertTrue(table.deleteColumn(at: 4))
        XCTAssertTrue(table.deleteColumn(at: 3))
        XCTAssertTrue(table.deleteColumn(at: 2))
        XCTAssertEqual(table.visibleColumns.count, 2)
        XCTAssertFalse(table.canDeleteColumn)
        XCTAssertFalse(table.deleteColumn(at: 1))
        XCTAssertFalse(table.deleteColumn(at: 0))
        XCTAssertEqual(table.visibleColumns.count, 2)

        // Add and delete rows enforcing minimum 1 row
        let inserted = table.addRow(at: 1)
        XCTAssertEqual(inserted, 1)
        XCTAssertEqual(table.rows.count, 3)
        XCTAssertTrue(table.deleteRow(at: 2))
        XCTAssertTrue(table.deleteRow(at: 1))
        XCTAssertEqual(table.rows.count, 1)
        XCTAssertFalse(table.canDeleteRow)
        XCTAssertFalse(table.deleteRow(at: 0))
        XCTAssertEqual(table.rows.count, 1)
    }

    func testDocumentaryAndCommercialStarterGuidesInENAndSQAndNarrativeVsTabularModes() throws {
        _ = NSApplication.shared
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("1564-av-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let controller = StudioDocumentController(
            recentStore: RecentDocumentsStore(defaults: UserDefaults(suiteName: "studio.1564.test.av.\(UUID().uuidString)")!),
            templateStore: TemplateStore(directoryURL: tempDir.appendingPathComponent("Templates")),
            untitledRecoveryDirectory: tempDir.appendingPathComponent("Recovery")
        )

        for template in [DocumentTemplate.documentary, DocumentTemplate.commercialAnimation] {
            XCTAssertTrue(template.supportsTabularAVMode)

            // Narrative mode stays on standard ScreenplayTextView (not tabular)
            let narrativeWS = try controller.createNewDocument(
                template: template,
                title: "Narrative Test",
                saveURL: nil,
                activateWindow: false,
                includeStarterGuide: false,
                useTabularAVMode: false,
                language: .en
            )
            XCTAssertFalse(narrativeWS.isTabularAVMode)
            XCTAssertNil(narrativeWS.avTableView)
            narrativeWS.close()

            // Tabular mode without Starter Guide opens with 2 empty rows & 3 editable columns (+ fixed # column)
            let blankTabularWS = try controller.createNewDocument(
                template: template,
                title: "Blank AV",
                saveURL: nil,
                activateWindow: false,
                includeStarterGuide: false,
                useTabularAVMode: true,
                language: .en
            )
            XCTAssertTrue(blankTabularWS.isTabularAVMode)
            let avView = try XCTUnwrap(blankTabularWS.avTableView)
            XCTAssertEqual(blankTabularWS.currentDocument.avScriptTable?.rows.count, 2)
            XCTAssertEqual(blankTabularWS.currentDocument.avScriptTable?.visibleColumns.count, 3)

            // Verify native grid alignment and non-editable "#" column 0
            let tv = avView.backingTableView
            XCTAssertEqual(tv.numberOfColumns, 4) // "#" + 3 editable columns
            XCTAssertEqual(tv.tableColumns[0].identifier, AVTableEditorView.numberColumnID)
            XCTAssertFalse(tv.tableColumns[0].isEditable)
            XCTAssertEqual(tv.intercellSpacing, NSSize(width: 0, height: 0))
            XCTAssertTrue(tv.gridStyleMask.contains(.solidHorizontalGridLineMask))
            XCTAssertTrue(tv.gridStyleMask.contains(.solidVerticalGridLineMask))
            blankTabularWS.close()

            // Tabular mode WITH Starter Guide populates tailored rows in both EN and SQ
            for lang in [AppLanguage.en, .sq] {
                let guidedWS = try controller.createNewDocument(
                    template: template,
                    title: "Guided AV",
                    saveURL: nil,
                    activateWindow: false,
                    includeStarterGuide: true,
                    useTabularAVMode: true,
                    language: lang
                )
                let table = try XCTUnwrap(guidedWS.currentDocument.avScriptTable)
                XCTAssertTrue(table.isTabularMode)
                XCTAssertGreaterThanOrEqual(table.rows.count, 3)
                for row in table.rows {
                    XCTAssertFalse(row.visuals.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    XCTAssertFalse(row.narration.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    XCTAssertFalse(row.sound.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    XCTAssertEqual(Array(row.visuals.utf8), Array(row.visuals.precomposedStringWithCanonicalMapping.utf8))
                    XCTAssertEqual(Array(row.narration.utf8), Array(row.narration.precomposedStringWithCanonicalMapping.utf8))
                    XCTAssertEqual(Array(row.sound.utf8), Array(row.sound.precomposedStringWithCanonicalMapping.utf8))
                }
                guidedWS.close()
            }
        }
    }

    func testAVTableEditorMutationsAddDeleteColumnsRowsUndoRedoAndDirtyState() throws {
        _ = NSApplication.shared
        var doc = StudioDocument()
        doc.applyTemplate(.commercialAnimation)
        doc.avScriptTable = AVScriptTable(
            columns: AVScriptTable.defaultColumns(language: .en),
            rows: [AVScriptRow(visuals: "CU — Logo", narration: "Intro", sound: "Sting")],
            isTabularMode: true
        )

        let workspace = Workspace(unsavedDocument: doc, hasUnsavedChanges: false)
        defer { workspace.close() }

        let editor = try XCTUnwrap(workspace.avTableView)
        XCTAssertFalse(workspace.hasUnsavedChanges)

        // Add row + edit cell + add column + edit dynamic cell + delete column + rename column
        editor.addRow(after: 0, focusNewRow: false)
        XCTAssertEqual(workspace.currentDocument.avScriptTable?.rows.count, 2)
        XCTAssertTrue(workspace.hasUnsavedChanges)

        editor.updateCellText("MS — Çelësi i artë", row: 1, columnID: AVScriptColumn.visualsID)
        XCTAssertEqual(workspace.currentDocument.avScriptTable?.rows[1].visuals, "MS — Çelësi i artë")

        let addedCol = try XCTUnwrap(editor.addColumn(title: "Camera"))
        XCTAssertEqual(workspace.currentDocument.avScriptTable?.visibleColumns.count, 4)
        XCTAssertEqual(editor.backingTableView.numberOfColumns, 5) // "#" + 4 editable columns

        editor.updateCellText("Dolly In", row: 1, columnID: addedCol.id)
        XCTAssertEqual(workspace.currentDocument.avScriptTable?.rows[1].text(for: addedCol.id), "Dolly In")

        XCTAssertTrue(editor.deleteColumn(at: 3))
        XCTAssertEqual(workspace.currentDocument.avScriptTable?.visibleColumns.count, 3)

        editor.renameColumn(id: AVScriptColumn.visualsID, to: "Video")
        XCTAssertEqual(workspace.currentDocument.avScriptTable?.columns[0].title, "Video")

        // Undo reverses rename -> delete column -> dynamic cell edit -> add column -> cell edit -> row add
        workspace.undoEdit()
        XCTAssertEqual(workspace.currentDocument.avScriptTable?.columns[0].title, "Visuals")
        workspace.undoEdit()
        XCTAssertEqual(workspace.currentDocument.avScriptTable?.visibleColumns.count, 4)
        XCTAssertEqual(workspace.currentDocument.avScriptTable?.rows[1].text(for: addedCol.id), "Dolly In")
        workspace.undoEdit()
        XCTAssertEqual(workspace.currentDocument.avScriptTable?.rows[1].text(for: addedCol.id), "")
        workspace.undoEdit()
        XCTAssertEqual(workspace.currentDocument.avScriptTable?.visibleColumns.count, 3)
        workspace.undoEdit()
        XCTAssertEqual(workspace.currentDocument.avScriptTable?.rows[1].visuals, "")
        workspace.undoEdit()
        XCTAssertEqual(workspace.currentDocument.avScriptTable?.rows.count, 1)

        // Redo re-applies cleanly
        workspace.redoEdit()
        XCTAssertEqual(workspace.currentDocument.avScriptTable?.rows.count, 2)

        // Delete row and undo
        editor.deleteRow(at: 1)
        XCTAssertEqual(workspace.currentDocument.avScriptTable?.rows.count, 1)
        workspace.undoEdit()
        XCTAssertEqual(workspace.currentDocument.avScriptTable?.rows.count, 2)
    }

    func testAVScriptTableA4PDFExportDynamicColumnsIncludingPagination() throws {
        var table = AVScriptTable(columns: AVScriptTable.defaultColumns(language: .sq), rows: [], isTabularMode: true)
        let cameraCol = try XCTUnwrap(table.addColumn(title: "Kamera"))
        table.rows = (1...18).map { i in
            AVScriptRow(cells: [
                AVScriptColumn.visualsID: "Skena \(i): Pamje e gjerë mbi qytetin e vjetër me rrugë me kalldrëm dhe dritë të ngrohtë.",
                AVScriptColumn.narrationID: "Naracioni \(i): Çdo rrëfim dokumentar kërkon qartësi mes pamjes dhe zërit — tekst me ë dhe ç.",
                AVScriptColumn.soundID: "SFX \(i): Ambjent i qetë + muzikë me violonçel.",
                cameraCol.id: "50mm · Plan \(i)"
            ])
        }

        let titlePage = TitlePage(title: "Kujtesa e Qytetit", author: "Arta Çela")

        // 4-Column Multi-Page A4 PDF (including dynamic custom column)
        let pdf4Data = try ScreenplayPDF.avTableData(table, titlePage: titlePage, language: .sq)
        let pdf4 = try XCTUnwrap(PDFDocument(data: pdf4Data))
        XCTAssertGreaterThanOrEqual(pdf4.pageCount, 3)
        for i in 0..<pdf4.pageCount {
            let page = try XCTUnwrap(pdf4.page(at: i))
            let box = page.bounds(for: .mediaBox)
            XCTAssertEqual(box.width, A4Geometry.width, accuracy: 0.5)
            XCTAssertEqual(box.height, A4Geometry.height, accuracy: 0.5)
        }
        let tablePage1Text = pdf4.page(at: 1)?.string ?? ""
        let tablePage2Text = pdf4.page(at: 2)?.string ?? ""
        XCTAssertTrue(tablePage1Text.contains("PAMJET"))
        XCTAssertTrue(tablePage1Text.contains("NARACIONI"))
        XCTAssertTrue(tablePage1Text.contains("ZËRI / SFX"))
        XCTAssertTrue(tablePage1Text.contains("KAMERA"))
        XCTAssertTrue(tablePage1Text.contains("Skena 1"))
        XCTAssertTrue(tablePage1Text.contains("50mm · Plan 1"))
        // Column headers repeat at the top of page 2
        XCTAssertTrue(tablePage2Text.contains("PAMJET"))
        XCTAssertTrue(tablePage2Text.contains("KAMERA"))

        // 2-Column A4 PDF (after deleting down to 2 editable columns)
        var twoColTable = table
        XCTAssertTrue(twoColTable.deleteColumn(at: 3))
        XCTAssertTrue(twoColTable.deleteColumn(at: 2))
        let pdf2Data = try ScreenplayPDF.avTableData(twoColTable, titlePage: TitlePage(), language: .en)
        let pdf2 = try XCTUnwrap(PDFDocument(data: pdf2Data))
        XCTAssertGreaterThanOrEqual(pdf2.pageCount, 2)
        let twoColPage0 = try XCTUnwrap(pdf2.page(at: 0))
        let box2 = twoColPage0.bounds(for: .mediaBox)
        XCTAssertEqual(box2.width, A4Geometry.width, accuracy: 0.5)
        XCTAssertEqual(box2.height, A4Geometry.height, accuracy: 0.5)
        let twoColText = twoColPage0.string ?? ""
        XCTAssertTrue(twoColText.contains("PAMJET"))
        XCTAssertTrue(twoColText.contains("NARACIONI"))
        XCTAssertFalse(twoColText.contains("ZËRI / SFX"))
        XCTAssertFalse(twoColText.contains("KAMERA"))
    }

    func test200RowVirtualizedAVTableHeightCalculationAndA4PDFExportPerformance() throws {
        _ = NSApplication.shared
        let startTime = CFAbsoluteTimeGetCurrent()

        var table = AVScriptTable(columns: AVScriptTable.defaultColumns(language: .en), rows: [], isTabularMode: true)
        let notesCol = try XCTUnwrap(table.addColumn(title: "Notes"))
        table.rows = (1...200).map { i in
            AVScriptRow(cells: [
                AVScriptColumn.visualsID: "Shot \(i): Wide tracking shot through the morning market with warm natural backlight.",
                AVScriptColumn.narrationID: "VO \(i): Every frame carries the rhythm of the city waking up — ë dhe ç.",
                AVScriptColumn.soundID: "Ambience \(i): Footsteps, soft chatter, distant tram bell.",
                notesCol.id: i % 5 == 0 ? "Steadicam · 24fps · Natural light\nKeep horizon level." : "Handheld"
            ])
        }
        XCTAssertEqual(table.rows.count, 200)

        var doc = StudioDocument()
        doc.applyTemplate(.documentary)
        doc.avScriptTable = table
        let workspace = Workspace(unsavedDocument: doc, hasUnsavedChanges: false)
        defer { workspace.close() }

        let editor = try XCTUnwrap(workspace.avTableView)
        XCTAssertEqual(editor.backingTableView.numberOfRows, 200)
        XCTAssertEqual(editor.backingTableView.numberOfColumns, 5) // "#" + 4 editable columns

        // Measure all 200 row heights via cache and verify multi-line row grows taller than minimum
        var totalHeight: CGFloat = 0
        for rowIdx in 0..<200 {
            let h = editor.cachedHeight(forRowAt: rowIdx)
            XCTAssertGreaterThanOrEqual(h, 42)
            totalHeight += h
        }
        XCTAssertGreaterThan(totalHeight, 200 * 42)

        // Export 200-row table to physical A4 PDF
        let pdfData = try ScreenplayPDF.avTableData(
            table,
            titlePage: TitlePage(title: "200 Shot Documentary", author: "Arta Çela"),
            language: .en
        )
        let pdf = try XCTUnwrap(PDFDocument(data: pdfData))
        XCTAssertGreaterThanOrEqual(pdf.pageCount, 8)
        let lastPage = try XCTUnwrap(pdf.page(at: pdf.pageCount - 1))
        XCTAssertEqual(lastPage.bounds(for: .mediaBox).width, A4Geometry.width, accuracy: 0.5)
        XCTAssertEqual(lastPage.bounds(for: .mediaBox).height, A4Geometry.height, accuracy: 0.5)
        XCTAssertTrue((lastPage.string ?? "").contains("Shot 200"))

        let elapsed = CFAbsoluteTimeGetCurrent() - startTime
        XCTAssertLessThan(elapsed, 5.0, "200-row AV Table creation, height calculation, and PDF export took too long: \(elapsed)s")
    }

    func testAVTableGridAlignmentInlineRenameContextMenuToolbarCompactnessAndFullUndoRedoRoundTrips() throws {
        _ = NSApplication.shared
        var doc = StudioDocument()
        doc.applyTemplate(.documentary)
        doc.avScriptTable = AVScriptTable(
            columns: AVScriptTable.defaultColumns(language: .en),
            rows: [
                AVScriptRow(
                    visuals: "Line 1 — Wide establishing shot over the valley.\nLine 2 — Slow pan across stone rooftops.\nLine 3 — Golden hour light hits the bell tower.",
                    narration: "Narration opening.",
                    sound: "Wind and distant bells."
                ),
                AVScriptRow(visuals: "CU — Hands on old map.", narration: "Second beat.", sound: "Paper rustle.")
            ],
            isTabularMode: true
        )

        let workspace = Workspace(unsavedDocument: doc, hasUnsavedChanges: false)
        defer { workspace.close() }
        let window = try XCTUnwrap(workspace.window)
        window.contentView?.layoutSubtreeIfNeeded()

        let editor = try XCTUnwrap(workspace.avTableView)
        editor.layoutSubtreeIfNeeded()

        // 1. Toolbar compactness & single row-count indicator (no duplicate Workspace sub-bar counter)
        XCTAssertTrue(workspace.isWorkspaceSubbarCounterHidden)
        XCTAssertEqual(editor.rowCountText, AppStrings.avRowCount(2, AppLanguage.current))
        XCTAssertGreaterThan(editor.addRowToolbarButton.frame.width, 60)
        XCTAssertLessThan(editor.addRowToolbarButton.frame.width, 180, "+ Add Row pill should stay compact, not stretch across toolbar")

        // 2. Zero-drift vertical grid alignment between header and body rows on multiline rows
        let tv = editor.backingTableView
        XCTAssertGreaterThan(editor.cachedHeight(forRowAt: 0), 50)
        for col in 0..<(tv.numberOfColumns - 1) {
            let headerX = editor.headerVerticalDividerX(forColumn: col)
            let bodyX = editor.bodyVerticalDividerX(forColumn: col)
            XCTAssertEqual(headerX, bodyX, accuracy: 0.01, "Column \(col) vertical hairline drifted between header and body")
        }

        // 3. Column 0 ("#") stays strictly locked: no context menu, no inline rename, immutable in model
        XCTAssertNil(editor.headerContextMenu(forTableColumn: 0))
        editor.beginInlineColumnRename(atTableColumn: 0)
        XCTAssertNil(editor.activeInlineRenameField)
        editor.renameColumn(id: AVTableEditorView.numberColumnID.rawValue, to: "Hacked")
        XCTAssertEqual(tv.tableColumns[0].title, "#")

        // 4. Right-click header context menu on editable columns (Rename Column… + Delete Column enabled/disabled)
        let col1Menu = try XCTUnwrap(editor.headerContextMenu(forTableColumn: 1))
        XCTAssertEqual(col1Menu.items.count, 2)
        XCTAssertTrue(col1Menu.items[0].isEnabled)
        XCTAssertTrue(col1Menu.items[1].isEnabled) // 3 editable columns -> Delete Column enabled

        // 5. Inline column rename: Esc cancels without mutation; Enter commits and registers Undo/Redo
        editor.beginInlineColumnRename(atTableColumn: 1)
        let cancelField = try XCTUnwrap(editor.activeInlineRenameField)
        cancelField.stringValue = "Should Cancel"
        editor.finishInlineColumnRename(commit: false)
        XCTAssertNil(editor.activeInlineRenameField)
        XCTAssertEqual(workspace.currentDocument.avScriptTable?.visibleColumns[0].title, "Visuals")
        XCTAssertFalse(editor.canPerformUndo)

        editor.beginInlineColumnRename(atTableColumn: 1)
        let commitField = try XCTUnwrap(editor.activeInlineRenameField)
        commitField.stringValue = "Picture"
        editor.finishInlineColumnRename(commit: true)
        XCTAssertEqual(workspace.currentDocument.avScriptTable?.visibleColumns[0].title, "Picture")
        XCTAssertEqual(tv.tableColumns[1].title, "Picture")
        XCTAssertTrue(workspace.hasUnsavedChanges)

        // Verify Edit → Undo / Redo menu validation & execution via StudioMenuActions on Workspace
        let undoItem = NSMenuItem(title: "Undo", action: StudioMenuActions.undo, keyEquivalent: "z")
        let redoItem = NSMenuItem(title: "Redo", action: StudioMenuActions.redo, keyEquivalent: "z")
        XCTAssertTrue(workspace.validateMenuItem(undoItem))
        XCTAssertFalse(workspace.validateMenuItem(redoItem))

        workspace.undo(nil)
        XCTAssertEqual(workspace.currentDocument.avScriptTable?.visibleColumns[0].title, "Visuals")
        XCTAssertEqual(tv.tableColumns[1].title, "Visuals")
        XCTAssertTrue(workspace.validateMenuItem(redoItem))

        workspace.redo(nil)
        XCTAssertEqual(workspace.currentDocument.avScriptTable?.visibleColumns[0].title, "Picture")
        XCTAssertEqual(tv.tableColumns[1].title, "Picture")

        // 6. Full Undo/Redo round-trips across live Field Editor cell edits, add/delete row, add/delete column
        let cellView = try XCTUnwrap(tv.view(atColumn: 2, row: 1, makeIfNecessary: true))
        let cellField = try XCTUnwrap(cellView.subviews.first(where: { $0 is NSTextField }) as? NSTextField)
        let fieldEditor = try XCTUnwrap(workspace.windowWillReturnFieldEditor(window, to: cellField) as? NSTextView)
        XCTAssertTrue(fieldEditor.isFieldEditor)

        // Simulate active cell edit session (begin -> change -> end)
        editor.controlTextDidBeginEditing(Notification(name: NSControl.textDidBeginEditingNotification, object: cellField))
        cellField.stringValue = "Updated live narration"
        editor.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: cellField))
        XCTAssertEqual(workspace.currentDocument.avScriptTable?.rows[1].narration, "Updated live narration")
        editor.controlTextDidEndEditing(Notification(name: NSControl.textDidEndEditingNotification, object: cellField))

        // After leaving cell, Field Editor must NOT swallow ⌘Z — it must validate true and undo the committed cell edit
        XCTAssertTrue(fieldEditor.validateUserInterfaceItem(undoItem))
        fieldEditor.perform(StudioMenuActions.undo, with: nil)
        XCTAssertEqual(workspace.currentDocument.avScriptTable?.rows[1].narration, "Second beat.")

        // Redo via Field Editor restores committed cell edit cleanly
        XCTAssertTrue(fieldEditor.validateUserInterfaceItem(redoItem))
        fieldEditor.perform(StudioMenuActions.redo, with: nil)
        XCTAssertEqual(workspace.currentDocument.avScriptTable?.rows[1].narration, "Updated live narration")

        // Add row -> Delete row -> Add column -> Delete column down to min 2 (disabling context Delete Column)
        editor.addRow(after: 1, focusNewRow: false)
        XCTAssertEqual(workspace.currentDocument.avScriptTable?.rows.count, 3)
        editor.deleteRow(at: 2)
        XCTAssertEqual(workspace.currentDocument.avScriptTable?.rows.count, 2)

        let extraCol = try XCTUnwrap(editor.addColumn(title: "Timing"))
        XCTAssertEqual(workspace.currentDocument.avScriptTable?.visibleColumns.count, 4)
        XCTAssertTrue(editor.deleteColumn(at: 3))
        XCTAssertTrue(editor.deleteColumn(at: 2)) // Down to min 2 editable columns
        XCTAssertEqual(workspace.currentDocument.avScriptTable?.visibleColumns.count, 2)
        let minColMenu = try XCTUnwrap(editor.headerContextMenu(forTableColumn: 1))
        XCTAssertFalse(minColMenu.items[1].isEnabled, "Delete Column must be disabled at min 2 editable columns")

        // Undo all structural edits step-by-step and then Redo all of them back
        workspace.undo(nil) // restores col 2 (Sound / SFX)
        XCTAssertEqual(workspace.currentDocument.avScriptTable?.visibleColumns.count, 3)
        workspace.undo(nil) // restores col 3 (Timing)
        XCTAssertEqual(workspace.currentDocument.avScriptTable?.visibleColumns.count, 4)
        XCTAssertEqual(workspace.currentDocument.avScriptTable?.visibleColumns[3].id, extraCol.id)
        workspace.undo(nil) // removes Timing
        XCTAssertEqual(workspace.currentDocument.avScriptTable?.visibleColumns.count, 3)
        workspace.undo(nil) // restores deleted row 2
        XCTAssertEqual(workspace.currentDocument.avScriptTable?.rows.count, 3)
        workspace.undo(nil) // removes added row 2
        XCTAssertEqual(workspace.currentDocument.avScriptTable?.rows.count, 2)

        // Redo every structural step cleanly
        workspace.redo(nil)
        XCTAssertEqual(workspace.currentDocument.avScriptTable?.rows.count, 3)
        workspace.redo(nil)
        XCTAssertEqual(workspace.currentDocument.avScriptTable?.rows.count, 2)
        workspace.redo(nil)
        XCTAssertEqual(workspace.currentDocument.avScriptTable?.visibleColumns.count, 4)
        workspace.redo(nil)
        XCTAssertEqual(workspace.currentDocument.avScriptTable?.visibleColumns.count, 3)
        workspace.redo(nil)
        XCTAssertEqual(workspace.currentDocument.avScriptTable?.visibleColumns.count, 2)
    }
}
