import AppKit
import XCTest
@testable import Studio

@MainActor
final class FinalTrustAndPolishTests: XCTestCase {

    // MARK: - 1. Import Preserves DevelopmentPacket & Existing customData on Blank-Script Project

    func testImportPreservesDevelopmentPacketAndDoesNotOverwriteExistingCustomData() throws {
        _ = NSApplication.shared

        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("1564-trust-import-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        // Create a project with a blank script body, a non-empty DevelopmentPacket, and custom metadata.
        var existing = StudioDocument()
        let packet = DevelopmentPacket(
            logline: "Një shkrimtar mbron arkivin e tij nga humbja.",
            synopsis: "AKTI I: Një import nuk duhet të fshijë kurrë paketën e zhvillimit.",
            includeInPDFExport: true
        )
        existing.developmentPacket = packet
        existing.customData["authorNote"] = .string("keep-mine")
        existing.customData["fdx"] = .object(["custom": .string("existing-fdx")])
        let originalDocumentID = existing.documentID

        let workspace = Workspace(
            unsavedDocument: existing,
            suggestedName: "Untitled",
            hasUnsavedChanges: false,
            recoveryDirectory: dir
        )
        defer { workspace.window?.close() }

        // Prepare an imported document with overlapping & new customData keys.
        var imported = StudioDocument()
        imported.titlePage = TitlePage(title: "Skenari i Importuar", author: "Arta")
        imported.episodes[0].title = "Episodi i Importuar"
        imported.episodes[0].acts[0].scenes[0].elements = [
            ScriptElement(type: .sceneHeading, runs: [TextRun(text: "INT. ARKIVI - DITË")]),
            ScriptElement(type: .action, runs: [TextRun(text: "Arta hap dosjen.")])
        ]
        imported.customData["fdx"] = .object(["custom": .string("imported-overwrite-attempt")])
        imported.customData["importedOnly"] = .string("added-safely")

        var report = InterchangeReport()
        report.unsupportedFeatures.insert("fountain.pageBreak")

        workspace.applyImportedDocument(imported, report: report)

        let merged = workspace.currentDocument
        // Document identity, DevelopmentPacket, and existing customData MUST be preserved.
        XCTAssertEqual(merged.documentID, originalDocumentID)
        XCTAssertEqual(merged.developmentPacket, packet)
        XCTAssertEqual(merged.customData["authorNote"], .string("keep-mine"))
        XCTAssertEqual(merged.customData["fdx"], .object(["custom": .string("existing-fdx")]))
        // Missing keys from imported document are merged cleanly.
        XCTAssertEqual(merged.customData["importedOnly"], .string("added-safely"))
        // Imported script content replaces the empty placeholder episode without leaving a ghost blank episode.
        XCTAssertEqual(merged.episodes.count, 1)
        XCTAssertEqual(merged.episodes[0].acts[0].scenes[0].elements[0].text, "INT. ARKIVI - DITË")
        XCTAssertEqual(merged.titlePage.title, "Skenari i Importuar")
        XCTAssertEqual(merged.schemaVersion, 1)
    }

    // MARK: - 2. Per-Project Rolling Backup Isolation (Two Same-Named Untitled Projects)

    func testSameNamedUntitledProjectsKeepIsolated20CopyFIFOHistories() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("1564-trust-backups-\(UUID().uuidString)", isDirectory: true)
        let fallback = FileManager.default.temporaryDirectory
            .appendingPathComponent("1564-trust-backups-fb-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: root)
            try? FileManager.default.removeItem(at: fallback)
        }

        var docA = StudioDocument()
        docA.episodes[0].acts[0].scenes[0].elements = [
            ScriptElement(type: .action, runs: [TextRun(text: "Project A — Draft 1")])
        ]
        var docB = StudioDocument()
        docB.episodes[0].acts[0].scenes[0].elements = [
            ScriptElement(type: .action, runs: [TextRun(text: "Project B — Draft 1")])
        ]
        XCTAssertNotEqual(docA.documentID, docB.documentID)

        let folderA = RollingBackupCoordinator.projectFolderName(projectName: "Untitled", documentID: docA.documentID)
        let folderB = RollingBackupCoordinator.projectFolderName(projectName: "Untitled", documentID: docB.documentID)
        XCTAssertEqual(folderA, "Untitled-\(docA.documentID.uuidString)")
        XCTAssertEqual(folderB, "Untitled-\(docB.documentID.uuidString)")
        XCTAssertNotEqual(folderA, folderB)

        let coordA = RollingBackupCoordinator(
            projectName: "Untitled",
            initialDocument: docA,
            enabled: true,
            interval: 180,
            maxCopies: 20,
            primaryRootDirectory: root,
            fallbackRootDirectory: fallback
        )
        let coordB = RollingBackupCoordinator(
            projectName: "Untitled",
            initialDocument: docB,
            enabled: true,
            interval: 180,
            maxCopies: 20,
            primaryRootDirectory: root,
            fallbackRootDirectory: fallback
        )

        let baseDate = Date(timeIntervalSince1970: 1_796_300_000)

        // Write 3 backups for Project A.
        var lastAURL: URL?
        for i in 1...3 {
            docA.episodes[0].acts[0].scenes[0].elements = [
                ScriptElement(type: .action, runs: [TextRun(text: "Project A — v\(i)")])
            ]
            if case .written(let url) = try coordA.backupIfChanged(docA, projectName: "Untitled", date: baseDate.addingTimeInterval(TimeInterval(i * 180))) {
                lastAURL = url
            } else {
                XCTFail("Expected Project A backup \(i) to write")
            }
        }

        // Write 21 backups for Project B (triggering FIFO eviction in Project B's folder only).
        var lastBURL: URL?
        for i in 1...21 {
            docB.episodes[0].acts[0].scenes[0].elements = [
                ScriptElement(type: .action, runs: [TextRun(text: "Project B — v\(i)")])
            ]
            if case .written(let url) = try coordB.backupIfChanged(docB, projectName: "Untitled", date: baseDate.addingTimeInterval(TimeInterval((10 + i) * 180))) {
                lastBURL = url
            } else {
                XCTFail("Expected Project B backup \(i) to write")
            }
        }

        // Project A MUST retain all 3 of its backups untouched (0 evicted by Project B).
        let dirA = root.appendingPathComponent(folderA, isDirectory: true)
        let dirB = root.appendingPathComponent(folderB, isDirectory: true)
        let filesA = try FileManager.default.contentsOfDirectory(at: dirA, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "1564" }
        let filesB = try FileManager.default.contentsOfDirectory(at: dirB, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "1564" }

        XCTAssertEqual(filesA.count, 3)
        XCTAssertEqual(filesB.count, 20)
        XCTAssertEqual(
            coordA.latestBackupURL()?.resolvingSymlinksInPath().standardizedFileURL,
            lastAURL?.resolvingSymlinksInPath().standardizedFileURL
        )
        XCTAssertEqual(
            coordB.latestBackupURL()?.resolvingSymlinksInPath().standardizedFileURL,
            lastBURL?.resolvingSymlinksInPath().standardizedFileURL
        )
    }

    // MARK: - 3. Navigator Structure Revision Fast-Path & Last-Used Template Persistence

    func testNavigatorStructureFastPathAndLastTemplatePreference() throws {
        _ = NSApplication.shared

        var doc = StudioDocument()
        doc.episodes[0].acts[0].scenes[0].elements = [
            ScriptElement(type: .sceneHeading, runs: [TextRun(text: "INT. KAFENEJA - DITË")]),
            ScriptElement(type: .action, runs: [TextRun(text: "Arta hyn.")])
        ]
        let view = ScreenplayTextView(document: doc)
        let adapter = view.adapter
        let startStructureRev = adapter.structureRevision

        // Typing inside Action does NOT bump structureRevision (Navigator skips full scan).
        let actionEnd = adapter.projection.rows[1].end
        view.setSelectedRange(NSRange(location: actionEnd, length: 0))
        view.insertText(" Ajo ulet.", replacementRange: view.selectedRange())
        XCTAssertEqual(adapter.structureRevision, startStructureRev)

        // Editing a Scene Heading DOES bump structureRevision.
        let headingEnd = adapter.projection.rows[0].end
        view.setSelectedRange(NSRange(location: headingEnd, length: 0))
        view.insertText(" (VAZHDIM)", replacementRange: view.selectedRange())
        XCTAssertGreaterThan(adapter.structureRevision, startStructureRev)

        // Last-used template preference persists cleanly in UserDefaults.
        let suiteName = "studio.1564.test.lastTemplate.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        XCTAssertNil(StudioTemplatePreferences.loadLastTemplateID(from: defaults))
        StudioTemplatePreferences.saveLastTemplateID(DocumentTemplate.novel.id, to: defaults)
        XCTAssertEqual(StudioTemplatePreferences.loadLastTemplateID(from: defaults), DocumentTemplate.novel.id)
    }
}
