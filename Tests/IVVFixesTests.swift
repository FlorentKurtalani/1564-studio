import AppKit
import PDFKit
import XCTest
@testable import Studio

@MainActor
final class IVVFixesTests: XCTestCase {

    // MARK: - P1-1: Named Project Without Author Saves Development Packet & Character Stats Cleanly

    func testP1_1_NamedProjectWithoutAuthorSavesDevelopmentPacketAndEnforcesValidationOnlyOnTitlePageEdit() throws {
        _ = NSApplication.shared

        let host = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 820, height: 640),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        host.isReleasedWhenClosed = false
        defer { host.close() }

        var doc = StudioDocument()
        doc.titlePage = TitlePage(title: "Projekti Im", author: "")
        XCTAssertFalse(doc.titlePage.title.isEmpty)
        XCTAssertTrue(doc.titlePage.author.isEmpty)

        // 1. Named project with empty author: editing Development Packet (Tab 2) & Character Stats (Tab 3) saves cleanly.
        let sheet = TitlePageSheet()
        var savedResult: TitlePageHubResult?
        sheet.show(host, document: doc, warmPaper: false) { result in
            savedResult = result
        }

        XCTAssertTrue(sheet.isSaveEnabledForTesting)
        XCTAssertFalse(sheet.isValidationHintVisibleForTesting)

        sheet.selectMainTabForTesting(1)
        sheet.setDevelopmentPacketTextForTesting("Një regjisor mbron arkivin e tij të skenarëve.", section: .logline)
        sheet.selectMainTabForTesting(2)
        sheet.setStatsIncludePDFForTesting(true)

        XCTAssertTrue(sheet.isSaveEnabledForTesting)
        XCTAssertFalse(sheet.isValidationHintVisibleForTesting)

        sheet.activeSaveButtonForTesting?.performClick(nil)

        let result = try XCTUnwrap(savedResult)
        XCTAssertEqual(result.titlePage.title, "Projekti Im")
        XCTAssertEqual(result.titlePage.author, "")
        XCTAssertEqual(result.developmentPacket.logline, "Një regjisor mbron arkivin e tij të skenarëve.")
        XCTAssertTrue(result.characterStatsConfig.includeInPDFExport)

        // 2. Actively editing Title Page fields while author is empty disables Save and shows the inline hint.
        let sheet2 = TitlePageSheet()
        var savedResult2: TitlePageHubResult?
        sheet2.show(host, document: doc, warmPaper: false) { result in
            savedResult2 = result
        }

        XCTAssertTrue(sheet2.isSaveEnabledForTesting)
        sheet2.setTitlePageFieldForTesting(index: 2, value: "Romani Origjinal")
        XCTAssertFalse(sheet2.isSaveEnabledForTesting)
        XCTAssertTrue(sheet2.isValidationHintVisibleForTesting)

        // Filling Author re-enables Save and hides the hint.
        sheet2.setTitlePageFieldForTesting(index: 3, value: "Arta Çela")
        XCTAssertTrue(sheet2.isSaveEnabledForTesting)
        XCTAssertFalse(sheet2.isValidationHintVisibleForTesting)

        sheet2.activeSaveButtonForTesting?.performClick(nil)
        let result2 = try XCTUnwrap(savedResult2)
        XCTAssertEqual(result2.titlePage.basedOn, "Romani Origjinal")
        XCTAssertEqual(result2.titlePage.author, "Arta Çela")

        // 3. Static validation edge cases: reverting an edit or clearing all fields remains saveable.
        XCTAssertTrue(TitlePageSheet.canSave(
            currentTitlePage: TitlePage(title: "Titull", author: ""),
            initialTitlePage: TitlePage(title: "Titull", author: ""),
            didEditTitlePage: true
        ))
        XCTAssertTrue(TitlePageSheet.canSave(
            currentTitlePage: TitlePage(),
            initialTitlePage: TitlePage(title: "Titull", author: "Autor"),
            didEditTitlePage: true
        ))
        XCTAssertFalse(TitlePageSheet.canSave(
            currentTitlePage: TitlePage(title: "Titull i ri", author: ""),
            initialTitlePage: TitlePage(),
            didEditTitlePage: true
        ))
    }

    // MARK: - P1-2: Keyboard & VoiceOver Accessibility on Custom Interactive Controls

    func testP1_2_KeyboardAndVoiceOverAccessibilityOnCustomControls() throws {
        _ = NSApplication.shared

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 500, height: 300),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        win.isReleasedWhenClosed = false
        defer { win.close() }

        let spaceEvent = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: win.windowNumber,
            context: nil,
            characters: " ",
            charactersIgnoringModifiers: " ",
            isARepeat: false,
            keyCode: 49
        ))
        let returnEvent = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: win.windowNumber,
            context: nil,
            characters: "\r",
            charactersIgnoringModifiers: "\r",
            isARepeat: false,
            keyCode: 36
        ))

        // 1. StudioPillButton
        var pillClicks = 0
        let pill = StudioPillButton(title: "Save", style: .neutral, palette: .dark)
        pill.onClick = { pillClicks += 1 }
        win.contentView?.addSubview(pill)

        XCTAssertTrue(pill.acceptsFirstResponder)
        XCTAssertTrue(pill.isAccessibilityElement())
        XCTAssertEqual(pill.accessibilityRole(), .button)
        XCTAssertEqual(pill.accessibilityLabel(), "Save")

        XCTAssertTrue(win.makeFirstResponder(pill))
        XCTAssertEqual(pill.layer?.borderColor, StudioBrand.accent.cgColor)

        pill.performClick(nil)
        XCTAssertEqual(pillClicks, 1)
        XCTAssertTrue(pill.accessibilityPerformPress())
        XCTAssertEqual(pillClicks, 2)
        pill.keyDown(with: spaceEvent)
        XCTAssertEqual(pillClicks, 3)
        pill.keyDown(with: returnEvent)
        XCTAssertEqual(pillClicks, 4)

        pill.isEnabled = false
        XCTAssertFalse(pill.acceptsFirstResponder)
        XCTAssertFalse(pill.accessibilityPerformPress())
        pill.performClick(nil)
        XCTAssertEqual(pillClicks, 4)

        // 2. TemplateOptionCard
        var cardSelects = 0
        var cardDoubleClicks = 0
        let card = TemplateOptionCard(template: .screenplay, lang: .en)
        card.onSelect = { cardSelects += 1 }
        card.onDoubleClick = { cardDoubleClicks += 1 }
        win.contentView?.addSubview(card)

        XCTAssertTrue(card.acceptsFirstResponder)
        XCTAssertTrue(card.isAccessibilityElement())
        XCTAssertEqual(card.accessibilityRole(), .button)
        XCTAssertTrue(win.makeFirstResponder(card))
        XCTAssertEqual(card.layer?.borderColor, StudioBrand.accent.cgColor)
        card.keyDown(with: spaceEvent)
        XCTAssertEqual(cardSelects, 1)
        XCTAssertEqual(cardDoubleClicks, 0)
        card.keyDown(with: returnEvent)
        XCTAssertEqual(cardSelects, 2)
        XCTAssertEqual(cardDoubleClicks, 1)
        XCTAssertTrue(card.accessibilityPerformPress())
        XCTAssertEqual(cardSelects, 3)

        // 3. RecentProjectRow
        var openedURL: URL?
        let sampleURL = URL(fileURLWithPath: "/tmp/SampleProject.1564")
        let recentRow = RecentProjectRow(url: sampleURL)
        recentRow.onOpen = { openedURL = $0 }
        win.contentView?.addSubview(recentRow)

        XCTAssertTrue(recentRow.acceptsFirstResponder)
        XCTAssertTrue(recentRow.isAccessibilityElement())
        XCTAssertEqual(recentRow.accessibilityRole(), .button)
        XCTAssertTrue(win.makeFirstResponder(recentRow))
        XCTAssertEqual(recentRow.layer?.borderColor, StudioBrand.accent.cgColor)
        recentRow.keyDown(with: spaceEvent)
        XCTAssertEqual(openedURL, sampleURL)
        openedURL = nil
        XCTAssertTrue(recentRow.accessibilityPerformPress())
        XCTAssertEqual(openedURL, sampleURL)

        // 4. TargetRowButton
        var selectedTarget: TypographyTarget?
        let targetRow = TargetRowButton(target: .dialogue, title: "Dialogue", palette: .dark)
        targetRow.onSelect = { selectedTarget = $0 }
        win.contentView?.addSubview(targetRow)

        XCTAssertTrue(targetRow.acceptsFirstResponder)
        XCTAssertTrue(targetRow.isAccessibilityElement())
        XCTAssertEqual(targetRow.accessibilityRole(), .button)
        XCTAssertTrue(win.makeFirstResponder(targetRow))
        XCTAssertEqual(targetRow.layer?.borderColor, StudioBrand.accent.cgColor)
        targetRow.keyDown(with: returnEvent)
        XCTAssertEqual(selectedTarget, .dialogue)
        selectedTarget = nil
        XCTAssertTrue(targetRow.accessibilityPerformPress())
        XCTAssertEqual(selectedTarget, .dialogue)

        // 5. DocumentTitleButton (P1-2 + P2 non-flipped Y anchor)
        let titleButton = DocumentTitleButton(frame: NSRect(x: 0, y: 0, width: 160, height: 28))
        titleButton.title = "Skenari"
        win.contentView?.addSubview(titleButton)
        XCTAssertTrue(titleButton.acceptsFirstResponder)
        XCTAssertTrue(titleButton.isAccessibilityElement())
        XCTAssertEqual(titleButton.accessibilityRole(), .button)
        XCTAssertEqual(titleButton.accessibilityLabel(), "Skenari")
        XCTAssertFalse(titleButton.isFlipped)
        XCTAssertEqual(DocumentTitleButton.menuPopUpAnchor, NSPoint(x: 0, y: -4))
    }

    // MARK: - P1-3: Native A4 Print Operation Configuration

    func testP1_3_A4PrintOperationUsesExactA4PaperSize() throws {
        _ = NSApplication.shared

        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("1564-print-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        var doc = StudioDocument()
        doc.titlePage = TitlePage(title: "Print Test", author: "Author")
        doc.episodes[0].acts[0].scenes[0].elements = [
            ScriptElement(type: .sceneHeading, runs: [TextRun(text: "INT. STUDIO - DAY")]),
            ScriptElement(type: .action, runs: [TextRun(text: "A clean A4 page ready for printing.")])
        ]

        let ws = Workspace(unsavedDocument: doc, suggestedName: "Print Test", hasUnsavedChanges: false, recoveryDirectory: dir)
        defer { ws.window?.close() }

        var cache = PaginationCache()
        let paginated = cache.update(PaginationParagraph.episode(doc.episodes[0]))
        let pdfData = try ScreenplayPDF.data(paginated, titlePage: doc.titlePage, language: .en)
        let pdfDoc = try XCTUnwrap(PDFDocument(data: pdfData))
        let pageBox = try XCTUnwrap(pdfDoc.page(at: 0)).bounds(for: .mediaBox)
        XCTAssertEqual(pageBox.width, 595.276, accuracy: 0.001)
        XCTAssertEqual(pageBox.height, 841.890, accuracy: 0.001)

        let op = try XCTUnwrap(ws.makePrintOperation(from: pdfData, jobTitle: "Print Test"))

        XCTAssertEqual(op.jobTitle, "Print Test")
        // macOS CorePrinting rounds ISO A4 PMPageFormat paperSize to integer points (595 × 842).
        XCTAssertEqual(op.printInfo.paperSize.width, A4Geometry.width, accuracy: 0.5)
        XCTAssertEqual(op.printInfo.paperSize.height, A4Geometry.height, accuracy: 0.5)
        XCTAssertEqual(op.printInfo.orientation, .portrait)
        XCTAssertEqual(AppStrings.menuPrint(.en), "Print…")
        XCTAssertEqual(AppStrings.menuPrint(.sq), "Printo…")
    }

    // MARK: - P1-4: Welcome Hub Live SQ|EN Switching Preserves Exact Frame Size

    func testP1_4_WelcomeHubLanguageSwitchingDoesNotGrowWindowVertically() throws {
        _ = NSApplication.shared

        let previousLanguage = AppLanguage.current
        defer { AppLanguage.current = previousLanguage }

        AppLanguage.current = .sq
        let hub = NewProjectSheet()
        hub.showWelcomeHub { _ in }
        defer { hub.close() }

        let initialSize = try XCTUnwrap(hub.window?.frame.size)
        XCTAssertGreaterThan(initialSize.height, 500)

        for nextLang in [AppLanguage.en, .sq, .en, .sq] {
            AppLanguage.current = nextLang
            let currentSize = try XCTUnwrap(hub.window?.frame.size)
            XCTAssertEqual(currentSize.width, initialSize.width, accuracy: 0.5)
            XCTAssertEqual(currentSize.height, initialSize.height, accuracy: 0.5)
        }
    }

    // MARK: - P1-5 & P2: Localized Cover PDF, FDX/Fountain Errors & Warnings, and Albanian Typo Fixes

    func testP1_5_LocalizedTitlePagePDFInterchangeAndP2Typos() throws {
        let previousLanguage = AppLanguage.current
        defer { AppLanguage.current = previousLanguage }

        // 1. Based-on prefix localization & deduplication
        XCTAssertEqual(TitlePagePrint.formatBasedOn("Romani", language: .sq), "Bazuar në Romani")
        XCTAssertEqual(TitlePagePrint.formatBasedOn("Bazuar në Romani", language: .sq), "Bazuar në Romani")
        XCTAssertEqual(TitlePagePrint.formatBasedOn("The Novel", language: .en), "Based on The Novel")
        XCTAssertEqual(TitlePagePrint.formatBasedOn("Based on The Novel", language: .en), "Based on The Novel")
        XCTAssertEqual(TitlePagePrint.formatBasedOn("based on the novel", language: .en), "based on the novel")

        // 2. English PDF cover uses "Based on " & "Written by" with zero prefix duplication
        var doc = StudioDocument()
        doc.titlePage = TitlePage(title: "The Key", basedOn: "The Old Story", author: "Jane Doe")
        doc.episodes[0].acts[0].scenes[0].elements = [
            ScriptElement(type: .sceneHeading, runs: [TextRun(text: "INT. OFFICE - DAY")])
        ]
        var cache = PaginationCache()
        let paginated = cache.update(PaginationParagraph.episode(doc.episodes[0]))

        let enPDFData = try ScreenplayPDF.data(paginated, titlePage: doc.titlePage, language: .en)
        let enPDF = try XCTUnwrap(PDFDocument(data: enPDFData))
        let enCover = try XCTUnwrap(enPDF.page(at: 0)?.string)
        XCTAssertTrue(enCover.contains("Based on The Old Story"))
        XCTAssertTrue(enCover.contains("Written by"))
        XCTAssertFalse(enCover.contains("Bazuar në"))
        XCTAssertFalse(enCover.contains("Shkruar nga"))

        doc.titlePage.basedOn = "Based on The Old Story"
        let enDedupPDFData = try ScreenplayPDF.data(paginated, titlePage: doc.titlePage, language: .en)
        let enDedupCover = try XCTUnwrap(PDFDocument(data: enDedupPDFData)?.page(at: 0)?.string)
        XCTAssertTrue(enDedupCover.contains("Based on The Old Story"))
        XCTAssertFalse(enDedupCover.contains("Based on Based on"))

        // 3. FDX export title page + localized FDX/Fountain errors and warnings
        let enFDXData = try FDXExporter.export(doc, language: .en)
        let enFDXString = try XCTUnwrap(String(data: enFDXData, encoding: .utf8))
        XCTAssertTrue(enFDXString.contains("Written by"))
        XCTAssertTrue(enFDXString.contains("Based on The Old Story"))
        XCTAssertFalse(enFDXString.contains("Shkruar nga"))

        AppLanguage.current = .en
        XCTAssertEqual(FDXError.missingContent.errorDescription, "The FDX document is missing the <Content> element.")
        XCTAssertEqual(FountainError.emptyDocument.errorDescription, "The Fountain file is empty.")

        let fdxWithWarnings = Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <FinalDraft><Content>
          <Paragraph Type="Shot"><Text>CLOSE UP</Text></Paragraph>
          <Paragraph><DualDialogue><Paragraph Type="Dialogue"><Text>Hi</Text></Paragraph></DualDialogue></Paragraph>
        </Content></FinalDraft>
        """.utf8)
        let fdxImportEN = try FDXImporter.importWithReport(fdxWithWarnings, language: .en)
        XCTAssertTrue(fdxImportEN.report.warnings.contains("FDX element 'Shot' was mapped to Action."))
        XCTAssertTrue(fdxImportEN.report.warnings.contains("DualDialogue was converted into sequential paragraphs."))

        let messyFountain = Data("Action [[unclosed note\n/* unclosed boneyard".utf8)
        let fountainImportEN = try FountainImporter.importWithReport(messyFountain, language: .en)
        XCTAssertTrue(fountainImportEN.report.warnings.contains("Unclosed [[ note was preserved as plain text."))
        XCTAssertTrue(fountainImportEN.report.warnings.contains("Unclosed /* boneyard comment was ignored at the end of the document."))

        AppLanguage.current = .sq
        XCTAssertEqual(FDXError.missingContent.errorDescription, "Dokumentit FDX i mungon nyja <Content>.")
        XCTAssertEqual(FountainError.emptyDocument.errorDescription, "Skedari Fountain është bosh.")

        // 4. P2 Albanian typo fixes
        let scopeSQ = try XCTUnwrap(AppStrings.pdfExportScopeNotice(includePacket: true, includeStats: true, .sq))
        XCTAssertTrue(scopeSQ.contains("Statistikat e plota"))
        XCTAssertFalse(scopeSQ.contains("Statistikat e plotë"))
        let privacySQ = AppStrings.aboutPrivacyBody(.sq)
        XCTAssertTrue(privacySQ.contains("Të gjithë skenarët"))
        XCTAssertFalse(privacySQ.contains("Të gjitha skenarët"))
    }
}
