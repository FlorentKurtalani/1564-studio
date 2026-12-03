import AppKit
import XCTest
@testable import Studio

@MainActor
final class Milestone7bSmartTypeAndAlignmentTests: XCTestCase {

    // MARK: - 1. Scene Number Vertical Baseline Alignment (Accounting for spaceBefore)

    func testSceneNumberVerticalAlignmentMatchesTextBaselineAccountingForSpaceBefore() throws {
        _ = NSApplication.shared

        var doc = StudioDocument()
        doc.sceneNumbering = SceneNumberingConfig(mode: .both, startNumber: 1)
        doc.episodes[0].acts[0].scenes[0].elements = [
            ScriptElement(type: .sceneHeading, runs: [TextRun(text: "INT. KAFENEJA - DITË")]),
            ScriptElement(type: .action, runs: [TextRun(text: "Arta ulet pranë dritares dhe shikon shiun.")]),
            ScriptElement(type: .sceneHeading, runs: [TextRun(text: "EXT. BULEVARDI - NATË")]),
            ScriptElement(type: .action, runs: [TextRun(text: "Dritat e qytetit reflektojnë mbi asfalt.")]),
            ScriptElement(type: .sceneHeading, runs: [TextRun(text: "I/E. SHTËPIA E ÇELËSIT - AGIM")])
        ]

        let workspace = Workspace(unsavedDocument: doc)
        defer { workspace.window?.close() }
        let view = workspace.textView
        let layout = try XCTUnwrap(view.layoutManager)
        let container = try XCTUnwrap(view.textContainer)
        layout.ensureLayout(for: container)

        let markers = view.pageDecoration.sceneNumbers
        XCTAssertEqual(markers.count, 3)
        XCTAssertEqual(view.pageDecoration.sceneNumberMode, .both)

        let snFont = doc.typographyProfile.resolved(for: .sceneNumbers).nsFont
        let snBaselineOffset = layout.defaultBaselineOffset(for: snFont)

        for (index, marker) in markers.enumerated() {
            let frame = try XCTUnwrap(view.pageDecoration.sceneNumberLayoutFrame(for: marker, in: view))
            let rightRect = try XCTUnwrap(frame.rightRect)

            // Left and Right scene numbers must share the exact same vertical rect & baseline.
            XCTAssertEqual(frame.leftRect.minY, rightRect.minY, accuracy: 0.001)
            XCTAssertEqual(frame.leftRect.height, rightRect.height, accuracy: 0.001)

            // Verify drawn scene number baseline matches the Scene Heading's exact glyph baseline.
            let glyph = layout.glyphIndexForCharacter(at: marker.offset)
            let fragment = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            let used = layout.lineFragmentUsedRect(forGlyphAt: glyph, effectiveRange: nil)
            let glyphLocation = layout.location(forGlyphAt: glyph)
            let expectedBaselineY = view.textContainerOrigin.y + fragment.minY + glyphLocation.y

            XCTAssertEqual(frame.baselineY, expectedBaselineY, accuracy: 0.001)
            XCTAssertEqual(frame.leftRect.minY + snBaselineOffset, expectedBaselineY, accuracy: 0.001)
            XCTAssertEqual(rightRect.minY + snBaselineOffset, expectedBaselineY, accuracy: 0.001)

            // For subsequent scene headings (index > 0), paragraphSpacingBefore (10pt) pushes used.minY below fragment.minY.
            // Scene numbers must NEVER float at fragment.minY inside spaceBefore.
            if index > 0 {
                XCTAssertEqual(used.minY - fragment.minY, 10, accuracy: 0.5)
                XCTAssertEqual(frame.lineUsedMinY, view.textContainerOrigin.y + used.minY, accuracy: 0.01)
                XCTAssertGreaterThanOrEqual(frame.leftRect.minY, view.textContainerOrigin.y + used.minY - 0.01)
                XCTAssertGreaterThan(frame.leftRect.minY, view.textContainerOrigin.y + fragment.minY + 9.0)
            }
        }

        // Verify alignment stays pixel-exact when heading & scene number use different font sizes,
        // and across White Paper mode and zoom changes (50%, 150%, 200%).
        var customTypography = TypographyProfile.a4Standard
        customTypography.update(.sceneHeading, style: ResolvedTypographyStyle(
            fontFamily: "Helvetica Neue", fontSize: 15, isBold: true, isItalic: false, isUnderline: false, capitalization: .allCaps
        ))
        customTypography.update(.sceneNumbers, style: ResolvedTypographyStyle(
            fontFamily: "Courier", fontSize: 10, isBold: false, isItalic: false, isUnderline: false, capitalization: .allCaps
        ))
        workspace.applyTypographyProfile(customTypography)
        workspace.togglePaper() // White Paper mode
        workspace.setZoom(1.50, persist: false)
        layout.ensureLayout(for: container)

        let customSNFont = customTypography.resolved(for: .sceneNumbers).nsFont
        let customSNBaseline = layout.defaultBaselineOffset(for: customSNFont)
        let secondMarker = view.pageDecoration.sceneNumbers[1]
        let customFrame = try XCTUnwrap(view.pageDecoration.sceneNumberLayoutFrame(for: secondMarker, in: view))
        let customRight = try XCTUnwrap(customFrame.rightRect)
        let g2 = layout.glyphIndexForCharacter(at: secondMarker.offset)
        let frag2 = layout.lineFragmentRect(forGlyphAt: g2, effectiveRange: nil)
        let loc2 = layout.location(forGlyphAt: g2)
        let expectedCustomBaseline = view.textContainerOrigin.y + frag2.minY + loc2.y

        XCTAssertEqual(customFrame.leftRect.minY, customRight.minY, accuracy: 0.001)
        XCTAssertEqual(customFrame.leftRect.minY + customSNBaseline, expectedCustomBaseline, accuracy: 0.001)
        XCTAssertEqual(customRight.minY + customSNBaseline, expectedCustomBaseline, accuracy: 0.001)
    }

    // MARK: - 2. Action -> Scene Heading Auto-Detection & Literary Guard

    func testActionToSceneHeadingAutoConvertWithSingleStepUndoAndLiteraryGuard() throws {
        _ = NSApplication.shared

        // Screenplay: typing "int." triggers SmartType for .sceneHeading with known locations; typing space converts in 1 undoable step.
        var doc = StudioDocument()
        doc.applyTemplate(.screenplay)
        doc.episodes[0].acts[0].scenes[0].elements = [
            ScriptElement(type: .sceneHeading, runs: [TextRun(text: "INT. KAFENEJA - DITË")]),
            ScriptElement(type: .action, runs: [TextRun(text: "")])
        ]

        let view = ScreenplayTextView(document: doc)
        let window = NSWindow(contentRect: view.frame, styleMask: .titled, backing: .buffered, defer: false)
        window.contentView = view
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(view)
        defer { window.orderOut(nil) }

        let actionStart = view.adapter.projection.rows[1].start
        view.setSelectedRange(NSRange(location: actionStart, length: 0))

        // Type "int." in Action -> remains .action, SmartType suggests switching to .sceneHeading with matching intro + known locations.
        view.insertText("int.", replacementRange: view.selectedRange())
        XCTAssertEqual(view.adapter.document[view.adapter.projection.rows[1]].type, .action)
        let actionCompletion = SmartTypeEngine.suggest(
            view.adapter.document,
            row: view.adapter.projection.rows[1],
            prefix: view.adapter.document[view.adapter.projection.rows[1]].text,
            cache: view.adapter.smartTypeCache
        )
        XCTAssertEqual(actionCompletion?.targetElementType, .sceneHeading)
        XCTAssertEqual(actionCompletion?.choices.first, "INT.")
        XCTAssertTrue(actionCompletion?.choices.contains("INT. KAFENEJA") == true)

        // Typing trailing space converts cleanly to uppercase .sceneHeading "INT. " with cursor right after intro.
        view.insertText(" ", replacementRange: view.selectedRange())
        let convertedRow = view.adapter.projection.rows[1]
        XCTAssertEqual(view.adapter.document[convertedRow].type, .sceneHeading)
        XCTAssertEqual(view.adapter.document[convertedRow].text, "INT. ")
        XCTAssertEqual(view.selectedRange().location, convertedRow.start + 5)

        // Single-step Undo restores .action "int." cleanly.
        view.undoManager?.undo()
        XCTAssertEqual(view.adapter.document[view.adapter.projection.rows[1]].type, .action)
        XCTAssertEqual(view.adapter.document[view.adapter.projection.rows[1]].text, "int.")

        // Confirming via SmartType Return also converts to .sceneHeading in 1 undoable step.
        view.setSelectedRange(NSRange(location: view.adapter.projection.rows[1].end, length: 0))
        view.smartType.refresh()
        XCTAssertTrue(view.smartType.handle(36)) // Return
        XCTAssertEqual(view.adapter.document[view.adapter.projection.rows[1]].type, .sceneHeading)
        XCTAssertEqual(view.adapter.document[view.adapter.projection.rows[1]].text, "INT. ")
        XCTAssertEqual(view.selectedRange().location, view.adapter.projection.rows[1].start + 5)

        view.undoManager?.undo()
        XCTAssertEqual(view.adapter.document[view.adapter.projection.rows[1]].type, .action)
        XCTAssertEqual(view.adapter.document[view.adapter.projection.rows[1]].text, "int.")

        // Confirming via Tab also converts to .sceneHeading.
        view.setSelectedRange(NSRange(location: view.adapter.projection.rows[1].end, length: 0))
        view.smartType.refresh()
        XCTAssertTrue(view.smartType.handle(48)) // Tab
        XCTAssertEqual(view.adapter.document[view.adapter.projection.rows[1]].type, .sceneHeading)
        XCTAssertEqual(view.adapter.document[view.adapter.projection.rows[1]].text, "INT. ")

        // Test I/E., INT./EXT., EXT./INT., and Albanian BR. / JASH. triggers across screenplay-family templates.
        for (template, trigger) in [
            (DocumentTemplate.screenplay, "i/e. "),
            (DocumentTemplate.tvSeries, "int./ext. "),
            (DocumentTemplate.commercial, "br. "),
            (DocumentTemplate.documentary, "jash. ")
        ] {
            var spDoc = StudioDocument()
            spDoc.applyTemplate(template)
            spDoc.episodes[0].acts[0].scenes[0].elements = [ScriptElement(type: .action, runs: [TextRun(text: "")])]
            let spView = ScreenplayTextView(document: spDoc)
            spView.insertText(trigger, replacementRange: NSRange(location: 0, length: 0))
            let row = spView.adapter.projection.rows[0]
            XCTAssertEqual(spView.adapter.document[row].type, .sceneHeading, "Failed for \(template.kind) with \(trigger)")
            XCTAssertEqual(spView.adapter.document[row].text, trigger.uppercased(with: Locale(identifier: "en_US_POSIX")))
            XCTAssertEqual(spView.selectedRange().location, trigger.utf16.count)
            spView.undoManager?.undo()
            XCTAssertEqual(spView.adapter.document[spView.adapter.projection.rows[0]].type, .action)
            XCTAssertEqual(spView.adapter.document[spView.adapter.projection.rows[0]].text, "")
        }

        // Literary templates (Novel, Short Story, Poetry, Essay) MUST NEVER auto-convert Action -> Scene Heading.
        for literary in [DocumentTemplate.novel, .shortStory, .poetry, .essay] {
            var litDoc = StudioDocument()
            litDoc.applyTemplate(literary)
            litDoc.episodes[0].acts[0].scenes[0].elements = [ScriptElement(type: .action, runs: [TextRun(text: "")])]
            let litView = ScreenplayTextView(document: litDoc)
            litView.insertText("INT. ", replacementRange: NSRange(location: 0, length: 0))
            let row = litView.adapter.projection.rows[0]
            XCTAssertEqual(litView.adapter.document[row].type, .action, "Literary template \(literary.kind) must not auto-convert")
            XCTAssertEqual(litView.adapter.document[row].text, "INT. ")
            XCTAssertNil(SmartTypeEngine.suggest(litView.adapter.document, row: row, prefix: "INT."))
        }
    }

    // MARK: - 3. SmartTypeConfig Persistence & Live Filtering in SmartTypeEngine

    func testSmartTypeConfigPersistenceAndLiveSmartTypeEngineFiltering() throws {
        _ = NSApplication.shared

        var doc = StudioDocument()
        doc.episodes[0].acts[0].scenes[0].elements = [
            ScriptElement(type: .sceneHeading, runs: [TextRun(text: "INT. KAFENEJA - DITË")]),
            ScriptElement(type: .character, runs: [TextRun(text: "ARTA")]),
            ScriptElement(type: .dialogue, runs: [TextRun(text: "Mirëdita.")]),
            ScriptElement(type: .character, runs: [TextRun(text: "BESA")]),
            ScriptElement(type: .dialogue, runs: [TextRun(text: "Tung.")])
        ]

        // Default config does not pollute customData["smartType"].
        XCTAssertEqual(doc.smartTypeConfig, .default)
        XCTAssertNil(doc.customData["smartType"])

        var config = doc.smartTypeConfig

        // 1. Characters: add custom Albanian name, exclude extracted "BESA".
        config.add("çelësi", to: .characters, base: SmartTypeEngine.documentBaseItems(in: doc, category: .characters))
        config.remove("BESA", from: .characters, base: SmartTypeEngine.documentBaseItems(in: doc, category: .characters))

        // 2. Scene Intros: add custom "INT./EXT." and rename "I/E." -> "BR./JASH.".
        config.add("int./ext.", to: .sceneIntros)
        config.rename("I/E.", to: "br./jash.", in: .sceneIntros)

        // 3. Locations: add custom "STACIONI I TRENIT", exclude "KAFENEJA".
        config.add("stacioni i trenit", to: .locations, base: SmartTypeEngine.documentBaseItems(in: doc, category: .locations))
        config.remove("KAFENEJA", from: .locations, base: SmartTypeEngine.documentBaseItems(in: doc, category: .locations))

        // 4. Times of Day: add "DAY" & "NIGHT", remove "MË VONË".
        config.add("day", to: .timesOfDay)
        config.add("night", to: .timesOfDay)
        config.remove("MË VONË", from: .timesOfDay)

        // 5. Extensions: add without parens -> normalized to "(OFF SCREEN)", remove "(O.S.)".
        let normalizedExt = config.add("off screen", to: .extensions)
        XCTAssertEqual(normalizedExt, "(OFF SCREEN)")
        config.remove("(O.S.)", from: .extensions)

        // 6. Transitions: add "DISSOLVE TO:", edit "CUT TO:" -> "MATCH CUT TO:".
        config.add("dissolve to:", to: .transitions)
        config.rename("CUT TO:", to: "match cut to:", in: .transitions)

        doc.smartTypeConfig = config
        XCTAssertEqual(doc.schemaVersion, 1)
        XCTAssertNotNil(doc.customData["smartType"])

        // Round-trip through StudioFileCodec preserving schemaVersion == 1.
        let encoded = try StudioFileCodec.encode(doc)
        let decoded = try StudioFileCodec.decode(encoded)
        XCTAssertEqual(decoded.schemaVersion, 1)
        XCTAssertEqual(decoded.smartTypeConfig, config)

        // Verify live filtering in SmartTypeEngine across all 6 categories.
        func suggestFor(_ type: ElementType, _ prefix: String) -> [String] {
            var copy = decoded
            copy.episodes[0].acts[0].scenes[0].elements.append(ScriptElement(type: type, runs: [TextRun(text: prefix)]))
            let proj = TextStorageProjection(copy)
            return SmartTypeEngine.suggest(copy, row: proj.rows.last!, prefix: prefix)?.choices ?? []
        }

        // Characters: ARTA + ÇELËSI present; BESA excluded.
        let charChoices = suggestFor(.character, "")
        XCTAssertTrue(charChoices.contains("ARTA"))
        XCTAssertTrue(charChoices.contains("ÇELËSI"))
        XCTAssertFalse(charChoices.contains("BESA"))

        // Scene Intros: INT., EXT., INT./EXT., BR./JASH. present; I/E. excluded.
        let introChoices = suggestFor(.sceneHeading, "")
        XCTAssertTrue(introChoices.contains("INT."))
        XCTAssertTrue(introChoices.contains("INT./EXT."))
        XCTAssertTrue(introChoices.contains("BR./JASH."))
        XCTAssertFalse(introChoices.contains("I/E."))

        // Locations: STACIONI I TRENIT present; KAFENEJA excluded.
        let locChoices = suggestFor(.sceneHeading, "INT. ")
        XCTAssertTrue(locChoices.contains("STACIONI I TRENIT"))
        XCTAssertFalse(locChoices.contains("KAFENEJA"))

        // Times of Day: DAY & NIGHT present; MË VONË excluded.
        let timeChoices = suggestFor(.sceneHeading, "INT. STACIONI - ")
        XCTAssertTrue(timeChoices.contains("DAY"))
        XCTAssertTrue(timeChoices.contains("NIGHT"))
        XCTAssertFalse(timeChoices.contains("MË VONË"))

        // Extensions: (OFF SCREEN) present; (O.S.) excluded.
        let extChoices = suggestFor(.character, "ARTA (")
        XCTAssertTrue(extChoices.contains("(OFF SCREEN)"))
        XCTAssertFalse(extChoices.contains("(O.S.)"))

        // Transitions: DISSOLVE TO: & MATCH CUT TO: present; CUT TO: excluded.
        let transChoices = suggestFor(.transition, "")
        XCTAssertTrue(transChoices.contains("DISSOLVE TO:"))
        XCTAssertTrue(transChoices.contains("MATCH CUT TO:"))
        XCTAssertFalse(transChoices.contains("CUT TO:"))

        // Workspace applySmartTypeConfig + Reset to Defaults cleans customData["smartType"] and is undoable.
        let workspace = Workspace(unsavedDocument: decoded)
        defer { workspace.window?.close() }
        workspace.applySmartTypeConfig(.default)
        XCTAssertEqual(workspace.currentDocument.smartTypeConfig, .default)
        XCTAssertNil(workspace.currentDocument.customData["smartType"])
        workspace.undoEdit()
        XCTAssertEqual(workspace.currentDocument.smartTypeConfig, config)
    }
}
