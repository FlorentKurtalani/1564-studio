import AppKit
import PDFKit
import XCTest
@testable import Studio

@MainActor
final class Milestone7DevelopmentAndBackupTests: XCTestCase {

    // MARK: - 1. Default Document Naming Uses Untitled / Pa titull (Never Manuscript)

    func testDefaultDocumentNamingUsesUntitledAndPaTitull() throws {
        _ = NSApplication.shared

        XCTAssertEqual(AppStrings.untitledDocument(.en), "Untitled")
        XCTAssertEqual(AppStrings.untitledDocument(.sq), "Pa titull")
        XCTAssertEqual(AppStrings.newProjectNamePlaceholder(.en), "Untitled")
        XCTAssertEqual(AppStrings.newProjectNamePlaceholder(.sq), "Pa titull")
        XCTAssertFalse(AppStrings.untitledDocument(.en).localizedCaseInsensitiveContains("Manuscript"))
        XCTAssertFalse(AppStrings.untitledDocument(.sq).localizedCaseInsensitiveContains("Manuskript"))

        let previousLanguage = AppLanguage.current
        defer { AppLanguage.current = previousLanguage }

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("1564-m7-naming-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let ws = Workspace(unsavedDocument: StudioDocument(), suggestedName: nil, hasUnsavedChanges: false, recoveryDirectory: dir)
        defer { ws.window?.close() }

        AppLanguage.current = .en
        XCTAssertEqual(ws.displayTitle, "Untitled")
        XCTAssertFalse(ws.displayTitle.localizedCaseInsensitiveContains("Manuscript"))

        AppLanguage.current = .sq
        XCTAssertEqual(ws.displayTitle, "Pa titull")
        XCTAssertFalse(ws.displayTitle.localizedCaseInsensitiveContains("Manuskript"))

        // Existing saved .1564 files keep their on-disk filename unaffected.
        let existingURL = dir.appendingPathComponent("ManuskriptiVjeter.1564")
        try AtomicDocumentWriter.write(StudioFileCodec.encode(StudioDocument()), to: existingURL)
        let savedWS = try Workspace(fileURL: existingURL)
        defer { savedWS.window?.close() }
        XCTAssertEqual(savedWS.displayTitle, "ManuskriptiVjeter")
    }

    // MARK: - 2. DevelopmentPacket Persistence in customData + A4 PDF Generation

    func testDevelopmentPacketPersistenceAndA4PDFGeneration() throws {
        var doc = StudioDocument()
        doc.titlePage = TitlePage(title: "Çelësi i Natës", author: "Arta Çela")
        let packet = DevelopmentPacket(
            logline: "Kur një arkiv i humbur rishfaqet në Tiranë, një restauratore e pagjumë duhet ta dekodojë përpara se një rrjet korrupsioni ta zhdukë përgjithmonë.",
            synopsis: "AKTI I: Arta zbulon një ditar të koduar me shënime për ëndrrat e qytetit.\n\nAKTI II: Ndërsa rreziku rritet, ajo bashkohet me Dritanin për të gjetur çelësin.\n\nAKTI III: Në përballjen finale ajo publikon të vërtetën dhe gjen paqen.",
            stepOutline: "1. INT. ARKIVI - NATË — Arta gjen dosjen e fshehur.\n2. EXT. BULEVARDI - DITË — Një figurë misterioze e ndjek.",
            treatment: "SEKUENCA 1\nShiu bie mbi xhamat e arkivit qendror. Arta hap kutinë e vjetër prej druri dhe nxjerr dorëshkrimin me njolla boje.",
            includeInPDFExport: true
        )
        doc.developmentPacket = packet

        // Verify schemaVersion == 1 and storage under customData["developmentPacket"].
        XCTAssertEqual(doc.schemaVersion, 1)
        XCTAssertNotNil(doc.customData["developmentPacket"])
        XCTAssertEqual(DevelopmentPacket.wordCount(of: packet.logline), 23)
        XCTAssertTrue(packet.hasContent)

        // Round-trip encode/decode through StudioFileCodec.
        let encoded = try StudioFileCodec.encode(doc)
        let decoded = try StudioFileCodec.decode(encoded)
        XCTAssertEqual(decoded.schemaVersion, 1)
        XCTAssertEqual(decoded.developmentPacket, packet)
        XCTAssertTrue(decoded.developmentPacket.includeInPDFExport)

        // Verify bilingual craft guides are non-empty for all 4 sections.
        for section in DevelopmentSection.allCases {
            XCTAssertFalse(AppStrings.devSectionGuide(section, .en).isEmpty)
            XCTAssertFalse(AppStrings.devSectionGuide(section, .sq).isEmpty)
        }
        XCTAssertTrue(AppStrings.devSectionGuide(.logline, .en).contains("[INCITING INCIDENT]"))
        XCTAssertTrue(AppStrings.devSectionGuide(.logline, .sq).contains("[NGJARJA NXITËSE]"))

        // Standalone Development Packet A4 PDF.
        let packetPDFData = try ScreenplayPDF.developmentPacketData(decoded.developmentPacket, titlePage: decoded.titlePage, language: .sq)
        let packetPDF = try XCTUnwrap(PDFDocument(data: packetPDFData))
        XCTAssertGreaterThanOrEqual(packetPDF.pageCount, 1)
        let firstPage = try XCTUnwrap(packetPDF.page(at: 0))
        let bounds = firstPage.bounds(for: .mediaBox)
        XCTAssertEqual(bounds.width, A4Geometry.width, accuracy: 0.5)
        XCTAssertEqual(bounds.height, A4Geometry.height, accuracy: 0.5)
        let extractedText = (0..<packetPDF.pageCount).compactMap { packetPDF.page(at: $0)?.string }.joined(separator: "\n")
        XCTAssertTrue(extractedText.contains("Çelësi i Natës"))
        XCTAssertTrue(extractedText.contains("LOGLINE"))
        XCTAssertTrue(extractedText.contains("SINOPSISI"))
        XCTAssertTrue(extractedText.contains("SKICA E SKENAVE"))
        XCTAssertTrue(extractedText.contains("TRAJTIMI"))

        // Integrated ScreenplayPDF with includeInPDFExport == true inserts packet pages cleanly.
        doc.episodes[0].acts[0].scenes[0].elements = [
            ScriptElement(type: .sceneHeading, runs: [TextRun(text: "INT. ARKIVI - NATË")]),
            ScriptElement(type: .action, runs: [TextRun(text: "Arta hap dosjen e vjetër.")])
        ]
        var cache = PaginationCache()
        let paginated = cache.update(PaginationParagraph.episode(doc.episodes[0]))
        let withoutPacketData = try ScreenplayPDF.data(paginated, titlePage: doc.titlePage, developmentPacket: nil)
        let withPacketData = try ScreenplayPDF.data(paginated, titlePage: doc.titlePage, developmentPacket: doc.developmentPacket, language: .sq)
        let pdfWithout = try XCTUnwrap(PDFDocument(data: withoutPacketData))
        let pdfWith = try XCTUnwrap(PDFDocument(data: withPacketData))
        XCTAssertGreaterThan(pdfWith.pageCount, pdfWithout.pageCount)

        // Clearing packet removes key from customData cleanly.
        doc.developmentPacket = .empty
        XCTAssertNil(doc.customData["developmentPacket"])
    }

    // MARK: - 3. CharacterStatistics Accuracy & Cast/Stats A4 PDF Page

    func testCharacterStatisticsNormalizationCountsPercentagesAndAlbanianNames() throws {
        func el(_ type: ElementType, _ text: String) -> ScriptElement {
            ScriptElement(type: type, runs: [TextRun(text: text)])
        }

        var doc = StudioDocument()
        doc.titlePage = TitlePage(title: "Kthimi i Çlirimit", author: "Autori")
        doc.episodes[0].acts[0].scenes[0].elements = [
            el(.sceneHeading, "INT. SHTËPIA E ÇLIRIMIT - DITË"),
            el(.character, "ÇLIRIM"),
            el(.dialogue, "Mirëmëngjes të gjithëve sot."), // 4 words, block 1
            el(.character, "ËNDRRA (V.O.)"),
            el(.dialogue, "Kjo është historia jonë."), // 4 words, block 1
            el(.character, "çlirim (CONT'D)"),
            el(.parenthetical, "(qetë)"),
            el(.dialogue, "Nisemi menjëherë."), // 2 words, block 2
            el(.sceneHeading, "EXT. BULEVARDI - NATË"),
            el(.character, "ÇLIRIM (O.S.)"),
            el(.dialogue, "A më dëgjon tani?"), // 4 words, block 3, line 1
            el(.dialogue, "Mos u ndal."), // 3 words, block 3, line 2
            el(.character, "DRITAN"),
            el(.dialogue, "Po, jam këtu.") // 3 words, block 1
        ]

        // Total words = ÇLIRIM(4+2+7=13) + ËNDRRA(4) + DRITAN(3) = 20 words.
        let report = CharacterStatistics.compute(for: doc)
        XCTAssertEqual(report.totalScenes, 2)
        XCTAssertEqual(report.totalDialogueBlocks, 5)
        XCTAssertEqual(report.totalDialogueWords, 20)
        XCTAssertEqual(report.characters.count, 3)

        // Sorted by dialogue prominence (wordCount desc): ÇLIRIM, ËNDRRA, DRITAN.
        let clirim = report.characters[0]
        XCTAssertEqual(clirim.name, "ÇLIRIM")
        XCTAssertEqual(clirim.scenesAppeared, 2)
        XCTAssertEqual(clirim.dialogueBlocks, 3)
        XCTAssertEqual(clirim.dialogueLines, 4) // 1 + 1 + 2 lines
        XCTAssertEqual(clirim.wordCount, 13)
        XCTAssertEqual(clirim.dialogueShare, 13.0 / 20.0, accuracy: 0.0001)

        let endrra = report.characters[1]
        XCTAssertEqual(endrra.name, "ËNDRRA")
        XCTAssertEqual(endrra.scenesAppeared, 1)
        XCTAssertEqual(endrra.dialogueBlocks, 1)
        XCTAssertEqual(endrra.dialogueLines, 1)
        XCTAssertEqual(endrra.wordCount, 4)
        XCTAssertEqual(endrra.dialogueShare, 4.0 / 20.0, accuracy: 0.0001)

        let dritan = report.characters[2]
        XCTAssertEqual(dritan.name, "DRITAN")
        XCTAssertEqual(dritan.scenesAppeared, 1)
        XCTAssertEqual(dritan.dialogueBlocks, 1)
        XCTAssertEqual(dritan.dialogueLines, 1)
        XCTAssertEqual(dritan.wordCount, 3)
        XCTAssertEqual(dritan.dialogueShare, 3.0 / 20.0, accuracy: 0.0001)

        // Verify CharacterStatsConfig persists in customData["characterStats"] and appends A4 Cast & Stats page when enabled.
        doc.characterStatsConfig = CharacterStatsConfig(includeInPDFExport: true)
        let decoded = try StudioFileCodec.decode(StudioFileCodec.encode(doc))
        XCTAssertTrue(decoded.characterStatsConfig.includeInPDFExport)

        var cache = PaginationCache()
        let paginated = cache.update(PaginationParagraph.episode(decoded.episodes[0]))
        let basePDF = try XCTUnwrap(PDFDocument(data: ScreenplayPDF.data(paginated, titlePage: decoded.titlePage)))
        let withStatsData = try ScreenplayPDF.data(
            paginated,
            titlePage: decoded.titlePage,
            characterStatistics: report,
            includeCharacterStats: true,
            language: .en
        )
        let withStatsPDF = try XCTUnwrap(PDFDocument(data: withStatsData))
        XCTAssertEqual(withStatsPDF.pageCount, basePDF.pageCount + 1)
        let lastPage = try XCTUnwrap(withStatsPDF.page(at: withStatsPDF.pageCount - 1))
        XCTAssertEqual(lastPage.bounds(for: .mediaBox).width, A4Geometry.width, accuracy: 0.5)
        let lastPageText = lastPage.string ?? ""
        XCTAssertTrue(lastPageText.contains("CAST & CHARACTER STATISTICS"))
        XCTAssertTrue(lastPageText.contains("ÇLIRIM"))
        XCTAssertTrue(lastPageText.contains("ËNDRRA"))
    }

    // MARK: - 4. RollingBackupCoordinator: Hash Guard, Real Edits & Exact FIFO Max-20 Retention

    func testRollingBackupHashGuardWritesOnEditAndEnforcesFIFOMax20() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("1564-m7-backups-\(UUID().uuidString)")
        let fallback = FileManager.default.temporaryDirectory.appendingPathComponent("1564-m7-backups-fb-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: root)
            try? FileManager.default.removeItem(at: fallback)
        }

        let coordinator = RollingBackupCoordinator(
            projectName: "Nata / e Çelësit",
            enabled: true,
            interval: 180,
            maxCopies: 20,
            primaryRootDirectory: root,
            fallbackRootDirectory: fallback
        )

        var doc = StudioDocument()
        doc.titlePage.title = "Nata e Çelësit"
        doc.episodes[0].acts[0].scenes[0].elements = [
            ScriptElement(type: .action, runs: [TextRun(text: "Version 1")])
        ]

        let baseDate = Date(timeIntervalSince1970: 1_796_200_000)

        // First write succeeds.
        let first = try coordinator.backupIfChanged(doc, projectName: "Nata / e Çelësit", date: baseDate)
        guard case .written(let firstURL) = first else {
            return XCTFail("Expected first backup to write, got \(first)")
        }
        let expectedFolder = RollingBackupCoordinator.projectFolderName(projectName: "Nata / e Çelësit", documentID: doc.documentID)
        XCTAssertTrue(FileManager.default.fileExists(atPath: firstURL.path))
        XCTAssertEqual(firstURL.pathExtension, "1564")
        XCTAssertEqual(firstURL.deletingLastPathComponent().lastPathComponent, expectedFolder)

        // Identical content hash MUST be skipped (no duplicate copy written).
        let duplicate = try coordinator.backupIfChanged(doc, projectName: "Nata / e Çelësit", date: baseDate.addingTimeInterval(180))
        XCTAssertEqual(duplicate, .skippedUnchanged)

        // Creating 22 more distinct edits (total 23 distinct backups) leaves exactly the 20 newest copies (versions 4...23).
        for version in 2...23 {
            doc.episodes[0].acts[0].scenes[0].elements = [
                ScriptElement(type: .action, runs: [TextRun(text: "Version \(version)")])
            ]
            let result = try coordinator.backupIfChanged(
                doc,
                projectName: "Nata / e Çelësit",
                date: baseDate.addingTimeInterval(TimeInterval(version * 180))
            )
            if case .written = result {
                // ok
            } else {
                XCTFail("Expected backup write for version \(version), got \(result)")
            }
        }

        let projectDir = root.appendingPathComponent(expectedFolder, isDirectory: true)
        let remaining = try FileManager.default.contentsOfDirectory(at: projectDir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "1564" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }

        XCTAssertEqual(remaining.count, 20)

        let texts = try remaining.map { url -> String in
            let loaded = try StudioFileCodec.decode(Data(contentsOf: url))
            return loaded.episodes[0].acts[0].scenes[0].elements[0].text
        }
        XCTAssertEqual(texts.first, "Version 4")
        XCTAssertEqual(texts.last, "Version 23")
        XCTAssertFalse(texts.contains("Version 1"))
        XCTAssertFalse(texts.contains("Version 2"))
        XCTAssertFalse(texts.contains("Version 3"))

        // Re-running on unchanged latest version is still skipped.
        let afterPruneUnchanged = try coordinator.backupIfChanged(doc, projectName: "Nata / e Çelësit", date: baseDate.addingTimeInterval(24 * 180))
        XCTAssertEqual(afterPruneUnchanged, .skippedUnchanged)

        // Verify disabled preference skips backups.
        coordinator.setEnabled(false)
        doc.episodes[0].acts[0].scenes[0].elements = [
            ScriptElement(type: .action, runs: [TextRun(text: "Version 24 while disabled")])
        ]
        let disabledResult = try coordinator.backupIfChanged(doc, projectName: "Nata / e Çelësit", date: baseDate.addingTimeInterval(25 * 180))
        XCTAssertEqual(disabledResult, .skippedDisabled)
    }
}
