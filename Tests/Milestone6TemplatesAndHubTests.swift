import AppKit
import PDFKit
import XCTest
@testable import Studio

@MainActor
final class Milestone6TemplatesAndHubTests: XCTestCase {

    // MARK: - 1. All 10 Built-In Templates (Film/TV/Stage & Literary Works), Metrics, Indents & A4 PDFs

    func testAllTenBuiltInTemplatesMetricsIndentsLineHeightAndA4PDFs() throws {
        _ = NSApplication.shared

        XCTAssertEqual(DocumentTemplate.filmTVStage.count, 6)
        XCTAssertEqual(DocumentTemplate.literaryWorks.count, 4)
        XCTAssertEqual(DocumentTemplate.builtIn.count, 10)
        XCTAssertEqual(DocumentTemplate.filmTVStage.map(\.kind), [
            .screenplay, .tvSeries, .stagePlayModern, .stagePlayTraditional, .commercial, .documentary
        ])
        XCTAssertEqual(DocumentTemplate.literaryWorks.map(\.kind), [
            .novel, .shortStory, .poetry, .essay
        ])

        // Novel / Short Story: 1" A4 margins (72pt..523.276pt), 24pt first-line prose indent, 1.35x line height, centered chapters.
        let proseBody = ElementMetrics.for(.action, layoutMode: .proseA4)
        XCTAssertEqual(proseBody.left, 72, accuracy: 0.01)
        XCTAssertEqual(proseBody.right, A4Geometry.right, accuracy: 0.01)
        XCTAssertEqual(proseBody.firstLineHeadIndent, 24, accuracy: 0.01)
        XCTAssertEqual(proseBody.lineHeightMultiple, 1.35, accuracy: 0.001)
        let proseHeading = ElementMetrics.for(.sceneHeading, layoutMode: .proseA4)
        XCTAssertEqual(proseHeading.alignment, .center)
        XCTAssertEqual(proseHeading.firstLineHeadIndent, 0, accuracy: 0.01)
        XCTAssertTrue(DocumentTemplate.novel.isMultiEpisode)
        XCTAssertFalse(DocumentTemplate.shortStory.isMultiEpisode)

        // Poetry: generous margins (> 108pt left), stanza spacing, zero first-line indent.
        let poetryVerse = ElementMetrics.for(.action, layoutMode: .poetryA4)
        XCTAssertGreaterThan(poetryVerse.left, 108)
        XCTAssertEqual(poetryVerse.firstLineHeadIndent, 0, accuracy: 0.01)
        XCTAssertGreaterThan(poetryVerse.spaceAfter, 0)
        XCTAssertGreaterThan(poetryVerse.lineHeightMultiple, 1.2)

        // Essay: 1" margins, 11.5pt font, clean headings & indented blockquotes, zero first-line indent.
        XCTAssertEqual(DocumentTemplate.essay.typography.general.fontSize, 11.5, accuracy: 0.01)
        let essayBody = ElementMetrics.for(.action, layoutMode: .essayA4)
        XCTAssertEqual(essayBody.left, 72, accuracy: 0.01)
        XCTAssertEqual(essayBody.firstLineHeadIndent, 0, accuracy: 0.01)
        XCTAssertEqual(essayBody.lineHeightMultiple, 1.35, accuracy: 0.001)
        let essayQuote = ElementMetrics.for(.dialogue, layoutMode: .essayA4)
        XCTAssertGreaterThan(essayQuote.left, essayBody.left)

        // Commercial & Documentary element labels (bilingual SQ / EN).
        XCTAssertEqual(AppStrings.formatElements(.en, layoutMode: .commercialA4), [
            "Shot", "Visual", "Audio", "SFX / Music", "Copy", "Cut / Super"
        ])
        XCTAssertEqual(AppStrings.formatElements(.en, layoutMode: .documentaryA4), [
            "Sequence", "Footage", "Speaker", "Note", "Narration", "Transition"
        ])

        // Verify TextSystemAdapter applies firstLineHeadIndent & 1.35x lineHeight on Novel prose paragraphs,
        // and LineMeasurer indents line 0 by 24pt while wrapping line 1 back to 72pt.
        var novelDoc = StudioDocument()
        novelDoc.applyTemplate(.novel)
        novelDoc.episodes[0].title = ""
        novelDoc.episodes[0].acts[0].scenes[0].elements = [
            ScriptElement(type: .sceneHeading, runs: [TextRun(text: "Kapitulli i Parë")]),
            ScriptElement(type: .action, runs: [TextRun(text: String(repeating: "Një fjali e gjatë letrare shqipe me ë dhe ç për të provuar ndarjen në rreshta. ", count: 4))])
        ]
        let novelView = ScreenplayTextView(document: novelDoc)
        let bodyAttrs = novelView.adapter.attributes(novelDoc.episodes[0].acts[0].scenes[0].elements[1])
        let bodyPara = try XCTUnwrap(bodyAttrs[.paragraphStyle] as? NSParagraphStyle)
        XCTAssertEqual(bodyPara.headIndent, 0, accuracy: 0.01)
        XCTAssertEqual(bodyPara.firstLineHeadIndent, 24, accuracy: 0.01)
        let expectedProseLineHeight = ElementMetrics.lineHeight(
            for: novelDoc.typographyProfile.resolved(for: ElementType.action),
            lineHeightMultiple: 1.35
        )
        XCTAssertEqual(bodyPara.minimumLineHeight, expectedProseLineHeight, accuracy: 0.01)
        XCTAssertEqual(bodyPara.maximumLineHeight, expectedProseLineHeight, accuracy: 0.01)

        let measuredProse = LineMeasurer.measure(
            PaginationParagraph(novelDoc.episodes[0].acts[0].scenes[0].elements[1], scene: novelDoc.episodes[0].acts[0].scenes[0].id),
            profile: novelDoc.typographyProfile,
            layoutMode: .proseA4
        )
        XCTAssertGreaterThanOrEqual(measuredProse.lineFragments.count, 2)
        XCTAssertEqual(measuredProse.lineFragments[0].x, 96, accuracy: 0.1) // 72 + 24 first-line indent
        XCTAssertEqual(measuredProse.lineFragments[1].x, 72, accuracy: 0.1) // wraps back to 1" margin
        XCTAssertEqual(measuredProse.lineHeight, expectedProseLineHeight, accuracy: 0.01)

        // Literary Navigator shows Chapter / Kapitulli default labels instead of Episode / Episodi.
        let sqTree = Navigator.buildTree(document: novelDoc, rootTitle: "Romani", language: .sq)
        let enTree = Navigator.buildTree(document: novelDoc, rootTitle: "Novel", language: .en)
        XCTAssertEqual(sqTree.children.first?.label, "Kapitulli 1")
        XCTAssertEqual(enTree.children.first?.label, "Chapter 1")

        // Verify Return stays on body paragraph (.action) in literary modes.
        XCTAssertEqual(ElementTransitionTable.afterReturn(for: .action, layoutMode: .proseA4), .action)
        XCTAssertEqual(ElementTransitionTable.afterReturn(for: .sceneHeading, layoutMode: .proseA4), .action)
        XCTAssertEqual(ElementTransitionTable.afterReturn(for: .dialogue, layoutMode: .essayA4), .action)
        XCTAssertEqual(ElementTransitionTable.afterReturn(for: .character, layoutMode: .poetryA4), .action)

        // Every one of the 10 built-in templates persists with schemaVersion == 1 and generates a valid A4 PDF.
        for template in DocumentTemplate.builtIn {
            var doc = StudioDocument()
            doc.applyTemplate(template)
            doc.titlePage = TitlePage(title: template.name, author: "Autori Test")
            doc.episodes[0].acts[0].scenes[0].elements = [
                ScriptElement(type: .sceneHeading, runs: [TextRun(text: "Heading — \(template.name)")]),
                ScriptElement(type: .action, runs: [TextRun(text: "Teksti shembull me ë dhe ç për shabllonin \(template.name).")])
            ]

            let encoded = try StudioFileCodec.encode(doc)
            let decoded = try StudioFileCodec.decode(encoded)
            XCTAssertEqual(decoded.schemaVersion, 1)
            XCTAssertEqual(decoded.templateKind, template.kind)
            XCTAssertEqual(decoded.layoutMode, template.layoutMode)

            var cache = PaginationCache()
            let result = cache.update(
                PaginationParagraph.episode(decoded.episodes[0]),
                profile: decoded.typographyProfile,
                layoutMode: decoded.layoutMode
            )
            let pdfData = try ScreenplayPDF.data(result, titlePage: decoded.titlePage, profile: decoded.typographyProfile)
            let pdf = try XCTUnwrap(PDFDocument(data: pdfData))
            XCTAssertGreaterThanOrEqual(pdf.pageCount, 2)
            for pageIdx in 0..<pdf.pageCount {
                let box = try XCTUnwrap(pdf.page(at: pageIdx)).bounds(for: .mediaBox)
                XCTAssertEqual(box.width, 595.276, accuracy: 0.01)
                XCTAssertEqual(box.height, 841.890, accuracy: 0.01)
            }
        }
    }

    // MARK: - 2. Literary Mode Disables Screenplay SmartType While Screenplay Keeps It Active

    func testLiteraryModeDisablesScreenplaySmartTypeWhileScreenplayKeepsItActive() {
        func makeDoc(template: DocumentTemplate) -> (StudioDocument, TextStorageProjection) {
            var doc = StudioDocument()
            doc.applyTemplate(template)
            doc.episodes[0].acts[0].scenes[0].elements = [
                ScriptElement(type: .sceneHeading, runs: [TextRun(text: "IN")]),
                ScriptElement(type: .character, runs: [TextRun(text: "ARTA (V")]),
                ScriptElement(type: .transition, runs: [TextRun(text: "CUT")])
            ]
            return (doc, TextStorageProjection(doc))
        }

        // Screenplay keeps INT./EXT., (V.O.), and CUT TO: active.
        let (spDoc, spProj) = makeDoc(template: .screenplay)
        let spIntro = SmartTypeEngine.suggest(spDoc, row: spProj.rows[0], prefix: "IN")
        XCTAssertEqual(spIntro?.choices.first, "INT.")
        let spExt = SmartTypeEngine.suggest(spDoc, row: spProj.rows[1], prefix: "ARTA (V")
        XCTAssertEqual(spExt?.choices.first, "(V.O.)")
        let spTrans = SmartTypeEngine.suggest(spDoc, row: spProj.rows[2], prefix: "CUT")
        XCTAssertEqual(spTrans?.choices.first, "CUT TO:")

        // Novel, Short Story, Poetry, and Essay all suppress screenplay SmartType completely.
        for literaryTemplate in [DocumentTemplate.novel, .shortStory, .poetry, .essay] {
            let (litDoc, litProj) = makeDoc(template: literaryTemplate)
            XCTAssertNil(SmartTypeEngine.suggest(litDoc, row: litProj.rows[0], prefix: "IN"),
                         "Expected no INT./EXT. suggestion for \(literaryTemplate.kind)")
            XCTAssertNil(SmartTypeEngine.suggest(litDoc, row: litProj.rows[1], prefix: "ARTA (V"),
                         "Expected no (V.O.) suggestion for \(literaryTemplate.kind)")
            XCTAssertNil(SmartTypeEngine.suggest(litDoc, row: litProj.rows[2], prefix: "CUT"),
                         "Expected no CUT TO: suggestion for \(literaryTemplate.kind)")
        }
    }

    // MARK: - 3. Template Card Hit-Testing Returns Card When Clicking Directly Over Child Labels

    func testTemplateCardHitTestReturnsCardOverChildLabels() {
        _ = NSApplication.shared

        let container = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 140))
        let card = TemplateOptionCard(template: .novel, lang: .en)
        card.frame = NSRect(x: 20, y: 20, width: 260, height: 78)
        container.addSubview(card)
        container.layoutSubtreeIfNeeded()

        // Labels must never be selectable or editable (no I-beam cursor or click interception).
        XCTAssertFalse(card.titleLabel.isSelectable)
        XCTAssertFalse(card.titleLabel.isEditable)
        XCTAssertFalse(card.subtitleLabel.isSelectable)
        XCTAssertFalse(card.subtitleLabel.isEditable)

        // Convert child label midpoints into container (superview) coordinates and verify hitTest returns the card itself.
        let titleMidInContainer = card.convert(NSPoint(x: card.titleLabel.frame.midX, y: card.titleLabel.frame.midY), to: container)
        let subtitleMidInContainer = card.convert(NSPoint(x: card.subtitleLabel.frame.midX, y: card.subtitleLabel.frame.midY), to: container)
        let cornerInContainer = NSPoint(x: card.frame.minX + 4, y: card.frame.minY + 4)
        let outsideInContainer = NSPoint(x: 2, y: 2)

        XCTAssertTrue(card.hitTest(titleMidInContainer) === card)
        XCTAssertTrue(card.hitTest(subtitleMidInContainer) === card)
        XCTAssertTrue(card.hitTest(cornerInContainer) === card)
        XCTAssertNil(card.hitTest(outsideInContainer))
    }

    // MARK: - 4. Customize Your Own Round-Trip via TemplateStore

    func testCustomizeYourOwnRoundTripViaTemplateStore() throws {
        _ = NSApplication.shared

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("1564-m6-custom-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = TemplateStore(directoryURL: tempDir, postNotifications: false)
        let customNovel = DocumentTemplate.makeCustom(
            name: "Romani Im A4",
            baseLayout: .proseA4,
            fontFamily: "Georgia",
            isMultiUnit: true
        )
        XCTAssertEqual(customNovel.kind, .custom)
        XCTAssertEqual(customNovel.layoutMode, .proseA4)
        XCTAssertEqual(customNovel.typography.general.fontFamily, "Georgia")
        XCTAssertTrue(customNovel.isMultiEpisode)

        try store.save(customNovel)
        let loaded = store.loadAll()
        XCTAssertEqual(loaded, [customNovel])

        // Create a document from the custom template and verify .1564 persistence and literary chapter setup.
        let suiteName = "studio.1564.test.m6.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let controller = StudioDocumentController(
            recentStore: RecentDocumentsStore(defaults: defaults, postNotifications: false),
            templateStore: store
        )
        let fileURL = tempDir.appendingPathComponent("Romani.1564")
        let ws = try controller.createNewDocument(
            template: customNovel,
            title: "Romani Im",
            saveURL: fileURL,
            activateWindow: false
        )
        defer { ws.window?.close() }

        let decoded = try StudioFileCodec.decode(Data(contentsOf: fileURL))
        XCTAssertEqual(decoded.schemaVersion, 1)
        XCTAssertEqual(decoded.templateKind, .custom)
        XCTAssertEqual(decoded.layoutMode, .proseA4)
        XCTAssertEqual(decoded.typographyProfile.general.fontFamily, "Georgia")
        XCTAssertTrue(Navigator.isSeries(decoded))
        XCTAssertTrue(decoded.episodes[0].title == "Kapitulli 1" || decoded.episodes[0].title == "Chapter 1")

        try store.delete(id: customNovel.id)
        XCTAssertTrue(store.loadAll().isEmpty)
    }
}
