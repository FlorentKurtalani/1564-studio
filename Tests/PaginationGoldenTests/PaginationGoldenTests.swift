import AppKit
import PDFKit
import XCTest
@testable import Studio

@MainActor
final class PaginationGoldenTests: XCTestCase {
    private func element(_ type: ElementType, _ text: String) -> ScriptElement {
        ScriptElement(type: type, runs: [TextRun(text: text)])
    }

    private func document(_ elements: [ScriptElement]) -> StudioDocument {
        var doc = StudioDocument()
        doc.episodes[0].acts[0].scenes[0].elements = elements
        return doc
    }

    private func source(_ doc: StudioDocument) -> [PaginationParagraph] { PaginationParagraph.episode(doc.episodes[0]) }

    private func filler(_ count: Int) -> [ScriptElement] {
        (0..<count).map { element(.action, "Përshkrimi \($0) në çast.") }
    }

    func testOrphanProtection() {
        let heading = element(.sceneHeading, "INT. SHTËPIA - NATË")
        let cue = element(.character, "ARTA")
        let parenthetical = element(.parenthetical, "(ngadalë)")
        let dialogue = element(.dialogue, "Çfarë ndodhi?")
        for group in [[heading, filler(1)[0]], [cue, parenthetical, dialogue], [heading, cue, dialogue]] {
            var cache = PaginationCache()
            let result = cache.update(source(document(filler(28) + group)))
            XCTAssertEqual(result.pages.count, 2)
            XCTAssertEqual(result.pages[1].lines.prefix(group.count).map(\.text), group.map(\.text))
            XCTAssertEqual(result.pages[0].lines.count, 28)
        }
    }

    func testDialogueContinuationAndSentenceBoundary() {
        let speech = "Çfarë ndodhi në shtëpinë e Çelës sot? " + String(repeating: "Përshkrimi i një fjalie shumë të gjatë ", count: 100)
        let speaker = element(.character, "ARTA (V.O.)")
        let dialogue = element(.dialogue, speech)
        let original = document(filler(25) + [speaker, dialogue])
        let before = original
        var cache = PaginationCache()
        let result = cache.update(source(original))
        XCTAssertGreaterThan(result.pages.count, 2)
        XCTAssertEqual(result.pages[0].lines.last?.kind, .more)
        XCTAssertEqual(result.pages[0].lines.dropLast().last?.text.trimmingCharacters(in: .whitespaces).last, "?")
        XCTAssertEqual(result.pages[1].lines.first?.text, "ARTA (CONT'D)")
        let recovered = result.pages.flatMap(\.lines).compactMap { line -> String? in
            guard case .source(let id, _) = line.kind, id == dialogue.id else { return nil }
            return line.text
        }.joined()
        XCTAssertEqual(recovered, speech)
        XCTAssertEqual(original, before)
        for page in result.pages {
            XCTAssertLessThanOrEqual((page.lines.last?.top ?? 0) + ElementMetrics.lineHeight, A4Geometry.height - A4Geometry.bottom)
        }
    }

    func testIncrementalConvergenceAndStructuralEdits() {
        var doc = document(filler(400))
        var cache = PaginationCache()
        let original = cache.update(source(doc))
        XCTAssertGreaterThan(original.pages.count, 10)
        doc.episodes[0].acts[0].scenes[0].elements[175].runs[0].text = "Mesazh i ndryshuar."
        var full = PaginationCache()
        XCTAssertEqual(cache.update(source(doc)), full.update(source(doc)))
        XCTAssertLessThan(cache.generatedPages, original.pages.count / 2)
        doc.episodes[0].acts[0].scenes[0].elements.remove(at: 178)
        doc.episodes[0].acts[0].scenes[0].elements.insert(element(.sceneHeading, "EXT. TIRANË - DITË"), at: 223)
        full = PaginationCache()
        XCTAssertEqual(cache.update(source(doc)), full.update(source(doc)))
    }

    func testEditorMarkersAndPDFSharePageBoundaries() throws {
        _ = NSApplication.shared
        let dialogue = element(.dialogue, String(repeating: "Ëndrra është në çantën e Çelës. ", count: 120))
        var doc = document(filler(31) + [element(.character, "ARTA"), dialogue] + filler(12))
        doc.titlePage = TitlePage(title: "ÇELËSI", episodeDraft: "Episodi 3", basedOn: "Tregimi",
                                  author: "Çela", date: "2026", contact: .init(location: "Tiranë", email: "a@b.al", phone: "123"))
        let view = ScreenplayTextView(document: doc)
        view.textContainerInset = NSSize(width: 72, height: 72)
        view.textContainer?.lineFragmentPadding = 0
        var cache = PaginationCache()
        let result = cache.update(source(doc))
        let original = view.string
        let layout = try XCTUnwrap(view.layoutManager)
        let container = try XCTUnwrap(view.textContainer)
        layout.ensureLayout(for: container)
        let firstBreakRow = view.adapter.projection.rows[result.pages[1].start.paragraph]
        let firstBreakGlyph = layout.glyphIndexForCharacter(at: firstBreakRow.start)
        let oldTop = layout.lineFragmentRect(forGlyphAt: firstBreakGlyph + 1, effectiveRange: nil).minY
        view.pageDecoration.update(result, rows: view.adapter.projection.rows, in: view)
        layout.ensureLayout(for: container)
        let following = view.adapter.projection.rows[result.pages[1].start.paragraph + 1]
        let glyph = layout.glyphIndexForCharacter(at: following.start)
        XCTAssertGreaterThan(layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY, oldTop + 35)
        view.selectAll(nil)
        XCTAssertEqual(view.selectedRange().length, original.utf16.count)
        XCTAssertFalse(view.undoManager!.canUndo)
        XCTAssertEqual(view.string, original)
        XCTAssertEqual(view.pageDecoration.markers.count, result.pages.count - 1)
        let pdf = try XCTUnwrap(PDFDocument(data: ScreenplayPDF.data(result, titlePage: doc.titlePage, language: .sq)))
        XCTAssertEqual(pdf.pageCount, result.pages.count + 1)
        for i in 0..<pdf.pageCount {
            let size = try XCTUnwrap(pdf.page(at: i)).bounds(for: .mediaBox).size
            XCTAssertEqual(size.width, 595.276, accuracy: 0.001)
            XCTAssertEqual(size.height, 841.890, accuracy: 0.001)
        }
        let cover = try XCTUnwrap(pdf.page(at: 0)?.string)
        for field in ["ÇELËSI", "Episodi 3", "Bazuar në Tregimi", "Çela", "Tiranë", "123", "2026"] {
            XCTAssertTrue(cover.contains(field), field)
        }
        func words(_ text: String) -> [Substring] { text.split(whereSeparator: \.isWhitespace) }
        for (i, page) in result.pages.enumerated() {
            let content = try XCTUnwrap(pdf.page(at: i + 1)?.string)
            let head = A4Geometry.pageNumber(i + 1).map { [$0] } ?? []
            XCTAssertEqual(words(content), words((head + page.lines.map(\.text)).joined(separator: "\n")), "Script page \(i + 1)")
            if i > 0 {
                let marker = view.pageDecoration.markers[i-1]
                let row = view.adapter.projection.rows[page.start.paragraph]
                let block = LineMeasurer.measure(source(doc)[page.start.paragraph])
                XCTAssertEqual(marker.offset, row.start + block.lineFragments[page.start.line].range.location)
                XCTAssertEqual(marker.continued, page.start.continuation)
                let markerGlyph = layout.glyphIndexForCharacter(at: marker.offset)
                var nativeLine = NSRange()
                _ = layout.lineFragmentRect(forGlyphAt: markerGlyph, effectiveRange: &nativeLine)
                XCTAssertEqual(markerGlyph, nativeLine.location, "Native wrap at script page \(i + 1)")
            }
        }
        let noCover = try XCTUnwrap(PDFDocument(data: ScreenplayPDF.data(result, titlePage: TitlePage())))
        XCTAssertEqual(noCover.pageCount, result.pages.count)
    }

    func testLongUnbrokenWordWrapsAndConsecutiveKeepWithNextDoNotExplodePages() {
        let longWord = String(repeating: "Ë", count: 140)
        let block = LineMeasurer.measure(PaginationParagraph(element(.dialogue, longWord), scene: UUID()))
        XCTAssertGreaterThan(block.lineFragments.count, 2)
        XCTAssertEqual(block.lineFragments.map(\.text).joined(), longWord)

        let cues = (0..<40).map { element(.character, "PERSONAZHI \($0)") }
        var cache = PaginationCache()
        let result = cache.update(source(document(cues)))
        XCTAssertLessThanOrEqual(result.pages.count, 3)

        // Verify suffix convergence even when page count increases by a full page.
        var big = document(filler(300))
        var inc = PaginationCache()
        let before = inc.update(source(big))
        let pageOneCount = before.pages[0].lines.count
        big.episodes[0].acts[0].scenes[0].elements.insert(contentsOf: filler(pageOneCount), at: 5)
        let after = inc.update(source(big))
        var full = PaginationCache()
        XCTAssertEqual(after, full.update(source(big)))
        XCTAssertEqual(after.pages.count, before.pages.count + 1)
        XCTAssertLessThan(inc.generatedPages, after.pages.count / 2)
    }
}
