import XCTest
import UniformTypeIdentifiers
@testable import Studio

final class FountainRoundTripTests: XCTestCase {
    func testFountainRoundTripTitlePageForcedElementsAndAlbanianUTF8() throws {
        var doc = StudioDocument()
        doc.titlePage = TitlePage(
            title: "Çelësi i Ëndrrave",
            episodeDraft: "Episodi 3 — Drafti i Dytë",
            basedOn: "Tregimi popullor i Çamërisë",
            author: "Besë Çoku",
            date: "2 Dhjetor 2026",
            contact: .init(
                location: "Shkodër, Shqipëri",
                email: "bese@1564.studio",
                phone: "+355 68 987 6543"
            )
        )

        var boldItalic = TextRun(text: "shkëndijë")
        boldItalic.isBold = true
        boldItalic.isItalic = true
        var underlined = TextRun(text: "dritës")
        underlined.isUnderline = true

        let scene1 = Scene(number: "1", heading: "INT. KULLA E ÇELIKUT - NATË", elements: [
            ScriptElement(type: .sceneHeading, runs: [TextRun(text: "INT. KUZHINA E ÇELËSIT - NATË")]),
            ScriptElement(type: .action, runs: [
                TextRun(text: "Një "),
                boldItalic,
                TextRun(text: " e "),
                underlined,
                TextRun(text: " ndriçon dhomën — s’lëviz askush.")
            ]),
            ScriptElement(type: .character, runs: [TextRun(text: "ËNDËRR (V.O.)")]),
            ScriptElement(type: .parenthetical, runs: [TextRun(text: "(qetë)")]),
            ScriptElement(type: .dialogue, runs: [TextRun(text: "Çfarë fshihet pas kësaj dere?")]),
            ScriptElement(type: .transition, runs: [TextRun(text: "FADE OUT.")])
        ])

        // Forced scene heading (non-standard prefix) and standard transition
        let scene2 = Scene(number: "2A", heading: "KUJTIM NGA FËMIJËRIA", elements: [
            ScriptElement(type: .sceneHeading, runs: [TextRun(text: "KUJTIM NGA FËMIJËRIA")]),
            ScriptElement(type: .action, runs: [TextRun(text: "INT. kjo fjali është veprim, jo titull skene.")]),
            ScriptElement(type: .transition, runs: [TextRun(text: "CUT TO:")])
        ])

        doc.episodes = [Episode(title: "Episodi 3", acts: [Act(title: "AKTI I", scenes: [scene1, scene2])])]

        let exportedText = try FountainExporter.exportString(doc)
        XCTAssertTrue(exportedText.contains("Title: Çelësi i Ëndrrave"))
        XCTAssertTrue(exportedText.contains("Episode/Draft: Episodi 3 — Drafti i Dytë"))
        XCTAssertTrue(exportedText.contains("Source: Tregimi popullor i Çamërisë"))
        XCTAssertTrue(exportedText.contains("Author: Besë Çoku"))
        XCTAssertTrue(exportedText.contains("Draft date: 2 Dhjetor 2026"))
        XCTAssertTrue(exportedText.contains("Contact:\n    Shkodër, Shqipëri\n    bese@1564.studio\n    +355 68 987 6543"))
        XCTAssertTrue(exportedText.contains(".KUJTIM NGA FËMIJËRIA #2A#"))
        XCTAssertTrue(exportedText.contains("> FADE OUT."))
        XCTAssertTrue(exportedText.contains("!INT. kjo fjali është veprim, jo titull skene."))

        let exportedData = try FountainExporter.export(doc)
        let imported = try FountainImporter.importWithReport(exportedData)
        XCTAssertNoThrow(try imported.document.validate())

        XCTAssertEqual(imported.document.titlePage, doc.titlePage)
        let importedActs = imported.document.episodes[0].acts
        XCTAssertEqual(importedActs.count, 1)
        XCTAssertEqual(importedActs[0].title, "AKTI I")
        XCTAssertEqual(importedActs[0].scenes.count, 2)
        XCTAssertEqual(importedActs[0].scenes[0].number, "1")
        XCTAssertEqual(importedActs[0].scenes[1].number, "2A")

        let s1 = importedActs[0].scenes[0].elements
        XCTAssertEqual(s1.map(\.type), [.sceneHeading, .action, .character, .parenthetical, .dialogue, .transition])
        XCTAssertEqual(s1[0].text, "INT. KUZHINA E ÇELËSIT - NATË")
        XCTAssertEqual(s1[1].text, "Një shkëndijë e dritës ndriçon dhomën — s’lëviz askush.")
        XCTAssertEqual(s1[1].runs[1].isBold, true)
        XCTAssertEqual(s1[1].runs[1].isItalic, true)
        XCTAssertEqual(s1[1].runs[3].isUnderline, true)
        XCTAssertEqual(s1[2].text, "ËNDËRR (V.O.)")
        XCTAssertEqual(s1[3].text, "(qetë)")
        XCTAssertEqual(s1[4].text, "Çfarë fshihet pas kësaj dere?")
        XCTAssertEqual(s1[5].text, "FADE OUT.")

        let s2 = importedActs[0].scenes[1].elements
        XCTAssertEqual(s2.map(\.type), [.sceneHeading, .action, .transition])
        XCTAssertEqual(s2[0].text, "KUJTIM NGA FËMIJËRIA")
        XCTAssertEqual(s2[1].text, "INT. kjo fjali është veprim, jo titull skene.")
        XCTAssertEqual(s2[2].text, "CUT TO:")
    }

    func testFountainForcedElementsNotesBoneyardAndCompatibilityReport() throws {
        // Includes NFD combining Albanian characters, forced elements, notes, boneyard, dual dialogue, page break, synopsis
        let script = """
        Title: Skenari i Prishtine\u{0308}s
        Author: Agim C\u{0327}ela
        Copyright: (c) 2026 1564 Studio

        /* Boneyard i fshehur
           që nuk duhet të shfaqet në skenar */

        # AKTI I
        ## Sekuenca e hapjes
        = Përmbledhja e skenës së parë

        .SKENA E HAPJES #10#

        Një natë e qetë. [[Kontrollo ndriçimin]]

        @McCLANE (NË TELEFON)
        (buzëqesh)
        Mirëmbrëma, Prishtinë!

        BESA ^
        Mirëmbrëma edhe ty!

        ===

        > FUND <

        ~Kënga e vjetër e qytetit

        > SHUARJE NË TË ZEZË.
        """

        let result = try FountainImporter.importWithReport(Data(script.utf8))
        let doc = result.document
        XCTAssertNoThrow(try doc.validate())

        // NFC check on title & author
        XCTAssertEqual(doc.titlePage.title, "Skenari i Prishtinës")
        XCTAssertEqual(doc.titlePage.author, "Agim Çela")

        let elements = doc.episodes[0].acts[0].scenes[0].elements
        XCTAssertEqual(doc.episodes[0].acts[0].scenes[0].number, "10")
        XCTAssertEqual(elements[0].type, .sceneHeading)
        XCTAssertEqual(elements[0].text, "SKENA E HAPJES")
        XCTAssertEqual(elements[1].type, .action)
        XCTAssertEqual(elements[1].text, "Një natë e qetë.")
        XCTAssertEqual(elements[2].type, .character)
        XCTAssertEqual(elements[2].text, "MCCLANE (NË TELEFON)")
        XCTAssertEqual(elements[3].type, .parenthetical)
        XCTAssertEqual(elements[4].type, .dialogue)
        XCTAssertEqual(elements[5].type, .character)
        XCTAssertEqual(elements[5].text, "BESA")
        XCTAssertEqual(elements[5].attributes["dualDialogue"], .bool(true))
        XCTAssertEqual(elements.last?.type, .transition)
        XCTAssertEqual(elements.last?.text, "SHUARJE NË TË ZEZË.")

        // Compatibility classification check
        XCTAssertTrue(result.report.retainedFeatures.contains("fountain.forcedSceneHeading"))
        XCTAssertTrue(result.report.retainedFeatures.contains("fountain.forcedCharacter"))
        XCTAssertTrue(result.report.retainedFeatures.contains("fountain.forcedTransition"))
        XCTAssertTrue(result.report.unsupportedFeatures.contains("fountain.boneyard"))
        XCTAssertTrue(result.report.unsupportedFeatures.contains("fountain.note"))
        XCTAssertTrue(result.report.unsupportedFeatures.contains("fountain.dualDialogue"))
        XCTAssertTrue(result.report.unsupportedFeatures.contains("fountain.pageBreak"))
        XCTAssertTrue(result.report.unsupportedFeatures.contains("fountain.synopsis"))
        XCTAssertTrue(result.report.unsupportedFeatures.contains("fountain.centeredText"))
        XCTAssertTrue(result.report.unsupportedFeatures.contains("fountain.lyrics"))

        // Custom title key preserved in customData["fountain"] and survives export
        let reExported = try FountainExporter.exportString(doc)
        XCTAssertTrue(reExported.contains("Copyright: (c) 2026 1564 Studio"))
    }

    func testFountainMalformedInputsHandleGracefully() throws {
        // 1. Empty document
        XCTAssertThrowsError(try FountainImporter.importDocument(Data())) { error in
            XCTAssertEqual(error as? FountainError, .emptyDocument)
        }

        // 2. Invalid UTF-8
        XCTAssertThrowsError(try FountainImporter.importDocument(Data([0xC3, 0x28, 0xFF]))) { error in
            XCTAssertEqual(error as? FountainError, .invalidUTF8)
        }

        // 3. Binary NUL bytes
        XCTAssertThrowsError(try FountainImporter.importDocument(Data([0x41, 0x00, 0x42]))) { error in
            guard case FountainError.malformedContent = error else {
                return XCTFail("Expected FountainError.malformedContent, got \(error)")
            }
        }

        // 4. Unclosed boneyard, unclosed note, unclosed emphasis, stray markers -> valid document, no crash.
        let messy = """
        .
        @
        >
        Tekst me **bold të pambyllur dhe [[shënim i pambyllur
        /* boneyard i pambyllur deri në fund
        """
        let result = try FountainImporter.importWithReport(Data(messy.utf8))
        XCTAssertNoThrow(try result.document.validate())
        XCTAssertFalse(result.report.warnings.isEmpty)

        // 5. Verify UTType extension mapping for NSOpenPanel/NSSavePanel.
        XCTAssertEqual(UTType.fountain.preferredFilenameExtension, "fountain")
    }
}
