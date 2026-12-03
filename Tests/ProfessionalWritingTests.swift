import AppKit
import XCTest
@testable import Studio

@MainActor
final class ProfessionalWritingTests: XCTestCase {
    private func el(_ kind: ElementType, _ text: String) -> ScriptElement { ScriptElement(type: kind,runs: [TextRun(text: text)]) }
    private func fixture(_ items: [ScriptElement]) -> StudioDocument {
        var doc = StudioDocument()
        doc.episodes[0].acts[0].scenes[0].elements = items
        return doc
    }
    func testSpeakerRotationAndHeadingBands() throws {
        func choices(_ names: [String], _ kind: ElementType, _ prefix: String) -> [String] {
            let doc = fixture(names.map { el(.character,$0) } + [el(.sceneHeading,"INT. KAFENEJA - NATË"),el(kind,prefix)])
            return SmartTypeEngine.suggest(doc,row: TextStorageProjection(doc).rows.last!,prefix: prefix)?.choices ?? []
        }
        XCTAssertEqual(choices(["ARTA","BESA"],.character,""), ["ARTA","BESA"])
        XCTAssertEqual(choices(["ARTA","BESA","ÇELË"],.character,""), ["BESA","ARTA","ÇELË"])
        XCTAssertEqual(choices(["ÇELË"],.character,"c\u{327}ele\u{308}"), ["ÇELË"])
        XCTAssertEqual(choices(["ÇELË"],.character,"cel"), [])
        XCTAssertEqual(choices([],.sceneHeading,""), ["INT.","EXT.","I/E."])
        XCTAssertEqual(choices([],.sceneHeading,"i"), ["INT.","I/E."])
        XCTAssertEqual(choices([],.sceneHeading,"INT. KAF"), ["KAFENEJA"])
        XCTAssertEqual(choices([],.sceneHeading,"INT. KAFENEJA - "),FormatProfile.screenplayA4.times)
    }
    func testPopoverEscapeAndExtensionAcceptance() {
        _ = NSApplication.shared
        let view = ScreenplayTextView(document: fixture([el(.character,"ARTA ")]))
        let window = NSWindow(contentRect: view.frame,styleMask: .titled,backing: .buffered,defer: false)
        window.contentView = view; window.makeKeyAndOrderFront(nil); window.makeFirstResponder(view)
        defer { window.orderOut(nil) }
        view.setSelectedRange(NSRange(location: 5,length: 0))
        view.insertText("(n",replacementRange: view.selectedRange())
        XCTAssertTrue(view.smartType.handle(53))
        XCTAssertEqual(view.string,"ARTA (N")
        view.smartType.refresh()
        XCTAssertTrue(view.smartType.handle(48))
        XCTAssertEqual(view.string,"ARTA (NË TELEFON)")
        XCTAssertEqual(view.selectedRange().location,view.string.utf16.count)
        XCTAssertEqual(view.adapter.document[view.adapter.projection.rows[0]].runs.last?.attributes["characterExtension"],.string("(NË TELEFON)"))
        view.undoManager?.undo()
        XCTAssertEqual(view.string,"ARTA (N")
    }
    func testEpisodeNavigationAndUndo() {
        _ = NSApplication.shared
        var doc = StudioDocument()
        doc.episodes[0].acts[0].scenes = (0..<205).map { Scene(elements: [el(.action,"Vendi \($0)")]) }
        doc.episodes.append(Episode(title: "Dy"))
        let view = ScreenplayTextView(document: doc)
        let scroll = NSScrollView(frame: NSRect(x: 0,y: 0,width: 600,height: 300))
        view.setFrameSize(NSSize(width: 595,height: 12000)); scroll.documentView = view
        view.adapter.navigate(episode: 0,act: 0,scene: 204)
        XCTAssertEqual(view.selectedRange().location,view.adapter.projection.rows.last?.start)
        XCTAssertGreaterThan(scroll.contentView.bounds.minY,0)
        view.insertText("X",replacementRange: view.selectedRange())
        view.adapter.navigate(episode: 0,act: 0,scene: 4)
        view.selectAll(nil); XCTAssertEqual(view.selectedRange().length, view.string.utf16.count)
        view.adapter.navigate(episode: 1)
        XCTAssertEqual(view.string,"")
        view.undoManager?.undo()
        XCTAssertEqual(view.adapter.activeEpisode,0)
        XCTAssertEqual(view.adapter.document,doc)
    }
    func testTitlePageRoundTrip() throws {
        var doc = StudioDocument()
        doc.titlePage = TitlePage(title: "Natë", episodeDraft: "Episodi 2", basedOn: "Ëndërr", author: "Çela",date: "2026",contact: .init(location: "Tiranë",email: "a@example.org",phone: "12"))
        XCTAssertEqual(try StudioFileCodec.decode(StudioFileCodec.encode(doc)),doc)
        doc.titlePage = TitlePage(title: "Ditë",author: "Arta")
        XCTAssertEqual(try StudioFileCodec.decode(StudioFileCodec.encode(doc)),doc)
    }
    func testLegacyByteRangesAmbiguityAndUndo() throws {
        _ = NSApplication.shared
        let source = "SKENA 12\r\nVendndodhja: Kuzhina\r\nKoha: Nate\u{308}\r\nEmri: Arta\r\nA erdhe?"
        let data = Data(source.utf8)
        let plan = try ScreenplayNormalizer.plan(data)
        XCTAssertEqual(plan.count,3)
        var start = 0
        for item in plan {
            XCTAssertEqual(item.sourceRange.lowerBound,start)
            XCTAssertEqual(Data(item.originalText.utf8),data.subdata(in: item.sourceRange))
            start = item.sourceRange.upperBound
        }
        XCTAssertEqual(start,data.count)
        XCTAssertEqual(plan[0].confidence,.ambiguous); XCTAssertNotNil(plan[0].diagnostic)
        XCTAssertEqual(plan.flatMap(\.proposedElements).map(\.text), ["KUZHINA - NATË","ARTA","A erdhe?"])
        let view = ScreenplayTextView(document: StudioDocument())
        LegacyImportSheet.apply(plan,name: "Provë",adapter: view.adapter)
        XCTAssertEqual(view.string,"KUZHINA - NATË\nARTA\nA erdhe?")
        view.undoManager?.undo()
        XCTAssertEqual(Array(view.string.utf8),Array(source.replacingOccurrences(of: "\r\n",with: "\n").utf8))
    }

    func testLegacyBOMAlphanumericSceneAndHeaderBlankLine() throws {
        let source = "\u{FEFF}SKENA 12A:\n\nVendndodhja: INT. KAFENEJA\nKoha: Ditë\nEmri: Besa\nMirëmëngjes."
        let data = Data(source.utf8)
        let plan = try ScreenplayNormalizer.plan(data)
        XCTAssertEqual(plan.count, 3)
        XCTAssertEqual(plan[0].number, "12A")
        XCTAssertEqual(plan[0].confidence, .exact)
        XCTAssertEqual(plan.flatMap(\.proposedElements).map(\.text), ["INT. KAFENEJA - DITË", "BESA", "Mirëmëngjes."])
        XCTAssertEqual(Data(plan.map(\.originalText).joined().utf8), data)
    }

    func testAppStringsSwitchingAndPersistence() throws {
        let suiteName = "studio.1564.test.lang.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        XCTAssertEqual(AppLanguage.load(from: defaults), .en)
        XCTAssertEqual(AppStrings.navigatorTooltip(.en), "Project")
        XCTAssertEqual(AppStrings.titlePageTooltip(.en), "Title Page")
        XCTAssertEqual(AppStrings.pageCount(2, of: 5, .en), "Page 2 of 5")
        XCTAssertEqual(AppStrings.statusSaved(.en), "Saved")

        AppLanguage.save(.sq, to: defaults)
        XCTAssertEqual(AppLanguage.load(from: defaults), .sq)
        XCTAssertEqual(AppStrings.navigatorTooltip(.sq), "Projekti")
        XCTAssertEqual(AppStrings.titlePageTooltip(.sq), "Faqja e titullit")
        XCTAssertEqual(AppStrings.pageCount(2, of: 5, .sq), "Faqja 2 nga 5")
        XCTAssertEqual(AppStrings.statusSaved(.sq), "E ruajtur")

        AppLanguage.save(.en, to: defaults)
        XCTAssertEqual(AppLanguage.load(from: defaults), .en)
    }

    func testZoomClampingAndPersistence() throws {
        let suiteName = "studio.1564.test.zoom.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        XCTAssertEqual(StudioZoom.defaultLevel, 1.00, accuracy: 0.0001)
        XCTAssertEqual(StudioZoom.load(from: defaults), 1.00, accuracy: 0.0001)
        XCTAssertEqual(StudioZoom.clamp(0.01), 0.10, accuracy: 0.0001)
        XCTAssertEqual(StudioZoom.clamp(-5.0), 0.10, accuracy: 0.0001)
        XCTAssertEqual(StudioZoom.clamp(3.50), 2.00, accuracy: 0.0001)
        XCTAssertEqual(StudioZoom.clamp(.nan), 1.00, accuracy: 0.0001)
        XCTAssertEqual(StudioZoom.clamp(1.25), 1.25, accuracy: 0.0001)

        StudioZoom.save(2.80, to: defaults)
        XCTAssertEqual(StudioZoom.load(from: defaults), 2.00, accuracy: 0.0001)
        StudioZoom.save(0.05, to: defaults)
        XCTAssertEqual(StudioZoom.load(from: defaults), 0.10, accuracy: 0.0001)
        StudioZoom.save(0.75, to: defaults)
        XCTAssertEqual(StudioZoom.load(from: defaults), 0.75, accuracy: 0.0001)
    }

    func testCharacterSmartTypeReturnAdvancesToDialogueAndTabStaysOnCharacter() {
        _ = NSApplication.shared
        let doc = fixture([
            el(.character, "ARTA"),
            el(.dialogue, "Tung."),
            el(.character, "AR")
        ])
        let view = ScreenplayTextView(document: doc)
        let window = NSWindow(contentRect: view.frame, styleMask: .titled, backing: .buffered, defer: false)
        window.contentView = view
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(view)
        defer { window.orderOut(nil) }

        // Move caret to end of "AR" and open SmartType.
        let endOfThirdRow = view.adapter.projection.rows[2].end
        view.setSelectedRange(NSRange(location: endOfThirdRow, length: 0))
        view.smartType.refresh()

        // Press Return (keyCode 36): accepts "ARTA" AND creates a new Dialogue line below in 1 undoable step.
        XCTAssertTrue(view.smartType.handle(36))
        XCTAssertEqual(view.adapter.projection.rows.count, 4)
        XCTAssertEqual(view.adapter.document[view.adapter.projection.rows[2]].type, .character)
        XCTAssertEqual(view.adapter.document[view.adapter.projection.rows[2]].text, "ARTA")
        XCTAssertEqual(view.adapter.document[view.adapter.projection.rows[3]].type, .dialogue)
        XCTAssertEqual(view.adapter.document[view.adapter.projection.rows[3]].text, "")
        XCTAssertEqual(view.selectedRange().location, view.adapter.projection.rows[3].start)

        // Single undo restores the original "AR" on the Character line.
        view.undoManager?.undo()
        XCTAssertEqual(view.adapter.projection.rows.count, 3)
        XCTAssertEqual(view.adapter.document[view.adapter.projection.rows[2]].type, .character)
        XCTAssertEqual(view.adapter.document[view.adapter.projection.rows[2]].text, "AR")

        // Now refresh SmartType and press Tab (keyCode 48): accepts "ARTA" and stays on Character line.
        view.setSelectedRange(NSRange(location: view.adapter.projection.rows[2].end, length: 0))
        view.smartType.refresh()
        XCTAssertTrue(view.smartType.handle(48))
        XCTAssertEqual(view.adapter.projection.rows.count, 3)
        XCTAssertEqual(view.adapter.document[view.adapter.projection.rows[2]].type, .character)
        XCTAssertEqual(view.adapter.document[view.adapter.projection.rows[2]].text, "ARTA")
        XCTAssertEqual(view.selectedRange().location, view.adapter.projection.rows[2].end)

        // Verify Scene Heading acceptance with Return still stays on Scene Heading (unchanged).
        let headingDoc = fixture([el(.sceneHeading, "I")])
        let headingView = ScreenplayTextView(document: headingDoc)
        window.contentView = headingView
        window.makeFirstResponder(headingView)
        headingView.setSelectedRange(NSRange(location: 1, length: 0))
        headingView.smartType.refresh()
        XCTAssertTrue(headingView.smartType.handle(36))
        XCTAssertEqual(headingView.adapter.projection.rows.count, 1)
        XCTAssertEqual(headingView.adapter.document[headingView.adapter.projection.rows[0]].type, .sceneHeading)
        XCTAssertEqual(headingView.adapter.document[headingView.adapter.projection.rows[0]].text, "INT. ")
    }
}
