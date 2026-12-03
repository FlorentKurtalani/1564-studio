import XCTest
import UniformTypeIdentifiers
@testable import Studio

final class FDXRoundTripTests: XCTestCase {
    func testFDXRoundTripAlbanianSpecialCharsRunsAndTitlePage() throws {
        var doc = StudioDocument()
        doc.titlePage = TitlePage(
            title: "Ëndrra e Çelikut",
            episodeDraft: "Episodi 1 — Drafti i Parë",
            basedOn: "Romani «Kështjella» i Ismail Kadaresë",
            author: "Arta Çela & Dritëro Agolli",
            date: "2 Dhjetor 2026",
            contact: .init(
                location: "Prishtinë, Kosovë",
                email: "arta@1564.studio",
                phone: "+383 44 123 456"
            )
        )

        var boldRun = TextRun(text: "Çelësi i artë")
        boldRun.isBold = true
        var italicRun = TextRun(text: " shkëlqen")
        italicRun.isItalic = true
        var comboRun = TextRun(text: " <me forcë & dritë>")
        comboRun.isBold = true
        comboRun.isItalic = true
        comboRun.isUnderline = true

        let elements: [ScriptElement] = [
            ScriptElement(type: .sceneHeading, runs: [TextRun(text: "INT. KUZHINA E ÇELËSIT - NATË")]),
            ScriptElement(type: .action, runs: [
                TextRun(text: "Në tavolinë: "),
                boldRun,
                italicRun,
                comboRun,
                TextRun(text: " — s’ka zë.")
            ]),
            ScriptElement(type: .character, runs: [TextRun(text: "ËNDËRR ÇELA (NË TELEFON)")]),
            ScriptElement(type: .parenthetical, runs: [TextRun(text: "(me zë të ulët, i çuditur)")]),
            ScriptElement(type: .dialogue, runs: [
                TextRun(text: "A e sheh «Ç» dhe «ë» tek "),
                TextRun(text: "A & B < C > D", attributes: ["italic": .bool(true)]),
                TextRun(text: "?")
            ]),
            ScriptElement(type: .transition, runs: [TextRun(text: "PRERJE NË:")])
        ]

        doc.episodes = [
            Episode(title: "Episodi 1", acts: [
                Act(scenes: [
                    Scene(number: "12A", heading: "INT. KUZHINA E ÇELËSIT - NATË", elements: elements)
                ])
            ])
        ]

        let xmlData = try FDXExporter.export(doc)
        let xmlString = try XCTUnwrap(String(data: xmlData, encoding: .utf8))

        // Verify strict UTF-8 XML declaration and genuine XML escaping (no unescaped & / < / >).
        XCTAssertTrue(xmlString.contains("encoding=\"UTF-8\""))
        XCTAssertTrue(xmlString.contains("Ëndrra e Çelikut"))
        XCTAssertTrue(xmlString.contains("&amp;"))
        XCTAssertTrue(xmlString.contains("&lt;me forcë &amp; dritë&gt;"))
        XCTAssertTrue(xmlString.contains("s’ka zë."))

        // Verify parseability by native XMLDocument and full semantic round-trip.
        let imported = try FDXImporter.importWithReport(xmlData)
        XCTAssertNoThrow(try imported.document.validate())

        XCTAssertEqual(imported.document.titlePage, doc.titlePage)
        let outScenes = imported.document.episodes[0].acts[0].scenes
        XCTAssertEqual(outScenes.count, 1)
        XCTAssertEqual(outScenes[0].number, "12A")
        let outElements = outScenes[0].elements
        XCTAssertEqual(outElements.count, elements.count)

        for (lhs, rhs) in zip(outElements, elements) {
            XCTAssertEqual(lhs.type, rhs.type)
            XCTAssertEqual(lhs.text, rhs.text)
            XCTAssertEqual(lhs.runs.count, rhs.runs.count)
            for (lRun, rRun) in zip(lhs.runs, rhs.runs) {
                XCTAssertEqual(lRun.text, rRun.text)
                XCTAssertEqual(lRun.isBold, rRun.isBold)
                XCTAssertEqual(lRun.isItalic, rRun.isItalic)
                XCTAssertEqual(lRun.isUnderline, rRun.isUnderline)
            }
        }

        XCTAssertTrue(imported.report.retainedFeatures.contains("titlePage"))
        XCTAssertTrue(imported.report.retainedFeatures.contains("multipleTextRuns"))
        XCTAssertTrue(imported.report.retainedFeatures.contains("sceneNumber"))
        XCTAssertTrue(imported.report.retainedFeatures.contains("style:bold"))
        XCTAssertTrue(imported.report.retainedFeatures.contains("style:italic"))
        XCTAssertTrue(imported.report.retainedFeatures.contains("style:underline"))
    }

    func testFDXPreservesUnknownMetadataAndClassifiesCompatibility() throws {
        // Combining NFD Albanian letters: e + combining diaeresis (e\u{0308}), c + combining cedilla (c\u{0327})
        let sampleFDX = """
        <?xml version="1.0" encoding="UTF-8" standalone="no" ?>
        <FinalDraft DocumentType="Script" Template="No" Version="6" CustomVendor="FD13">
          <Content RevisionSet="Blue">
            <Paragraph Type="Scene Heading" Number="7B" Label="NightScene" Id="p-100">
              <SceneProperties Length="1 2/8" Page="1" Title="Skena e Natës"/>
              <Text>BRENDA. SHTE\u{0308}PIA E C\u{0327}ELËSIT - NATE\u{0308}</Text>
            </Paragraph>
            <Paragraph Type="Shot" Id="p-101">
              <Text Font="Courier Final Draft" Color="#FF0000" Style="Bold+Strikeout">AFËRSIM NË DRITARE</Text>
              <ScriptNote><Paragraph><Text>Shënim regjisorial</Text></Paragraph></ScriptNote>
            </Paragraph>
            <Paragraph>
              <DualDialogue>
                <Paragraph Type="Character"><Text>ARTA</Text></Paragraph>
                <Paragraph Type="Dialogue"><Text>Dëgjo!</Text></Paragraph>
                <Paragraph Type="Character"><Text>BESA</Text></Paragraph>
                <Paragraph Type="Dialogue"><Text>Po dëgjoj.</Text></Paragraph>
              </DualDialogue>
            </Paragraph>
          </Content>
          <TitlePage>
            <Content>
              <Paragraph Alignment="Center"><Text Style="Bold">NATA E GJATË</Text></Paragraph>
              <Paragraph Alignment="Center"><Text>Drafti 2</Text></Paragraph>
              <Paragraph Alignment="Center"><Text>Based on Tregimi i Vjetër</Text></Paragraph>
              <Paragraph Alignment="Center"><Text>Written by</Text></Paragraph>
              <Paragraph Alignment="Center"><Text>Ilir Çoku</Text></Paragraph>
              <Paragraph Alignment="Left"><Text>Tiranë</Text></Paragraph>
              <Paragraph Alignment="Left"><Text>ilir@example.com</Text></Paragraph>
              <Paragraph Alignment="Left"><Text>+355 69 123 4567</Text></Paragraph>
              <Paragraph Alignment="Right"><Text>12.12.2026</Text></Paragraph>
            </Content>
          </TitlePage>
          <PageLayout BackgroundColor="#FFFFFFFFFFFF" BottomMargin="72" TopMargin="72"/>
          <Watermarking Opacity="70" Text="KONFIDENCIALE"/>
        </FinalDraft>
        """

        let firstImport = try FDXImporter.importWithReport(Data(sampleFDX.utf8))
        let doc = firstImport.document
        XCTAssertNoThrow(try doc.validate())

        // Verify NFD combining forms normalized to NFC and uppercased cleanly.
        let heading = doc.episodes[0].acts[0].scenes[0].elements[0]
        XCTAssertEqual(heading.type, .sceneHeading)
        XCTAssertEqual(heading.text, "BRENDA. SHTËPIA E ÇELËSIT - NATË")
        XCTAssertEqual(heading.text, heading.text.precomposedStringWithCanonicalMapping)
        XCTAssertEqual(doc.episodes[0].acts[0].scenes[0].number, "7B")

        // Verify third-party TitlePage heuristic mapping.
        XCTAssertEqual(doc.titlePage.title, "NATA E GJATË")
        XCTAssertEqual(doc.titlePage.episodeDraft, "Drafti 2")
        XCTAssertEqual(doc.titlePage.basedOn, "Tregimi i Vjetër")
        XCTAssertEqual(doc.titlePage.author, "Ilir Çoku")
        XCTAssertEqual(doc.titlePage.contact.location, "Tiranë")
        XCTAssertEqual(doc.titlePage.contact.email, "ilir@example.com")
        XCTAssertEqual(doc.titlePage.contact.phone, "+355 69 123 4567")
        XCTAssertEqual(doc.titlePage.date, "12.12.2026")

        // Verify honest compatibility classification.
        XCTAssertTrue(firstImport.report.unsupportedFeatures.contains("fdx.elementType:Shot"))
        XCTAssertTrue(firstImport.report.unsupportedFeatures.contains("fdx.dualDialogue"))
        XCTAssertTrue(firstImport.report.retainedFeatures.contains("fdx.preservedNode:PageLayout"))
        XCTAssertTrue(firstImport.report.retainedFeatures.contains("fdx.preservedNode:Watermarking"))
        XCTAssertTrue(firstImport.report.retainedFeatures.contains("fdx.paragraphChild:SceneProperties"))
        XCTAssertTrue(firstImport.report.retainedFeatures.contains("fdx.paragraphChild:ScriptNote"))

        // Verify customData["fdx"] and element.sourceMetadata survived re-export -> re-import.
        XCTAssertNotNil(doc.customData["fdx"])
        XCTAssertNotNil(heading.sourceMetadata?["fdx"])

        let reExportedData = try FDXExporter.export(doc)
        let reExportedXML = try XCTUnwrap(String(data: reExportedData, encoding: .utf8))
        XCTAssertTrue(reExportedXML.contains("CustomVendor=\"FD13\""))
        XCTAssertTrue(reExportedXML.contains("RevisionSet=\"Blue\""))
        XCTAssertTrue(reExportedXML.contains("PageLayout"))
        XCTAssertTrue(reExportedXML.contains("Watermarking"))
        XCTAssertTrue(reExportedXML.contains("SceneProperties"))
        XCTAssertTrue(reExportedXML.contains("ScriptNote"))
        XCTAssertTrue(reExportedXML.contains("Label=\"NightScene\""))
        XCTAssertTrue(reExportedXML.contains("Font=\"Courier Final Draft\""))
        XCTAssertTrue(reExportedXML.contains("Bold+Strikeout"))

        let secondImport = try FDXImporter.importDocument(reExportedData)
        XCTAssertNoThrow(try secondImport.validate())
        XCTAssertEqual(secondImport.titlePage, doc.titlePage)
        XCTAssertEqual(secondImport.customData["fdx"], doc.customData["fdx"])
    }

    func testFDXMalformedXMLAndEdgeCasesHandleGracefully() throws {
        // 1. Malformed unclosed XML
        XCTAssertThrowsError(try FDXImporter.importDocument(Data("<FinalDraft><Content><Paragraph>".utf8))) { error in
            guard case FDXError.invalidXML = error else {
                return XCTFail("Expected FDXError.invalidXML, got \(error)")
            }
        }

        // 2. Wrong root element
        XCTAssertThrowsError(try FDXImporter.importDocument(Data("<html><body>Not FDX</body></html>".utf8))) { error in
            XCTAssertEqual(error as? FDXError, .unsupportedRootElement("html"))
        }

        // 3. Missing <Content>
        XCTAssertThrowsError(try FDXImporter.importDocument(Data("<FinalDraft DocumentType=\"Script\"></FinalDraft>".utf8))) { error in
            XCTAssertEqual(error as? FDXError, .missingContent)
        }

        // 4. Invalid UTF-8 bytes
        XCTAssertThrowsError(try FDXImporter.importDocument(Data([0xFF, 0xFE, 0x00, 0x3C]))) { error in
            XCTAssertEqual(error as? FDXError, .invalidUTF8)
        }

        // 5. Empty <Content> and embedded newlines inside <Text> both produce valid StudioDocuments.
        let emptyFDX = Data("<?xml version=\"1.0\" encoding=\"UTF-8\"?><FinalDraft><Content></Content></FinalDraft>".utf8)
        let emptyDoc = try FDXImporter.importDocument(emptyFDX)
        XCTAssertNoThrow(try emptyDoc.validate())

        let multilineFDX = Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <FinalDraft><Content>
          <Paragraph Type="Action"><Text>Rreshti 1\nRreshti 2</Text></Paragraph>
        </Content></FinalDraft>
        """.utf8)
        let multiDoc = try FDXImporter.importDocument(multilineFDX)
        XCTAssertNoThrow(try multiDoc.validate())
        XCTAssertEqual(multiDoc.episodes[0].acts[0].scenes[0].elements.map(\.text), ["Rreshti 1", "Rreshti 2"])

        // 6. Verify UTType extension mapping for NSOpenPanel/NSSavePanel.
        XCTAssertEqual(UTType.fdx.preferredFilenameExtension, "fdx")
    }
}
