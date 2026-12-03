import AppKit
import XCTest
@testable import Studio

@MainActor
final class EditorTests: XCTestCase {
    private var window: NSWindow?
    private func editor() -> ScreenplayTextView {
        _ = NSApplication.shared
        let view = ScreenplayTextView(document: StudioDocument())
        let host = NSWindow(contentRect: view.frame, styleMask: .titled, backing: .buffered, defer: false)
        host.contentView = view
        host.makeFirstResponder(view)
        window = host
        return view
    }
    private func shortcut(_ key: Int, in view: ScreenplayTextView) {
        let text = String(key)
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                                     timestamp: 0, windowNumber: 0, context: nil, characters: text,
                                     charactersIgnoringModifiers: text, isARepeat: false, keyCode: 0)!
        XCTAssertTrue(view.performKeyEquivalent(with: event))
    }
    private func type(_ text: String, in view: ScreenplayTextView) {
        view.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
    }
    private func elements(_ view: ScreenplayTextView) -> [ScriptElement] {
        view.adapter.document.episodes.flatMap(\.acts).flatMap(\.scenes).flatMap(\.elements)
    }

    func testAllShortcutsAndReturns() {
        let expected: [ElementType] = [.action, .action, .dialogue, .dialogue, .action, .sceneHeading]
        for (index, kind) in ElementType.allCases.enumerated() {
            let view = editor()
            shortcut(index + 1, in: view)
            XCTAssertEqual(elements(view)[0].type, kind)
            type("shtëpi", in: view)
            view.setSelectedRange(NSRange(location: view.string.utf16.count, length: 0))
            view.insertNewline(nil)
            XCTAssertEqual(elements(view).map(\.type), [kind, expected[index]])
            view.setSelectedRange(NSRange(location: 2, length: 0))
            let original = elements(view)[0].text as NSString
            view.insertNewline(nil)
            XCTAssertEqual(Array(elements(view).prefix(2)).map(\.type), [kind, kind])
            XCTAssertEqual(elements(view)[0].text, original.substring(to: 2))
            XCTAssertEqual(elements(view)[1].text, original.substring(from: 2))
        }
    }

    func testTabAndParenthetical() {
        let view = editor()
        shortcut(2, in: view)
        view.insertTab(nil)
        XCTAssertEqual(elements(view)[0].type, .character)
        view.insertTab(nil)
        XCTAssertEqual(elements(view)[0].type, .transition)
        shortcut(5, in: view)
        view.insertTab(nil)
        XCTAssertEqual(view.string, "()")
        XCTAssertEqual(view.selectedRange().location, 1)
        view.adapter.history.undo()
        XCTAssertEqual(view.string, "")
        XCTAssertEqual(elements(view)[0].type, .dialogue)
        view.adapter.history.redo()
        view.deleteBackward(nil)
        XCTAssertEqual(view.string, "")
        view.insertTab(nil)
        XCTAssertEqual(elements(view)[0].type, .dialogue)
        type("me zë të ulët", in: view)
        view.selectAll(nil)
        shortcut(4, in: view)
        XCTAssertEqual(view.string, "(me zë të ulët)")
        view.adapter.history.undo()
        XCTAssertEqual(view.string, "me zë të ulët")
        XCTAssertEqual(elements(view)[0].type, .dialogue)
    }

    func testClipboardSelectionAndCrossElementHistory() {
        let view = editor()
        type("int. shtëpia e çunit - natë", in: view)
        view.insertNewline(nil)
        type("Dëgjo.", in: view)
        view.selectAll(nil)
        XCTAssertEqual(view.selectedRange(), NSRange(location: 0, length: view.string.utf16.count))
        let original = view.adapter.document
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.declareTypes([.string], owner: nil)
        XCTAssertTrue(view.writeSelection(to: board, types: [.string]))
        XCTAssertEqual(board.string(forType: .string), "INT. SHTËPIA E ÇUNIT - NATË\nDëgjo.")
        type("x", in: view)
        view.selectAll(nil)
        XCTAssertTrue(view.readSelection(from: board, type: .string))
        XCTAssertEqual(elements(view).map(\.type), [.sceneHeading, .action])
        XCTAssertEqual(view.string, board.string(forType: .string))
        let pasted = view.adapter.document
        view.undoManager?.undo()
        XCTAssertEqual(view.string, "X")
        view.undoManager?.undo()
        XCTAssertEqual(view.adapter.document, original)
        view.undoManager?.redo()
        view.undoManager?.redo()
        XCTAssertEqual(view.adapter.document, pasted)
    }

    func testMarkedTextAndNormalization() {
        let view = editor()
        let none = NSRange(location: NSNotFound, length: 0)
        view.setMarkedText("e", selectedRange: NSRange(location: 1, length: 0), replacementRange: none)
        XCTAssertTrue(view.hasMarkedText())
        XCTAssertEqual(elements(view)[0].text, "")
        view.setMarkedText("e\u{308}", selectedRange: NSRange(location: 2, length: 0), replacementRange: none)
        type("e\u{308}c\u{327}", in: view)
        XCTAssertEqual(Array(view.string.utf8), Array("ËÇ".utf8))
        XCTAssertEqual(elements(view)[0].text, view.string)
        view.undoManager?.undo()
        XCTAssertEqual(view.string, "")

        type("A🙂C", in: view)
        let selected = NSRange(location: 1, length: 2)
        view.setSelectedRange(selected)
        view.setMarkedText("c\u{327}", selectedRange: NSRange(location: 2, length: 0), replacementRange: none)
        view.unmarkText()
        XCTAssertFalse(view.hasMarkedText())
        XCTAssertEqual(view.string, "AÇC")
        XCTAssertEqual(view.selectedRange(), NSRange(location: 2, length: 0))
        view.undoManager?.undo()
        XCTAssertEqual(view.string, "A🙂C")
        XCTAssertEqual(view.selectedRange(), selected)
    }

    func testTenThousandEdits() throws {
        let view = editor()
        var state: UInt64 = 1564
        func random(_ upper: Int) -> Int {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Int((state >> 32) % UInt64(upper))
        }
        let samples = ["ç", "ë", "Sot", "🙂", "e\u{308}", "a\nb", " "]
        for iteration in 0..<10_000 {
            let source = view.string as NSString
            var offsets = [0]
            for char in view.string { offsets.append(offsets.last! + String(char).utf16.count) }
            let a = random(offsets.count)
            let b = random(4) == 0 ? random(offsets.count) : a
            view.setSelectedRange(NSRange(location: min(offsets[a], offsets[b]), length: abs(offsets[a] - offsets[b])))
            switch random(10) {
            case 0: view.insertNewline(nil)
            case 1: shortcut(1 + random(6), in: view)
            case 2: view.insertTab(nil)
            case 3 where source.length > 0: view.deleteBackward(nil)
            case 4 where view.adapter.history.canUndo: view.adapter.history.undo()
            case 5 where view.adapter.history.canRedo: view.adapter.history.redo()
            default: type(samples[random(samples.count)], in: view)
            }
            let rows = elements(view)
            let expected = rows.map(\.text).joined(separator: "\n")
            guard Array(expected.utf8) == Array(view.string.utf8),
                  rows.count == view.adapter.projection.rows.count,
                  Set(rows.map(\.id)).count == rows.count,
                  NSMaxRange(view.selectedRange()) <= expected.utf16.count else {
                return XCTFail("Divergence at operation \(iteration)")
            }
            var position = 0
            for (i, element) in rows.enumerated() {
                let row = view.adapter.projection.rows[i]
                XCTAssertEqual(row.start, position)
                XCTAssertEqual(row.length, element.text.utf16.count)
                if position < view.string.utf16.count {
                    XCTAssertEqual(view.textStorage?.attribute(TextSystemAdapter.idKey, at: position, effectiveRange: nil) as? String, element.id.uuidString)
                }
                position += row.length + 1
            }
        }
    }

    func testCrossSceneDeletionPrunesGhostScenes() throws {
        var doc = StudioDocument()
        doc.episodes[0].acts[0].scenes = [
            Scene(elements: [ScriptElement(type: .sceneHeading, runs: [TextRun(text: "INT. SKENA 1 - DITË")])]),
            Scene(elements: [ScriptElement(type: .sceneHeading, runs: [TextRun(text: "EXT. SKENA 2 - NATË")])])
        ]
        let view = ScreenplayTextView(document: doc)
        view.selectAll(nil)
        view.insertText("Hyrje e re", replacementRange: view.selectedRange())
        XCTAssertEqual(view.adapter.document.episodes[0].acts[0].scenes.count, 1)
        XCTAssertNoThrow(try view.adapter.document.validate())
        view.adapter.history.undo()
        XCTAssertEqual(view.adapter.document.episodes[0].acts[0].scenes.count, 2)
        XCTAssertEqual(view.adapter.document, doc)
    }

    func testAdapterDeallocatesAfterUndoEdits() {
        weak var weakAdapter: TextSystemAdapter?
        var hostView: ScreenplayTextView? = ScreenplayTextView(document: StudioDocument())
        autoreleasepool {
            let adapter = TextSystemAdapter(StudioDocument())
            weakAdapter = adapter
            adapter.view = hostView
            adapter.renderAll()
            adapter.replace(NSRange(location: 0, length: 0), text: "Teksti i provës")
            XCTAssertTrue(adapter.history.canUndo)
            adapter.commit(StudioDocument(), episode: 0)
            XCTAssertTrue(adapter.history.canUndo)
        }
        hostView = nil
        XCTAssertNil(weakAdapter, "TextSystemAdapter leaked via UndoManager retain cycle")
    }

    func testMidLinePasteAndSmartTypePreserveMetadata() {
        var element = ScriptElement(type: .action, runs: [TextRun(text: "Hyn  dhe flet.")])
        element.attributes = ["customFlag": .bool(true)]
        element.sourceMetadata = ["fdxTag": .string("Action")]
        var doc = StudioDocument()
        doc.episodes[0].acts[0].scenes[0].elements = [element]
        let view = ScreenplayTextView(document: doc)
        let pasted = [ScriptElement(type: .character, runs: [TextRun(text: "ARTA")])]
        view.adapter.replace(NSRange(location: 4, length: 0), text: "ARTA", fragment: pasted)
        let updated = view.adapter.document.episodes[0].acts[0].scenes[0].elements[0]
        XCTAssertEqual(updated.type, .action)
        XCTAssertEqual(updated.attributes["customFlag"], .bool(true))
        XCTAssertEqual(updated.sourceMetadata?["fdxTag"], .string("Action"))
    }
}
