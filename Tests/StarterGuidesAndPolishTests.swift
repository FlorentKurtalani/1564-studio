import AppKit
import XCTest
@testable import Studio

@MainActor
final class StarterGuidesAndPolishTests: XCTestCase {
    func testDefaultLanguageIsEnglishOnCleanUserDefaults() throws {
        let suiteName = "studio.1564.test.defaultLang.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        XCTAssertEqual(AppLanguage.load(from: defaults), .en)
        AppLanguage.save(.sq, to: defaults)
        XCTAssertEqual(AppLanguage.load(from: defaults), .sq)
        AppLanguage.save(.en, to: defaults)
        XCTAssertEqual(AppLanguage.load(from: defaults), .en)
    }

    func testAboutCopyAndCopyright() {
        XCTAssertEqual(
            AppStrings.aboutCredits(.en),
            "A studio for writing screenplays, stage plays, and literary works."
        )
        XCTAssertEqual(
            AppStrings.aboutCredits(.sq),
            "Studio për shkrimin e skenarit, dramës dhe veprave letrare."
        )
        XCTAssertEqual(AppStrings.aboutCopyright(.en), "© 2026 Florent Kurtalani · MIT License")
        XCTAssertEqual(AppStrings.aboutCopyright(.sq), "© 2026 Florent Kurtalani · MIT License")
    }

    func testStarterGuidePreferenceDefaultAndPersistence() throws {
        let suiteName = "studio.1564.test.starterGuide.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        XCTAssertFalse(StudioTemplatePreferences.loadIncludeStarterGuide(from: defaults))
        StudioTemplatePreferences.saveIncludeStarterGuide(true, to: defaults)
        XCTAssertTrue(StudioTemplatePreferences.loadIncludeStarterGuide(from: defaults))
        StudioTemplatePreferences.saveIncludeStarterGuide(false, to: defaults)
        XCTAssertFalse(StudioTemplatePreferences.loadIncludeStarterGuide(from: defaults))
    }

    func testEveryBuiltInTemplateStarterGuideInENAndSQAndBlankWhenOff() throws {
        _ = NSApplication.shared
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("1564-guides-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let controller = StudioDocumentController(
            recentStore: RecentDocumentsStore(defaults: UserDefaults(suiteName: "studio.1564.test.guides.\(UUID().uuidString)")!),
            templateStore: TemplateStore(directoryURL: tempDir.appendingPathComponent("Templates")),
            untitledRecoveryDirectory: tempDir.appendingPathComponent("Recovery")
        )

        for template in DocumentTemplate.builtIn {
            // 1. When OFF, every template opens completely blank.
            let blankWorkspace = try controller.createNewDocument(
                template: template,
                title: "",
                saveURL: nil,
                activateWindow: false,
                includeStarterGuide: false,
                language: .en
            )
            let blankElements = blankWorkspace.currentDocument.episodes[0].acts[0].scenes[0].elements
            XCTAssertEqual(blankElements.count, 1, "Template \(template.id) should have 1 blank element when OFF")
            XCTAssertTrue(blankElements[0].text.isEmpty, "Template \(template.id) should be blank when OFF")
            blankWorkspace.close()

            // 2. When ON, every template produces tailored non-empty NFC starter paragraphs in both EN and SQ.
            for lang in [AppLanguage.en, .sq] {
                let guidedWorkspace = try controller.createNewDocument(
                    template: template,
                    title: "",
                    saveURL: nil,
                    activateWindow: false,
                    includeStarterGuide: true,
                    language: lang
                )
                let guidedElements = guidedWorkspace.currentDocument.episodes[0].acts[0].scenes[0].elements
                XCTAssertGreaterThanOrEqual(guidedElements.count, 3, "Template \(template.id) (\(lang)) should contain starter guide paragraphs")
                for el in guidedElements {
                    XCTAssertFalse(el.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    XCTAssertEqual(
                        Array(el.text.utf8),
                        Array(el.text.precomposedStringWithCanonicalMapping.utf8),
                        "Starter guide text must be Unicode NFC"
                    )
                }
                try guidedWorkspace.currentDocument.validate()
                guidedWorkspace.close()
            }
        }

        // Spot-check exact openings for each template family in EN & SQ.
        XCTAssertEqual(TemplateStarterGuides.elements(for: .screenplay, language: .en).first?.text, "INT. WRITER'S ROOM - DAY")
        XCTAssertEqual(TemplateStarterGuides.elements(for: .screenplay, language: .sq).first?.text, "INT. DHOMA E SHKRIMTARIT - DITË")
        XCTAssertEqual(TemplateStarterGuides.elements(for: .stagePlayModern, language: .en).first?.text, "ACT I — SCENE 1")
        XCTAssertEqual(TemplateStarterGuides.elements(for: .stagePlayTraditional, language: .sq).first?.text, "AKTI I — SKENA 1")
        XCTAssertEqual(TemplateStarterGuides.elements(for: .novel, language: .en).first?.text, "CHAPTER ONE")
        XCTAssertEqual(TemplateStarterGuides.elements(for: .shortStory, language: .sq).first?.text, "KAPITULLI I PARË")
        XCTAssertEqual(TemplateStarterGuides.elements(for: .poetry, language: .en).first?.text, "UNTITLED POEM")
        XCTAssertEqual(TemplateStarterGuides.elements(for: .poetry, language: .sq).first?.text, "POEZI PA TITULL")
        XCTAssertEqual(TemplateStarterGuides.elements(for: .essay, language: .en).first?.text, "THE ART OF CLEAR WRITING")
        XCTAssertEqual(TemplateStarterGuides.elements(for: .essay, language: .sq).first?.text, "ARTI I SHKRIMIT TË QARTË")
    }

    func testWelcomeHubSidebarCleanWithoutLanguageToggleOrA4Suffix() throws {
        _ = NSApplication.shared
        let hub = NewProjectSheet()
        hub.showWelcomeHub { _ in }
        defer { hub.close() }

        let root = try XCTUnwrap(hub.window?.contentView)
        var allTextFields: [NSTextField] = []
        var allSegmentedControls: [NSSegmentedControl] = []

        func walk(_ view: NSView) {
            if let tf = view as? NSTextField { allTextFields.append(tf) }
            if let seg = view as? NSSegmentedControl { allSegmentedControls.append(seg) }
            for sub in view.subviews { walk(sub) }
        }
        walk(root)

        XCTAssertFalse(allTextFields.contains { $0.stringValue.contains("· A4") }, "Sidebar subtitle must not include · A4")
        XCTAssertTrue(allTextFields.contains { $0.stringValue == "v3.1" }, "Sidebar subtitle should show v3.1")
        // Only the category segmented control should remain (no SQ | EN segmented control in sidebar).
        XCTAssertEqual(allSegmentedControls.count, 1)
    }
}
