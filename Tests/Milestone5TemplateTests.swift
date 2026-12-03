import AppKit
import CoreText
import PDFKit
import XCTest
@testable import Studio

@MainActor
final class Milestone5TemplateTests: XCTestCase {

    // MARK: - 1. Built-In Stage Play Modern & Traditional Metrics, Typography & Bilingual Names

    func testBuiltInTemplatesStagePlayMetricsTypographyAndTheatreLabels() throws {
        _ = NSApplication.shared

        XCTAssertEqual(DocumentTemplate.builtIn.count, 10)
        XCTAssertEqual(Array(DocumentTemplate.builtIn.prefix(4)).map(\.kind), [
            .screenplay, .tvSeries, .stagePlayModern, .stagePlayTraditional
        ])
        XCTAssertFalse(DocumentTemplate.screenplay.isMultiEpisode)
        XCTAssertTrue(DocumentTemplate.tvSeries.isMultiEpisode)
        XCTAssertEqual(DocumentTemplate.stagePlayModern.layoutMode, .stagePlayModernA4)
        XCTAssertEqual(DocumentTemplate.stagePlayTraditional.layoutMode, .stagePlayTraditionalA4)

        // Default Stage Play font is Times New Roman (or Georgia/Times fallback if unavailable).
        let stageFont = TypographyFontCatalog.defaultStagePlayFontFamily
        XCTAssertTrue(["Times New Roman", "Georgia", "Times"].contains(stageFont))
        XCTAssertEqual(DocumentTemplate.stagePlayModern.typography.general.fontFamily, stageFont)
        XCTAssertEqual(DocumentTemplate.stagePlayTraditional.typography.general.fontFamily, stageFont)
        XCTAssertEqual(DocumentTemplate.stagePlayModern.typography.general.fontSize, 12)

        // Typography traits: Modern has italic stage direction & parenthetical; Traditional is upright; both bold scene headings.
        let modernTypo = DocumentTemplate.stagePlayModern.typography
        XCTAssertTrue(modernTypo.resolved(for: TypographyTarget.sceneHeading).isBold)
        XCTAssertEqual(modernTypo.resolved(for: TypographyTarget.sceneHeading).capitalization, .allCaps)
        XCTAssertTrue(modernTypo.resolved(for: TypographyTarget.action).isItalic)
        XCTAssertTrue(modernTypo.resolved(for: TypographyTarget.parenthetical).isItalic)
        XCTAssertFalse(modernTypo.resolved(for: TypographyTarget.dialogue).isItalic)
        XCTAssertEqual(modernTypo.resolved(for: TypographyTarget.character).capitalization, .allCaps)
        XCTAssertEqual(modernTypo.resolved(for: TypographyTarget.transition).capitalization, .allCaps)

        let tradTypo = DocumentTemplate.stagePlayTraditional.typography
        XCTAssertTrue(tradTypo.resolved(for: TypographyTarget.sceneHeading).isBold)
        XCTAssertFalse(tradTypo.resolved(for: TypographyTarget.action).isItalic)
        XCTAssertFalse(tradTypo.resolved(for: TypographyTarget.parenthetical).isItalic)

        // Exact A4 Stage Play geometry for both Modern and Traditional modes.
        for mode in [LayoutMode.stagePlayModernA4, LayoutMode.stagePlayTraditionalA4] {
            let heading = ElementMetrics.for(.sceneHeading, layoutMode: mode)
            XCTAssertEqual(heading.left, 108, accuracy: 0.01)
            XCTAssertEqual(heading.right, A4Geometry.right, accuracy: 0.01)
            XCTAssertEqual(heading.alignment, .center)
            XCTAssertEqual(heading.spaceBefore, 24, accuracy: 0.01)
            XCTAssertEqual(heading.spaceAfter, 12, accuracy: 0.01)

            let character = ElementMetrics.for(.character, layoutMode: mode)
            XCTAssertEqual(character.left, 108, accuracy: 0.01)
            XCTAssertEqual(character.right, A4Geometry.right, accuracy: 0.01)
            XCTAssertEqual(character.alignment, .center)
            XCTAssertEqual(character.spaceBefore, 14, accuracy: 0.01)
            XCTAssertEqual(character.spaceAfter, 0, accuracy: 0.01)

            let dialogue = ElementMetrics.for(.dialogue, layoutMode: mode)
            XCTAssertEqual(dialogue.left, 108, accuracy: 0.01)
            XCTAssertEqual(dialogue.right, A4Geometry.right, accuracy: 0.01)
            XCTAssertEqual(dialogue.alignment, .left)
            XCTAssertEqual(dialogue.spaceBefore, 0, accuracy: 0.01)
            XCTAssertEqual(dialogue.spaceAfter, 10, accuracy: 0.01)

            let stageDir = ElementMetrics.for(.action, layoutMode: mode)
            XCTAssertEqual(stageDir.left, 216, accuracy: 0.01)
            XCTAssertEqual(stageDir.right, A4Geometry.right, accuracy: 0.01)
            XCTAssertEqual(stageDir.alignment, .left)
            XCTAssertEqual(stageDir.spaceBefore, 10, accuracy: 0.01)
            XCTAssertEqual(stageDir.spaceAfter, 10, accuracy: 0.01)

            let paren = ElementMetrics.for(.parenthetical, layoutMode: mode)
            XCTAssertEqual(paren.left, 180, accuracy: 0.01)
            XCTAssertEqual(paren.right, 460, accuracy: 0.01)
            XCTAssertEqual(paren.alignment, .left)
            XCTAssertEqual(paren.spaceBefore, 0, accuracy: 0.01)
            XCTAssertEqual(paren.spaceAfter, 0, accuracy: 0.01)

            let curtain = ElementMetrics.for(.transition, layoutMode: mode)
            XCTAssertEqual(curtain.left, 108, accuracy: 0.01)
            XCTAssertEqual(curtain.right, A4Geometry.right, accuracy: 0.01)
            XCTAssertEqual(curtain.alignment, .center)
            XCTAssertEqual(curtain.spaceBefore, 18, accuracy: 0.01)
            XCTAssertEqual(curtain.spaceAfter, 12, accuracy: 0.01)
        }

        // Verify TextSystemAdapter applies centered paragraph styles, indents, and spacing for Stage Play Modern.
        var playDoc = StudioDocument()
        playDoc.applyTemplate(.stagePlayModern)
        playDoc.episodes[0].acts[0].scenes[0].elements = [
            ScriptElement(type: .sceneHeading, runs: [TextRun(text: "AKTI I — SKENA 1")]),
            ScriptElement(type: .action, runs: [TextRun(text: "Drita hapet ngadalë mbi skenë.")]),
            ScriptElement(type: .character, runs: [TextRun(text: "HAMLETI")]),
            ScriptElement(type: .parenthetical, runs: [TextRun(text: "(qetësisht)")]),
            ScriptElement(type: .dialogue, runs: [TextRun(text: "Të jesh, a të mos jesh, kjo është çështja.")]),
            ScriptElement(type: .transition, runs: [TextRun(text: "PERDE")])
        ]
        let view = ScreenplayTextView(document: playDoc)
        let adapter = view.adapter

        let charAttrs = adapter.attributes(playDoc.episodes[0].acts[0].scenes[0].elements[2])
        let charPara = try XCTUnwrap(charAttrs[.paragraphStyle] as? NSParagraphStyle)
        XCTAssertEqual(charPara.alignment, .center)
        XCTAssertEqual(charPara.firstLineHeadIndent, 108 - A4Geometry.containerInset, accuracy: 0.01)
        XCTAssertEqual(charPara.paragraphSpacingBefore, 14, accuracy: 0.01)

        let dirAttrs = adapter.attributes(playDoc.episodes[0].acts[0].scenes[0].elements[1])
        let dirPara = try XCTUnwrap(dirAttrs[.paragraphStyle] as? NSParagraphStyle)
        XCTAssertEqual(dirPara.firstLineHeadIndent, 216 - A4Geometry.containerInset, accuracy: 0.01)
        XCTAssertEqual(dirPara.paragraphSpacingBefore, 10, accuracy: 0.01)
        XCTAssertEqual(dirPara.paragraphSpacing, 10, accuracy: 0.01)
        let dirFont = try XCTUnwrap(dirAttrs[.font] as? NSFont)
        XCTAssertTrue(CTFontGetSymbolicTraits(dirFont as CTFont).contains(.italicTrait))

        let dlgAttrs = adapter.attributes(playDoc.episodes[0].acts[0].scenes[0].elements[4])
        let dlgPara = try XCTUnwrap(dlgAttrs[.paragraphStyle] as? NSParagraphStyle)
        XCTAssertEqual(dlgPara.firstLineHeadIndent, 108 - A4Geometry.containerInset, accuracy: 0.01)
        XCTAssertEqual(dlgPara.tailIndent, 0, accuracy: 0.01)
        XCTAssertEqual(dlgPara.paragraphSpacing, 10, accuracy: 0.01)

        // Bilingual theatre-friendly element labels (SQ & EN)
        XCTAssertEqual(AppStrings.formatElements(.sq, layoutMode: .stagePlayModernA4), [
            "Akt / Skenë", "Didaskali", "Personazh", "Sqarim", "Dialog", "Perde / Mbyllje"
        ])
        XCTAssertEqual(AppStrings.formatElements(.en, layoutMode: .stagePlayTraditionalA4), [
            "Act / Scene", "Stage Direction", "Character", "Parenthetical", "Dialogue", "Curtain / End"
        ])
        XCTAssertEqual(AppStrings.formatElements(.en, layoutMode: .screenplayA4), [
            "Scene Heading", "Action", "Character", "Parenthetical", "Dialogue", "Transition"
        ])
    }

    // MARK: - 2. Screenplay vs Stage Play Pagination & A4 PDF Generation

    func testScreenplayVsStagePlayPaginationAndCenteredPDFRendering() throws {
        _ = NSApplication.shared

        var doc = StudioDocument()
        doc.titlePage = TitlePage(title: "TRAGJEDIA E ÇELËSIT", author: "Autori Test")
        doc.episodes[0].acts[0].scenes[0].elements = [
            ScriptElement(type: .sceneHeading, runs: [TextRun(text: "ACT I — SCENE 1")]),
            ScriptElement(type: .action, runs: [TextRun(text: "A quiet stone room in Shkodra. Moonlight falls through the arched window.")]),
            ScriptElement(type: .character, runs: [TextRun(text: "ARTA")]),
            ScriptElement(type: .parenthetical, runs: [TextRun(text: "(softly)")]),
            ScriptElement(type: .dialogue, runs: [TextRun(text: "Nuk është vonë për të filluar nga e para, nëse zemra e di rrugën.")]),
            ScriptElement(type: .transition, runs: [TextRun(text: "BLACKOUT")])
        ]

        let source = PaginationParagraph.episode(doc.episodes[0])

        var screenplayCache = PaginationCache()
        let screenplayResult = screenplayCache.update(source, profile: .a4Standard, layoutMode: .screenplayA4)

        var stageCache = PaginationCache()
        let stageResult = stageCache.update(source, profile: .stagePlayModern, layoutMode: .stagePlayModernA4)

        let spLines = try XCTUnwrap(screenplayResult.pages.first?.lines)
        let stLines = try XCTUnwrap(stageResult.pages.first?.lines)

        // Screenplay heading is left-aligned at 108; Stage Play heading is centered strictly inside (108..523.276).
        let spHeading = try XCTUnwrap(spLines.first(where: { $0.elementType == .sceneHeading }))
        let stHeading = try XCTUnwrap(stLines.first(where: { $0.elementType == .sceneHeading }))
        XCTAssertEqual(spHeading.x, 108, accuracy: 0.1)
        XCTAssertEqual(spHeading.alignment, .left)
        XCTAssertEqual(stHeading.alignment, .center)
        XCTAssertGreaterThan(stHeading.x, 150)
        XCTAssertLessThan(stHeading.x, 350)

        // Stage Play Character & Transition are centered; Dialogue starts full-width at 108pt; Stage Direction indents at 216pt.
        let stChar = try XCTUnwrap(stLines.first(where: { $0.elementType == .character }))
        XCTAssertEqual(stChar.alignment, .center)
        XCTAssertGreaterThan(stChar.x, 220)

        let spChar = try XCTUnwrap(spLines.first(where: { $0.elementType == .character }))
        XCTAssertEqual(spChar.x, 256, accuracy: 0.1)
        XCTAssertEqual(spChar.alignment, .left)

        let stDialogue = try XCTUnwrap(stLines.first(where: { $0.elementType == .dialogue }))
        let spDialogue = try XCTUnwrap(spLines.first(where: { $0.elementType == .dialogue }))
        XCTAssertEqual(stDialogue.x, 108, accuracy: 0.1)
        XCTAssertEqual(spDialogue.x, 180, accuracy: 0.1)

        let stDirection = try XCTUnwrap(stLines.first(where: { $0.elementType == .action }))
        let spAction = try XCTUnwrap(spLines.first(where: { $0.elementType == .action }))
        XCTAssertEqual(stDirection.x, 216, accuracy: 0.1)
        XCTAssertEqual(spAction.x, 108, accuracy: 0.1)

        let stCurtain = try XCTUnwrap(stLines.first(where: { $0.elementType == .transition }))
        XCTAssertEqual(stCurtain.alignment, .center)
        XCTAssertGreaterThan(stCurtain.x, 180)
        XCTAssertLessThan(stCurtain.x, 380)

        // PaginationCache invalidates cleanly when layoutMode switches on the same cache instance.
        let switchedResult = screenplayCache.update(source, profile: .stagePlayModern, layoutMode: .stagePlayModernA4)
        XCTAssertEqual(switchedResult, stageResult)

        // Export both Screenplay and Stage Play PDFs and verify valid non-empty A4 PDFs with expected text.
        let spPDFData = try ScreenplayPDF.data(screenplayResult, titlePage: doc.titlePage, profile: .a4Standard)
        let stPDFData = try ScreenplayPDF.data(stageResult, titlePage: doc.titlePage, profile: .stagePlayModern)
        XCTAssertGreaterThan(spPDFData.count, 500)
        XCTAssertGreaterThan(stPDFData.count, 500)

        let spPDF = try XCTUnwrap(PDFDocument(data: spPDFData))
        let stPDF = try XCTUnwrap(PDFDocument(data: stPDFData))
        XCTAssertEqual(spPDF.pageCount, screenplayResult.pages.count + 1)
        XCTAssertEqual(stPDF.pageCount, stageResult.pages.count + 1)

        for pdf in [spPDF, stPDF] {
            for i in 0..<pdf.pageCount {
                let box = try XCTUnwrap(pdf.page(at: i)).bounds(for: .mediaBox)
                XCTAssertEqual(box.width, 595.276, accuracy: 0.01)
                XCTAssertEqual(box.height, 841.890, accuracy: 0.01)
            }
        }

        let stageScriptPageText = try XCTUnwrap(stPDF.page(at: 1)?.string)
        XCTAssertTrue(stageScriptPageText.contains("ACT I"))
        XCTAssertTrue(stageScriptPageText.contains("ARTA"))
        XCTAssertTrue(stageScriptPageText.contains("BLACKOUT"))
        XCTAssertTrue(stageScriptPageText.contains("Nuk është vonë"))
    }

    // MARK: - 3. TemplateStore Round-Trip & document.customData["template"] Persistence (schemaVersion == 1)

    func testTemplateStoreRoundTripAndDocumentTemplatePersistence() throws {
        _ = NSApplication.shared

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("1564-m5-templates-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = TemplateStore(directoryURL: tempDir, postNotifications: false)
        XCTAssertTrue(store.loadAll().isEmpty)

        // Legacy document with no customData["template"] defaults to .screenplay / .screenplayA4.
        let legacyDoc = StudioDocument()
        XCTAssertEqual(legacyDoc.schemaVersion, 1)
        XCTAssertNil(legacyDoc.customData["template"])
        XCTAssertEqual(legacyDoc.templateKind, .screenplay)
        XCTAssertEqual(legacyDoc.layoutMode, .screenplayA4)

        // Build a workspace with Stage Play Modern + custom typography + scene numbers, then Save as Template.
        var customTypo = TypographyProfile.stagePlayModern
        customTypo.update(.general, style: ResolvedTypographyStyle(
            fontFamily: "Georgia",
            fontSize: 13,
            isBold: false,
            isItalic: false,
            isUnderline: false,
            capitalization: .normal
        ))
        var stageDoc = StudioDocument()
        stageDoc.applyTemplate(.stagePlayModern)
        stageDoc.typographyProfile = customTypo
        stageDoc.sceneNumbering = SceneNumberingConfig(mode: .both, startNumber: 5)

        let ws = Workspace(unsavedDocument: stageDoc, suggestedName: "Drama Ime")
        defer { ws.window?.close() }

        let savedTemplate = try ws.saveCurrentAsTemplate(named: "Teatri Kombëtar A4", to: store)
        XCTAssertEqual(savedTemplate.kind, .custom)
        XCTAssertEqual(savedTemplate.name, "Teatri Kombëtar A4")
        XCTAssertEqual(savedTemplate.layoutMode, .stagePlayModernA4)
        XCTAssertEqual(savedTemplate.typography, customTypo)
        XCTAssertEqual(savedTemplate.sceneNumbers, SceneNumberingConfig(mode: .both, startNumber: 5))
        XCTAssertFalse(savedTemplate.isMultiEpisode)
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.fileURL(for: savedTemplate.id).path))

        // Load back from disk and verify exact round-trip.
        let loaded = store.loadAll()
        XCTAssertEqual(loaded, [savedTemplate])

        // Create a new document from the custom template via StudioDocumentController and verify .1564 persistence.
        let suiteName = "studio.1564.test.m5.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let controller = StudioDocumentController(
            recentStore: RecentDocumentsStore(defaults: defaults, postNotifications: false),
            templateStore: store
        )
        let projectURL = tempDir.appendingPathComponent("Shfaqja.1564")
        let createdWS = try controller.createNewDocument(
            template: savedTemplate,
            title: "Shfaqja",
            saveURL: projectURL,
            activateWindow: false
        )
        defer { createdWS.window?.close() }

        let persistedData = try Data(contentsOf: projectURL)
        let decoded = try StudioFileCodec.decode(persistedData)
        XCTAssertEqual(decoded.schemaVersion, 1)
        XCTAssertNotNil(decoded.customData["template"])
        XCTAssertEqual(decoded.templateKind, .custom)
        XCTAssertEqual(decoded.layoutMode, .stagePlayModernA4)
        XCTAssertEqual(decoded.formatProfile, .stagePlay)
        XCTAssertEqual(decoded.typographyProfile, customTypo)
        XCTAssertEqual(decoded.sceneNumbering, SceneNumberingConfig(mode: .both, startNumber: 5))
        XCTAssertEqual(decoded.documentTemplate.name, "Teatri Kombëtar A4")

        // Delete custom template and confirm clean removal.
        try store.delete(id: savedTemplate.id)
        XCTAssertTrue(store.loadAll().isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.fileURL(for: savedTemplate.id).path))
    }
}
