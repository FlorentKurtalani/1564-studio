import XCTest
@testable import Studio

final class PersistenceTests: XCTestCase {
    func testAtomicSaveRecoveryAndReopen() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("draft.1564")
        let save = AutosaveCoordinator(file: url)
        var document = StudioDocument()
        document.titlePage.author = "Ëndrra Çela"
        document.customData = ["studio.test": .object(["list": .list([.string("ëçËÇ"), .null, .bool(true), .number(9007199254740993)])])]
        save.changed(document)
        try save.flush()
        XCTAssertEqual(try save.reopen(), document)
        let first = try Data(contentsOf: url)
        document.titlePage.title = "Natë"
        try save.journal.record(StudioFileCodec.encode(document))
        XCTAssertEqual(try Data(contentsOf: url), first)
        XCTAssertEqual(try AutosaveCoordinator(file: url).reopen(), document)
        XCTAssertNil(try save.journal.recover())
        XCTAssertEqual(try StudioFileCodec.decode(Data(contentsOf: url)), document)
        document.schemaVersion = 2
        XCTAssertThrowsError(try StudioFileCodec.decode(StudioFileCodec.encode(document)))
    }

    func testCorruptRecoveryQuarantinesAndFallsBackToPrimary() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("draft.1564")
        let save = AutosaveCoordinator(file: url)
        var document = StudioDocument()
        document.titlePage.title = "Skenari Kryesor"
        save.changed(document)
        try save.flush()

        try Data("{{{corrupt-json".utf8).write(to: save.journal.url, options: .atomic)
        let reopened = AutosaveCoordinator(file: url)
        let loaded = try reopened.reopen()
        XCTAssertEqual(loaded, document)
        XCTAssertNotNil(reopened.quarantinedRecoveryURL)
        XCTAssertFalse(FileManager.default.fileExists(atPath: save.journal.url.path))
        if let quarantine = reopened.quarantinedRecoveryURL {
            XCTAssertTrue(FileManager.default.fileExists(atPath: quarantine.path))
        }
    }

    func testValidateRejectsEmptyScenes() throws {
        var doc = StudioDocument()
        doc.episodes[0].acts[0].scenes.append(Scene(elements: []))
        XCTAssertThrowsError(try doc.validate())
        let healed = try StudioFileCodec.decode(StudioFileCodec.encode(doc))
        XCTAssertEqual(healed.episodes[0].acts[0].scenes.count, 1)
        XCTAssertNoThrow(try healed.validate())
    }
}
