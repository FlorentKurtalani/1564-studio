import AppKit
import XCTest
@testable import Studio

@MainActor
final class MultiFileNavigatorTests: XCTestCase {
    private func makeIsolatedController() throws -> (StudioDocumentController, String, UserDefaults) {
        let suiteName = "studio.1564.test.m4a.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        let store = RecentDocumentsStore(defaults: defaults, postNotifications: false)
        let controller = StudioDocumentController(recentStore: store)
        return (controller, suiteName, defaults)
    }

    func testMultiFileOpenSaveAsRenameDuplicateAndRecentFiles() throws {
        _ = NSApplication.shared
        let (controller, suiteName, defaults) = try makeIsolatedController()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("1564-m4a-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let urlA = dir.appendingPathComponent("FilmA.1564")
        let urlB = dir.appendingPathComponent("SeriesB.1564")

        // Create two separate files simultaneously (Single Script and Series).
        let wsA = try controller.createNewDocument(kind: .singleScript, title: "Film A", saveURL: urlA, activateWindow: false)
        let wsB = try controller.createNewDocument(kind: .series, title: "Series B", saveURL: urlB, activateWindow: false)
        defer {
            wsA.window?.close()
            wsB.window?.close()
        }

        XCTAssertEqual(controller.workspaces.count, 2)
        XCTAssertEqual(wsA.fileURL, urlA.standardizedFileURL)
        XCTAssertEqual(wsB.fileURL, urlB.standardizedFileURL)
        XCTAssertFalse(Navigator.isSeries(wsA.currentDocument))
        XCTAssertTrue(Navigator.isSeries(wsB.currentDocument))

        // Re-opening an already open .1564 URL returns the same Workspace instead of duplicating.
        let wsAReopened = try controller.openFile(at: urlA, activateWindow: false)
        XCTAssertTrue(wsAReopened === wsA)
        XCTAssertEqual(controller.workspaces.count, 2)

        // Save As to a new custom path updates fileURL, writes valid .1564, and updates recents.
        let urlSaveAs = dir.appendingPathComponent("FilmA_Draft2.1564")
        try wsA.saveDocumentAs(to: urlSaveAs)
        XCTAssertEqual(wsA.fileURL, urlSaveAs.standardizedFileURL)
        XCTAssertEqual(wsA.displayTitle, "FilmA_Draft2")
        XCTAssertTrue(FileManager.default.fileExists(atPath: urlSaveAs.path))

        // Rename moves file on disk and updates recent list.
        try wsA.renameFileOnDisk(to: "FilmA_Final")
        let urlRenamed = dir.appendingPathComponent("FilmA_Final.1564").standardizedFileURL
        XCTAssertEqual(wsA.fileURL, urlRenamed)
        XCTAssertEqual(wsA.displayTitle, "FilmA_Final")
        XCTAssertTrue(FileManager.default.fileExists(atPath: urlRenamed.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: urlSaveAs.path))

        // Duplicate creates an independent copy with a new documentID.
        let wsDup = try controller.duplicate(document: wsA.currentDocument, sourceURL: wsA.fileURL, activateWindow: false)
        defer { wsDup.window?.close() }
        XCTAssertEqual(controller.workspaces.count, 3)
        XCTAssertNotEqual(wsDup.fileURL, wsA.fileURL)
        XCTAssertNotEqual(wsDup.currentDocument.documentID, wsA.currentDocument.documentID)
        XCTAssertTrue(FileManager.default.fileExists(atPath: try XCTUnwrap(wsDup.fileURL).path))

        // Verify RecentDocumentsStore max 10 cap, deduplication, and lastActiveURL pruning.
        let store = controller.recentStore
        store.clear()
        XCTAssertEqual(store.recentURLs(), [])
        for i in 1...12 {
            let path = dir.appendingPathComponent("Doc\(i).1564")
            try AtomicDocumentWriter.write(StudioFileCodec.encode(StudioDocument()), to: path)
            store.record(path)
        }
        let recents = store.recentURLs()
        XCTAssertEqual(recents.count, RecentDocumentsStore.maxItems)
        XCTAssertEqual(recents.first?.lastPathComponent, "Doc12.1564")
        XCTAssertEqual(recents.last?.lastPathComponent, "Doc3.1564")
        XCTAssertEqual(store.lastActiveURL()?.lastPathComponent, "Doc12.1564")

        // Removing the last active file on disk causes lastActiveURL() to return nil.
        try FileManager.default.removeItem(at: dir.appendingPathComponent("Doc12.1564"))
        XCTAssertNil(store.lastActiveURL())
    }

    func testAutoSceneExtractionSingleScriptVsSeriesAndNavigation() {
        _ = NSApplication.shared
        func el(_ type: ElementType, _ text: String) -> ScriptElement {
            ScriptElement(type: type, runs: [TextRun(text: text)])
        }

        // Single Script: 1 episode, 1 act, 1 Scene container holding 3 scene headings + blank heading + action/dialogue.
        var single = StudioDocument()
        single.titlePage.title = "Nata e Tiranës"
        single.episodes[0].acts[0].scenes[0].elements = [
            el(.sceneHeading, "INT. KAFENEJA - DITË"),
            el(.action, "Arta ulet pranë dritares."),
            el(.sceneHeading, "   "),
            el(.sceneHeading, "EXT. BULEVARDI - PASDITE"),
            el(.character, "ARTA"),
            el(.dialogue, "Po nisemi."),
            el(.sceneHeading, "INT. SHTËPIA - NATË")
        ]

        XCTAssertFalse(Navigator.isSeries(single))
        let singleScenes = Navigator.extractScenes(in: single, episodeIndex: 0)
        XCTAssertEqual(singleScenes.map(\.title), [
            "INT. KAFENEJA - DITË",
            "EXT. BULEVARDI - PASDITE",
            "INT. SHTËPIA - NATË"
        ])
        XCTAssertEqual(singleScenes.map(\.elementIndex), [0, 3, 6])

        // Tree hides redundant Episode/Act wrappers: scenes are direct children of root project node.
        let singleTree = Navigator.buildTree(document: single, rootTitle: "Nata e Tiranës", language: .sq)
        XCTAssertEqual(singleTree.kind, .project)
        XCTAssertEqual(singleTree.children.count, 3)
        XCTAssertTrue(singleTree.children.allSatisfy { $0.kind == .scene })

        // Verify clicking/navigating to the 2nd auto-detected scene heading jumps to row 3.
        let textView = ScreenplayTextView(document: single)
        let secondScene = singleScenes[1]
        textView.adapter.navigate(
            episode: secondScene.episode,
            act: secondScene.act,
            scene: secondScene.scene,
            elementIndex: secondScene.elementIndex,
            focus: false
        )
        XCTAssertEqual(textView.selectedRange().location, textView.adapter.projection.rows[3].start)

        // Series: multiple episodes show Episodes under root with auto-detected scenes nested directly underneath.
        var series = single
        var ep2 = Episode(title: "Episodi 2")
        ep2.acts[0].scenes[0].elements = [
            el(.sceneHeading, "EXT. PORTI I DURRËSIT - AGIM"),
            el(.action, "Mjegull e dendur mbi det."),
            el(.sceneHeading, "INT. ANIJEN - MËNGJES")
        ]
        series.episodes.append(ep2)

        XCTAssertTrue(Navigator.isSeries(series))
        let seriesTree = Navigator.buildTree(document: series, rootTitle: "Seriali", language: .en)
        XCTAssertEqual(seriesTree.kind, .project)
        XCTAssertEqual(seriesTree.children.count, 2)
        XCTAssertEqual(seriesTree.children[0].kind, .episode)
        XCTAssertEqual(seriesTree.children[0].children.map(\.label), [
            "INT. KAFENEJA - DITË",
            "EXT. BULEVARDI - PASDITE",
            "INT. SHTËPIA - NATË"
        ])
        XCTAssertEqual(seriesTree.children[1].kind, .episode)
        XCTAssertEqual(seriesTree.children[1].label, "Episodi 2")
        XCTAssertEqual(seriesTree.children[1].children.map(\.label), [
            "EXT. PORTI I DURRËSIT - AGIM",
            "INT. ANIJEN - MËNGJES"
        ])
    }

    func testOpeningFDXFountainAndTextViaFileURLRouting() throws {
        _ = NSApplication.shared
        let (controller, suiteName, defaults) = try makeIsolatedController()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("1564-route-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        // 1. Route .fdx file
        var sourceDoc = StudioDocument()
        sourceDoc.titlePage.title = "Përballja"
        sourceDoc.titlePage.author = "Çlirim Dervishi"
        sourceDoc.episodes[0].acts[0].scenes[0].elements = [
            ScriptElement(type: .sceneHeading, runs: [TextRun(text: "INT. TEATRI - NATË")]),
            ScriptElement(type: .character, runs: [TextRun(text: "BESA")]),
            ScriptElement(type: .dialogue, runs: [TextRun(text: "Është koha.")])
        ]
        let fdxURL = dir.appendingPathComponent("Perballja.fdx")
        try FDXExporter.export(sourceDoc, episodeIndex: 0).write(to: fdxURL, options: .atomic)

        let fdxWS = try controller.openFile(at: fdxURL, activateWindow: false)
        defer { fdxWS.window?.close() }
        XCTAssertNil(fdxWS.fileURL)
        XCTAssertTrue(fdxWS.hasUnsavedChanges)
        XCTAssertEqual(Navigator.extractScenes(in: fdxWS.currentDocument, episodeIndex: 0).map(\.title), ["INT. TEATRI - NATË"])

        // Save imported .fdx workspace to a .1564 file.
        let savedFromFDX = dir.appendingPathComponent("PerballjaSaved.1564")
        try fdxWS.saveDocumentAs(to: savedFromFDX)
        XCTAssertEqual(fdxWS.fileURL, savedFromFDX.standardizedFileURL)
        XCTAssertFalse(fdxWS.hasUnsavedChanges)

        // 2. Route .fountain file
        let fountainText = """
        Title: Kthimi
        Author: Arta Çela

        INT. STACIONI - MËNGJES

        Treni ndalon ngadalë.

        ARTA
        Më në fund.
        """
        let fountainURL = dir.appendingPathComponent("Kthimi.fountain")
        try Data(fountainText.utf8).write(to: fountainURL, options: .atomic)

        let fountainWS = try controller.openFile(at: fountainURL, activateWindow: false)
        defer { fountainWS.window?.close() }
        XCTAssertNil(fountainWS.fileURL)
        XCTAssertTrue(fountainWS.hasUnsavedChanges)
        XCTAssertEqual(fountainWS.displayTitle, "Kthimi")
        XCTAssertEqual(Navigator.extractScenes(in: fountainWS.currentDocument, episodeIndex: 0).map(\.title), ["INT. STACIONI - MËNGJES"])

        // 3. Route .txt legacy Albanian file
        let txtSource = "SKENA 1\nVendndodhja: INT. KUZHINA\nKoha: Ditë\nEmri: Besa\nMirë se erdhe."
        let txtURL = dir.appendingPathComponent("DraftShqip.txt")
        try Data(txtSource.utf8).write(to: txtURL, options: .atomic)

        let txtWS = try controller.openFile(at: txtURL, activateWindow: false)
        defer { txtWS.window?.close() }
        XCTAssertNil(txtWS.fileURL)
        XCTAssertEqual(Navigator.extractScenes(in: txtWS.currentDocument, episodeIndex: 0).map(\.title), ["INT. KUZHINA - DITË"])

        // 4. Unsupported extension throws cleanly
        let badURL = dir.appendingPathComponent("unknown.xyz")
        try Data("hello".utf8).write(to: badURL, options: .atomic)
        XCTAssertThrowsError(try controller.openFile(at: badURL, activateWindow: false))
    }
}
