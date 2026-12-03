import AppKit
import PDFKit
import XCTest
@testable import Studio

@MainActor
final class Milestone4bTests: XCTestCase {

    // MARK: - 1. Find & Replace and Replace All

    func testFindReplaceAndReplaceAllWithAlbanianCaseSensitivityAndSingleUndo() throws {
        _ = NSApplication.shared

        let metaElement = ScriptElement(
            type: .action,
            runs: [
                TextRun(text: "Çelësi i "),
                TextRun(text: "çelësit", attributes: ["bold": .bool(true)]),
                TextRun(text: " ndriçon në ëndërr.")
            ],
            attributes: ["note": .string("keep")],
            sourceMetadata: ["fdx": .object(["id": .string("p-42")])]
        )
        let originalActionID = metaElement.id

        var doc = StudioDocument()
        doc.episodes[0].acts[0].scenes[0].elements = [
            ScriptElement(type: .sceneHeading, runs: [TextRun(text: "INT. SHTËPIA E ÇELËSIT - NATË")]),
            metaElement,
            ScriptElement(type: .character, runs: [TextRun(text: "ÇELËSI")]),
            ScriptElement(type: .dialogue, runs: [TextRun(text: "A e gjete çelësin, Çelës?")])
        ]

        let view = ScreenplayTextView(document: doc)
        let adapter = view.adapter
        let originalDocument = adapter.document
        let originalString = view.string

        // Case-insensitive search with NFD decomposed query matches NFC Albanian ë/ç across cases.
        let nfdQuery = "c\u{0327}ele\u{0308}s" // "çelës" in NFD
        let ciMatches = adapter.findMatches(query: nfdQuery, caseSensitive: false)
        // Matches: "ÇELËS" (heading), "Çelës" (action 1), "çelës" (action 2), "ÇELËS" (char), "çelës" (dialogue 1), "Çelës" (dialogue 2) = 6
        XCTAssertEqual(ciMatches.count, 6)

        // Case-sensitive search only matches lowercase "çelës" (action 2 + dialogue 1 = 2).
        let csMatches = adapter.findMatches(query: nfdQuery, caseSensitive: true)
        XCTAssertEqual(csMatches.count, 2)

        // FindReplaceBar navigation & single replace
        let bar = FindReplaceBar(frame: NSRect(x: 0, y: 0, width: 640, height: 72))
        bar.editor = view
        bar.setCaseSensitive(true)
        bar.query = "çelës"
        XCTAssertEqual(bar.matches.count, 2)
        XCTAssertEqual(bar.activeMatchIndex, 0)
        bar.findNextAction()
        XCTAssertEqual(bar.activeMatchIndex, 1)
        bar.findPreviousAction()
        XCTAssertEqual(bar.activeMatchIndex, 0)

        bar.replacementText = "kyç"
        bar.replaceCurrentAction()
        XCTAssertEqual(bar.matches.count, 1)

        // Verify bold run attribute and element metadata survived single Replace.
        let actionAfterSingle = adapter.document.episodes[0].acts[0].scenes[0].elements[1]
        XCTAssertEqual(actionAfterSingle.id, originalActionID)
        XCTAssertEqual(actionAfterSingle.type, .action)
        XCTAssertEqual(actionAfterSingle.attributes["note"], .string("keep"))
        XCTAssertEqual(actionAfterSingle.sourceMetadata?["fdx"], .object(["id": .string("p-42")]))
        XCTAssertTrue(actionAfterSingle.text.contains("kyçit"))
        XCTAssertTrue(actionAfterSingle.runs.contains(where: { $0.text.contains("kyçit") && $0.isBold }))

        // Undo single replace restores exact original state.
        adapter.history.undo()
        XCTAssertEqual(view.string, originalString)
        XCTAssertEqual(adapter.document, originalDocument)

        // Replace All (case-insensitive) across all 6 occurrences in ONE single undoable step.
        let replacedCount = adapter.replaceAll(query: nfdQuery, with: "dritë", caseSensitive: false)
        XCTAssertEqual(replacedCount, 6)

        // Verify element-specific casing & metadata preservation + zero model/storage desync.
        let updatedElements = adapter.document.episodes[0].acts[0].scenes[0].elements
        XCTAssertEqual(updatedElements[0].type, .sceneHeading)
        XCTAssertEqual(updatedElements[0].text, "INT. SHTËPIA E DRITËIT - NATË")
        XCTAssertEqual(updatedElements[1].id, originalActionID)
        XCTAssertEqual(updatedElements[1].type, .action)
        XCTAssertEqual(updatedElements[1].attributes["note"], .string("keep"))
        XCTAssertEqual(updatedElements[1].sourceMetadata?["fdx"], .object(["id": .string("p-42")]))
        XCTAssertTrue(updatedElements[1].runs.contains(where: { $0.text.contains("dritëit") && $0.isBold }))
        XCTAssertEqual(updatedElements[2].type, .character)
        XCTAssertEqual(updatedElements[2].text, "DRITËI")
        XCTAssertEqual(updatedElements[3].type, .dialogue)
        XCTAssertEqual(updatedElements[3].text, "A e gjete dritëin, dritë?")

        // Projection & NSTextStorage exact sync check
        let projectedText = adapter.projection.rows.map { adapter.document[$0].text }.joined(separator: "\n")
        XCTAssertEqual(view.string, projectedText)
        XCTAssertEqual(adapter.projection.rows.count, updatedElements.count)

        // Single undo reverts ALL 6 replacements at once.
        XCTAssertTrue(adapter.history.canUndo)
        adapter.history.undo()
        XCTAssertEqual(view.string, originalString)
        XCTAssertEqual(adapter.document, originalDocument)
        XCTAssertEqual(adapter.projection.rows.map { adapter.document[$0].text }.joined(separator: "\n"), originalString)

        // Single redo re-applies ALL 6 replacements.
        XCTAssertTrue(adapter.history.canRedo)
        adapter.history.redo()
        XCTAssertEqual(adapter.document.episodes[0].acts[0].scenes[0].elements[2].text, "DRITËI")
        XCTAssertEqual(view.string, adapter.projection.rows.map { adapter.document[$0].text }.joined(separator: "\n"))
    }

    // MARK: - 2. Scene Numbers (Off / Left / Both, Start Number, PDF, FDX)

    func testSceneNumbersModesPDFAndFDXRoundTrip() throws {
        _ = NSApplication.shared

        var doc = StudioDocument()
        doc.episodes[0].acts[0].scenes[0].elements = [
            ScriptElement(type: .sceneHeading, runs: [TextRun(text: "INT. KAFENEJA E TIRANËS - DITË")]),
            ScriptElement(type: .action, runs: [TextRun(text: "Arta hap dritaren.")]),
            ScriptElement(type: .sceneHeading, runs: [TextRun(text: "EXT. BULEVARDI - NATË")]),
            ScriptElement(type: .action, runs: [TextRun(text: "Shiu bie mbi kalldrëm.")]),
            ScriptElement(type: .sceneHeading, runs: [TextRun(text: "INT. SHTËPIA E ÇELËSIT - AGIM")])
        ]

        // Default is off
        XCTAssertEqual(doc.sceneNumbering, .default)
        XCTAssertNil(doc.customData["sceneNumbers"])
        XCTAssertTrue(SceneNumbering.resolveNumbers(in: doc.episodes[0], config: doc.sceneNumbering).isEmpty)

        // Configure .both starting at 10 and verify JSON persistence with schemaVersion == 1.
        doc.sceneNumbering = SceneNumberingConfig(mode: .both, startNumber: 10)
        XCTAssertEqual(doc.schemaVersion, 1)
        let encoded = try StudioFileCodec.encode(doc)
        let decoded = try StudioFileCodec.decode(encoded)
        XCTAssertEqual(decoded.schemaVersion, 1)
        XCTAssertEqual(decoded.sceneNumbering, SceneNumberingConfig(mode: .both, startNumber: 10))

        // Verify non-destructive resolution (10, 11, 12) without mutating heading text.
        let resolved = SceneNumbering.resolveNumbers(in: decoded.episodes[0], config: decoded.sceneNumbering)
        let headingIDs = decoded.episodes[0].acts[0].scenes[0].elements
            .filter { $0.type == .sceneHeading }
            .map(\.id)
        XCTAssertEqual(headingIDs.count, 3)
        XCTAssertEqual(resolved[headingIDs[0]], "10")
        XCTAssertEqual(resolved[headingIDs[1]], "11")
        XCTAssertEqual(resolved[headingIDs[2]], "12")
        XCTAssertEqual(decoded.episodes[0].acts[0].scenes[0].elements[0].text, "INT. KAFENEJA E TIRANËS - DITË")

        // Verify PDF rendering for Off, Left, and Both.
        let source = PaginationParagraph.episode(decoded.episodes[0])

        var offCache = PaginationCache()
        let offResult = offCache.update(source, profile: .a4Standard, sceneNumbers: [:])
        let offPDF = try XCTUnwrap(PDFDocument(data: ScreenplayPDF.data(offResult, titlePage: TitlePage(), profile: .a4Standard, sceneNumbering: .default)))
        let offText = try XCTUnwrap(offPDF.page(at: 0)?.string)
        XCTAssertFalse(offText.contains("10"))
        XCTAssertFalse(offText.contains("12"))

        var leftCache = PaginationCache()
        let leftConfig = SceneNumberingConfig(mode: .left, startNumber: 10)
        let leftResult = leftCache.update(source, profile: .a4Standard, sceneNumbers: resolved)
        let leftPDF = try XCTUnwrap(PDFDocument(data: ScreenplayPDF.data(leftResult, titlePage: TitlePage(), profile: .a4Standard, sceneNumbering: leftConfig)))
        let leftText = try XCTUnwrap(leftPDF.page(at: 0)?.string)
        XCTAssertEqual(leftText.components(separatedBy: "10").count - 1, 1)
        XCTAssertEqual(leftText.components(separatedBy: "11").count - 1, 1)
        XCTAssertEqual(leftText.components(separatedBy: "12").count - 1, 1)

        var bothCache = PaginationCache()
        let bothResult = bothCache.update(source, profile: .a4Standard, sceneNumbers: resolved)
        let bothPDF = try XCTUnwrap(PDFDocument(data: ScreenplayPDF.data(bothResult, titlePage: TitlePage(), profile: .a4Standard, sceneNumbering: decoded.sceneNumbering)))
        let bothText = try XCTUnwrap(bothPDF.page(at: 0)?.string)
        XCTAssertEqual(bothText.components(separatedBy: "10").count - 1, 2)
        XCTAssertEqual(bothText.components(separatedBy: "11").count - 1, 2)
        XCTAssertEqual(bothText.components(separatedBy: "12").count - 1, 2)

        // Verify on-screen decoration receives markers non-destructively.
        let view = ScreenplayTextView(document: decoded)
        let markers = view.adapter.sceneNumberMarkers(using: resolved)
        view.pageDecoration.update(
            bothResult,
            rows: view.adapter.projection.rows,
            in: view,
            sceneNumbers: markers,
            sceneNumberMode: .both,
            typographyProfile: .a4Standard
        )
        XCTAssertTrue(view.pageDecoration.hasDecorations)
        XCTAssertEqual(view.pageDecoration.sceneNumbers.map(\.number), ["10", "11", "12"])
        XCTAssertFalse(view.string.contains("10"))

        // Verify FDX export/import Number="..." round-trip.
        let fdxData = try FDXExporter.export(decoded)
        let fdxXML = try XCTUnwrap(String(data: fdxData, encoding: .utf8))
        XCTAssertTrue(fdxXML.contains("Number=\"10\""))
        XCTAssertTrue(fdxXML.contains("Number=\"11\""))
        XCTAssertTrue(fdxXML.contains("Number=\"12\""))

        let imported = try FDXImporter.importDocument(fdxData)
        let importedScenes = imported.episodes[0].acts[0].scenes
        XCTAssertEqual(importedScenes.map(\.number), ["10", "11", "12"])
        XCTAssertEqual(imported.sceneNumbering.mode, .left)
        XCTAssertEqual(imported.sceneNumbering.startNumber, 10)
    }

    // MARK: - 3. Curated Font & Element Style Manager (TypographyProfile)

    func testTypographyProfilePersistenceFallbackOverridesAndReset() throws {
        _ = NSApplication.shared

        // Curated catalog invariants: <= 20 fonts, Courier Prime / Courier first, safe fallback for missing fonts.
        XCTAssertLessThanOrEqual(TypographyFontCatalog.curatedEntries.count, 20)
        let available = TypographyFontCatalog.availableCuratedFontNames()
        XCTAssertFalse(available.isEmpty)
        XCTAssertLessThanOrEqual(available.count, 20)
        XCTAssertTrue(available[0] == "Courier Prime" || available[0] == "Courier")

        let fallbackFamily = TypographyFontCatalog.resolvedFamilyName(for: "NonExistentFantasyFont12345")
        XCTAssertEqual(fallbackFamily, TypographyFontCatalog.defaultFontFamily)
        let fallbackFont = TypographyFontCatalog.resolveCTFont(family: "NonExistentFantasyFont12345", size: 12, bold: false, italic: false)
        XCTAssertNotNil(fallbackFont)

        // Build custom TypographyProfile covering General, Scene Numbers, Mores & Continueds, and all 6 screenplay elements.
        var profile = TypographyProfile.a4Standard
        profile.update(.general, style: ResolvedTypographyStyle(
            fontFamily: "Georgia",
            fontSize: 13,
            isBold: false,
            isItalic: false,
            isUnderline: false,
            capitalization: .normal
        ))
        profile.update(.sceneNumbers, style: ResolvedTypographyStyle(
            fontFamily: "SF Mono",
            fontSize: 11,
            isBold: true,
            isItalic: false,
            isUnderline: false,
            capitalization: .allCaps
        ))
        profile.update(.moresAndContinueds, style: ResolvedTypographyStyle(
            fontFamily: "Menlo",
            fontSize: 10,
            isBold: false,
            isItalic: true,
            isUnderline: false,
            capitalization: .allCaps
        ))
        profile.update(.sceneHeading, style: ResolvedTypographyStyle(
            fontFamily: "Helvetica Neue",
            fontSize: 14,
            isBold: true,
            isItalic: false,
            isUnderline: true,
            capitalization: .allCaps
        ))
        profile.update(.action, style: ResolvedTypographyStyle(
            fontFamily: "Georgia",
            fontSize: 13,
            isBold: false,
            isItalic: false,
            isUnderline: false,
            capitalization: .normal
        ))
        profile.update(.character, style: ResolvedTypographyStyle(
            fontFamily: "Helvetica Neue",
            fontSize: 13,
            isBold: true,
            isItalic: false,
            isUnderline: false,
            capitalization: .allCaps
        ))
        profile.update(.parenthetical, style: ResolvedTypographyStyle(
            fontFamily: "Georgia",
            fontSize: 11,
            isBold: false,
            isItalic: true,
            isUnderline: false,
            capitalization: .normal
        ))
        profile.update(.dialogue, style: ResolvedTypographyStyle(
            fontFamily: "Georgia",
            fontSize: 13,
            isBold: false,
            isItalic: false,
            isUnderline: false,
            capitalization: .normal
        ))
        profile.update(.transition, style: ResolvedTypographyStyle(
            fontFamily: "Courier",
            fontSize: 12,
            isBold: true,
            isItalic: false,
            isUnderline: false,
            capitalization: .allCaps
        ))

        // Size clamping check (9...18pt)
        XCTAssertEqual(TypographyProfile.clampSize(4), 9)
        XCTAssertEqual(TypographyProfile.clampSize(32), 18)

        // Persist in document.customData["typography"] with schemaVersion == 1.
        var doc = StudioDocument()
        doc.episodes[0].acts[0].scenes[0].elements = [
            ScriptElement(type: .sceneHeading, runs: [TextRun(text: "INT. TEATRI - NATË")]),
            ScriptElement(type: .action, runs: [TextRun(text: "Çelësi shkëlqen në skenë.")])
        ]
        doc.typographyProfile = profile
        XCTAssertNotNil(doc.customData["typography"])

        let encoded = try StudioFileCodec.encode(doc)
        let decoded = try StudioFileCodec.decode(encoded)
        XCTAssertEqual(decoded.schemaVersion, 1)
        XCTAssertEqual(decoded.typographyProfile, profile)

        // Verify resolved overrides survive round-trip.
        let shStyle = decoded.typographyProfile.resolved(for: TypographyTarget.sceneHeading)
        XCTAssertEqual(shStyle.fontSize, 14)
        XCTAssertTrue(shStyle.isBold)
        XCTAssertTrue(shStyle.isUnderline)
        XCTAssertEqual(decoded.typographyProfile.resolved(for: .sceneNumbers).fontSize, 11)
        XCTAssertTrue(decoded.typographyProfile.resolved(for: .sceneNumbers).isBold)
        XCTAssertTrue(decoded.typographyProfile.resolved(for: .moresAndContinueds).isItalic)
        XCTAssertTrue(decoded.typographyProfile.resolved(for: TypographyTarget.parenthetical).isItalic)
        XCTAssertTrue(decoded.typographyProfile.resolved(for: TypographyTarget.transition).isBold)

        // Verify Workspace + TextSystemAdapter live attribute & PDF update + Reset to A4 Standard.
        let workspace = Workspace(unsavedDocument: decoded)
        let adapter = workspace.textAdapter
        let headingAttrs = adapter.attributes(decoded.episodes[0].acts[0].scenes[0].elements[0])
        let headingFont = try XCTUnwrap(headingAttrs[.font] as? NSFont)
        XCTAssertEqual(headingFont.pointSize, 14, accuracy: 0.01)
        XCTAssertEqual(headingAttrs[.underlineStyle] as? Int, NSUnderlineStyle.single.rawValue)

        let actionAttrs = adapter.attributes(decoded.episodes[0].acts[0].scenes[0].elements[1])
        let actionFont = try XCTUnwrap(actionAttrs[.font] as? NSFont)
        XCTAssertEqual(actionFont.pointSize, 13, accuracy: 0.01)

        // Verify PDF export succeeds with custom typography + scene numbers.
        var cache = PaginationCache()
        let pg = cache.update(PaginationParagraph.episode(decoded.episodes[0]), profile: decoded.typographyProfile)
        let pdfData = try ScreenplayPDF.data(pg, titlePage: TitlePage(), profile: decoded.typographyProfile, sceneNumbering: .default)
        let pdf = try XCTUnwrap(PDFDocument(data: pdfData))
        XCTAssertEqual(pdf.pageCount, pg.pages.count)

        // Reset to A4 Standard cleans customData["typography"] and restores 12pt Courier Prime / Courier.
        workspace.applyTypographyProfile(.a4Standard)
        XCTAssertEqual(workspace.currentDocument.typographyProfile, .a4Standard)
        XCTAssertNil(workspace.currentDocument.customData["typography"])
        let resetHeadingAttrs = adapter.attributes(workspace.currentDocument.episodes[0].acts[0].scenes[0].elements[0])
        let resetFont = try XCTUnwrap(resetHeadingAttrs[.font] as? NSFont)
        XCTAssertEqual(resetFont.pointSize, 12, accuracy: 0.01)
        XCTAssertNil(resetHeadingAttrs[.underlineStyle])
    }
}
