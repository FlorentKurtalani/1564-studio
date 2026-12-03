import AppKit
import XCTest
@testable import Studio

@MainActor
final class SmartPasteAndFormatAssistantTests: XCTestCase {
    private var retainedWindow: NSWindow?

    private func makeEditor(template: DocumentTemplate = .screenplay) -> ScreenplayTextView {
        _ = NSApplication.shared
        var doc = StudioDocument()
        doc.applyTemplate(template)
        let view = ScreenplayTextView(document: doc)
        let host = NSWindow(contentRect: view.frame, styleMask: .titled, backing: .buffered, defer: false)
        host.contentView = view
        host.makeFirstResponder(view)
        retainedWindow = host
        return view
    }

    private func elements(in view: ScreenplayTextView) -> [ScriptElement] {
        view.adapter.document.episodes[view.adapter.activeEpisode].acts
            .flatMap(\.scenes)
            .flatMap(\.elements)
    }

    private let albanianIndentedSample = """
    EXT. OBJEKT I BRAKTISUR - MESDITE\u{0308}

    Dielli bie fort mbi betonin e c\u{0327}are\u{0308}. Era le\u{0308}viz qeset plastike.

                        SKENDA
              (duke u kollitur e mbytur)
         Nuk mundem me\u{0308}... ajri ke\u{0308}tu brenda
         e\u{0308}shte\u{0308} i re\u{0308}nde\u{0308}.

                        GAZI
         Qete\u{0308}sohu. Po dalim tani.

                                            PRERJE NE\u{0308}:
    """

    func testSmartPasteAlbanianSampleFromAllFourCursorTypes() {
        let startingTypes: [ElementType] = [.sceneHeading, .character, .parenthetical, .action]
        let expectedTypes: [ElementType] = [
            .sceneHeading,
            .action,
            .character,
            .parenthetical,
            .dialogue,
            .character,
            .dialogue,
            .transition
        ]
        let expectedTexts: [String] = [
            "EXT. OBJEKT I BRAKTISUR - MESDITË",
            "Dielli bie fort mbi betonin e çarë. Era lëviz qeset plastike.",
            "SKENDA",
            "(duke u kollitur e mbytur)",
            "Nuk mundem më... ajri këtu brenda është i rëndë.",
            "GAZI",
            "Qetësohu. Po dalim tani.",
            "PRERJE NË:"
        ]

        XCTAssertTrue(SmartScreenplayParser.looksLikeScreenplay(albanianIndentedSample))

        for startType in startingTypes {
            let view = makeEditor(template: .screenplay)
            view.adapter.format(startType, selection: view.selectedRange())
            // Break undo history boundary after switching starting cursor element.
            let beforePasteDoc = view.adapter.document
            let beforePasteString = view.string

            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            board.declareTypes([.string], owner: nil)
            board.setString(albanianIndentedSample, forType: .string)

            XCTAssertTrue(view.paste(from: board, smart: true), "Smart paste failed for start type \(startType)")

            let parsed = elements(in: view)
            XCTAssertEqual(parsed.map(\.type), expectedTypes, "Wrong ElementTypes when starting from \(startType)")
            XCTAssertEqual(parsed.map(\.text), expectedTexts, "Wrong texts when starting from \(startType)")

            // Verify 0 leading/trailing indentation spaces, 0 empty spacer paragraphs, and strict NFC UTF-8.
            for el in parsed {
                XCTAssertFalse(el.text.isEmpty, "No empty spacer paragraphs allowed")
                XCTAssertEqual(el.text, el.text.trimmingCharacters(in: .whitespaces), "No leading/trailing spaces allowed in '\(el.text)'")
                XCTAssertEqual(Array(el.text.utf8), Array(el.text.precomposedStringWithCanonicalMapping.utf8), "Must be Unicode NFC")
            }

            // Single-step ⌘Z Undo restores exact pre-paste document and text.
            view.undo(nil)
            XCTAssertEqual(view.adapter.document, beforePasteDoc, "Single-step Undo failed from \(startType)")
            XCTAssertEqual(view.string, beforePasteString)

            // Redo restores the exact pasted screenplay.
            view.redo(nil)
            XCTAssertEqual(elements(in: view).map(\.type), expectedTypes)
            XCTAssertEqual(elements(in: view).map(\.text), expectedTexts)
        }
    }

    func testPasteAsPlainTextBypassesSmartParserAndPreservesNativeFragment() {
        let view = makeEditor(template: .screenplay)
        view.adapter.format(.action, selection: view.selectedRange())

        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.declareTypes([.string], owner: nil)
        board.setString(albanianIndentedSample, forType: .string)

        // Plain paste bypasses SmartScreenplayParser and keeps raw lines as current element (.action).
        XCTAssertTrue(view.paste(from: board, smart: false))
        let rawElements = elements(in: view)
        XCTAssertTrue(rawElements.allSatisfy { $0.type == .action })
        XCTAssertGreaterThan(rawElements.count, 8) // Includes blank separator lines

        // Undo returns to clean state.
        view.undo(nil)
        XCTAssertEqual(elements(in: view).count, 1)
        XCTAssertEqual(view.string, "")

        // Internal 1564 Studio native fragment paste remains completely intact.
        view.adapter.format(.sceneHeading, selection: view.selectedRange())
        view.insertText("INT. KAFENE - DITË", replacementRange: NSRange(location: NSNotFound, length: 0))
        view.insertNewline(nil)
        view.insertText("Arta pi kafe.", replacementRange: NSRange(location: NSNotFound, length: 0))
        view.selectAll(nil)

        let nativeBoard = NSPasteboard.withUniqueName()
        defer { nativeBoard.releaseGlobally() }
        XCTAssertTrue(view.writeSelection(to: nativeBoard, types: [.string]))

        view.adapter.format(.dialogue, selection: NSRange(location: 0, length: view.string.utf16.count))
        view.selectAll(nil)
        XCTAssertTrue(view.paste(from: nativeBoard, smart: true))
        XCTAssertEqual(elements(in: view).map(\.type), [.sceneHeading, .action])
        XCTAssertEqual(elements(in: view).map(\.text), ["INT. KAFENE - DITË", "Arta pi kafe."])
    }

    func testLiteraryModeDoesNotTriggerSmartScreenplayPaste() {
        for literaryTemplate in [DocumentTemplate.novel, DocumentTemplate.shortStory, DocumentTemplate.poetry, DocumentTemplate.essay] {
            let view = makeEditor(template: literaryTemplate)
            view.adapter.format(.action, selection: view.selectedRange())

            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            board.declareTypes([.string], owner: nil)
            board.setString(albanianIndentedSample, forType: .string)

            XCTAssertTrue(view.paste(from: board, smart: true))
            let pasted = elements(in: view)
            XCTAssertTrue(pasted.allSatisfy { $0.type == .action }, "Literary template \(literaryTemplate.name) must not force screenplay ElementTypes")
            XCTAssertFalse(pasted.contains { $0.type == .sceneHeading || $0.type == .character || $0.type == .dialogue })
        }
    }

    func testFormatAssistantDiagnoseAndFixAllInSingleUndoStep() {
        var doc = StudioDocument()
        doc.applyTemplate(.screenplay)
        doc.episodes[0].acts[0].scenes[0].elements = [
            ScriptElement(type: .action, runs: [TextRun(text: "   INT. ZYRA E HETIMEVE - NATË  ")]),
            ScriptElement(type: .action, runs: [TextRun(text: "")]),
            ScriptElement(type: .action, runs: [TextRun(text: "   Dosjet janë të hapura mbi tavolinë. ")]),
            ScriptElement(type: .parenthetical, runs: [TextRun(text: "(pa personazh paraardhës)")]),
            ScriptElement(type: .dialogue, runs: [TextRun(text: "Dialog pa personazh.")]),
            ScriptElement(type: .character, runs: [TextRun(text: "INSPEKTORI")]),
            ScriptElement(type: .action, runs: [TextRun(text: "   ")]),
            ScriptElement(type: .dialogue, runs: [TextRun(text: "   Ku është çelësi? ")]),
            ScriptElement(type: .character, runs: [TextRun(text: "PERSONAZH PA DIALOG")])
        ]

        let view = ScreenplayTextView(document: doc)
        let host = NSWindow(contentRect: view.frame, styleMask: .titled, backing: .buffered, defer: false)
        host.contentView = view
        host.makeFirstResponder(view)
        retainedWindow = host

        let issues = SmartScreenplayParser.diagnose(paragraphs: view.adapter.activeEpisodeParagraphs())
        let kinds = Set(issues.map(\.kind))
        XCTAssertTrue(kinds.contains(.strayWhitespace), "Should detect stray leading/trailing spaces")
        XCTAssertTrue(kinds.contains(.redundantEmptyParagraph), "Should detect redundant empty lines")
        XCTAssertTrue(kinds.contains(.actionShouldBeSceneHeading), "Should detect INT. in Action")
        XCTAssertTrue(kinds.contains(.orphanParenthetical), "Should detect orphan Parenthetical")
        XCTAssertTrue(kinds.contains(.orphanDialogue), "Should detect orphan Dialogue")
        XCTAssertTrue(kinds.contains(.orphanCharacter), "Should detect orphan Character")

        let beforeFixDoc = view.adapter.document
        let fixedCount = view.adapter.fixAllFormatIssues()
        XCTAssertGreaterThan(fixedCount, 0)

        let afterElements = elements(in: view)
        let remainingIssues = SmartScreenplayParser.diagnose(paragraphs: afterElements)
        XCTAssertTrue(remainingIssues.isEmpty, "Fix All must resolve all detected issues, remaining: \(remainingIssues)")

        XCTAssertEqual(afterElements.map(\.type), [
            .sceneHeading,
            .action,
            .action,
            .action,
            .character,
            .dialogue,
            .action
        ])
        XCTAssertEqual(afterElements.map(\.text), [
            "INT. ZYRA E HETIMEVE - NATË",
            "Dosjet janë të hapura mbi tavolinë.",
            "(pa personazh paraardhës)",
            "Dialog pa personazh.",
            "INSPEKTORI",
            "Ku është çelësi?",
            "PERSONAZH PA DIALOG"
        ])

        // Single-step ⌘Z Undo restores the exact pre-Fix-All document.
        view.undo(nil)
        XCTAssertEqual(view.adapter.document, beforeFixDoc)
        XCTAssertFalse(SmartScreenplayParser.diagnose(paragraphs: view.adapter.activeEpisodeParagraphs()).isEmpty)

        // Redo re-applies Fix All cleanly.
        view.redo(nil)
        XCTAssertTrue(SmartScreenplayParser.diagnose(paragraphs: view.adapter.activeEpisodeParagraphs()).isEmpty)
    }

    func testFormatAssistantPanelReformatSelectionEpisodeAndStepReview() {
        let workspace = Workspace(unsavedDocument: StudioDocument())
        let view = workspace.textView

        // Paste raw unformatted screenplay lines via Plain Text Paste.
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.declareTypes([.string], owner: nil)
        board.setString(albanianIndentedSample, forType: .string)
        view.adapter.format(.action, selection: view.selectedRange())
        XCTAssertTrue(view.paste(from: board, smart: false))

        let rawDoc = view.adapter.document
        workspace.showFormatAssistant()
        guard let assistant = workspace.formatAssistant else {
            XCTFail("Format Assistant panel should be created")
            return
        }
        XCTAssertFalse(assistant.activeIssues.isEmpty)

        // 1-Click Reformat Active Episode converts raw pasted lines into spotless screenplay in 1 Undo step.
        let reformattedCount = assistant.reformatEpisodeAction()
        XCTAssertEqual(reformattedCount, 8)
        XCTAssertTrue(assistant.activeIssues.isEmpty)
        XCTAssertEqual(elements(in: view).map(\.type), [
            .sceneHeading, .action, .character, .parenthetical, .dialogue, .character, .dialogue, .transition
        ])

        // 1-step Undo reverts Reformat Active Episode cleanly.
        view.undo(nil)
        XCTAssertEqual(view.adapter.document, rawDoc)

        // Select all and test 1-Click Reformat Selection.
        view.selectAll(nil)
        let selectionCount = assistant.reformatSelectionAction()
        XCTAssertEqual(selectionCount, 8)
        XCTAssertTrue(assistant.activeIssues.isEmpty)

        // Test step-by-step Fix and Skip + Quick Reassignment.
        view.adapter.reassignParagraph(at: 0, to: .action) // Make EXT. line an Action to trigger anomaly
        assistant.rescan(highlightFirst: true)
        XCTAssertEqual(assistant.currentIssue?.kind, .actionShouldBeSceneHeading)
        XCTAssertTrue(assistant.fixCurrentIssueAction())
        XCTAssertTrue(assistant.activeIssues.isEmpty)

        assistant.closePanel()
        workspace.close()
    }
}
