import Foundation

enum DocumentError: Error { case unsupportedVersion(Int), invalidStructure }

extension StudioDocument {
    func validate() throws {
        guard !episodes.isEmpty else { throw DocumentError.invalidStructure }
        var ids = Set<UUID>()
        for episode in episodes {
            guard !episode.acts.isEmpty else { throw DocumentError.invalidStructure }
            for act in episode.acts {
                guard !act.scenes.isEmpty else { throw DocumentError.invalidStructure }
                for scene in act.scenes {
                    guard !scene.elements.isEmpty else { throw DocumentError.invalidStructure }
                    for element in scene.elements {
                        guard ids.insert(element.id).inserted,
                              !element.text.contains("\n"), !element.text.contains("\r") else {
                            throw DocumentError.invalidStructure
                        }
                    }
                }
            }
        }
        guard !ids.isEmpty else { throw DocumentError.invalidStructure }
    }
}

enum DocumentMigration {
    private struct Header: Decodable { let schemaVersion: Int }

    static func decode(_ data: Data) throws -> StudioDocument {
        let decoder = JSONDecoder()
        let version = try decoder.decode(Header.self, from: data).schemaVersion
        guard version == 1 else { throw DocumentError.unsupportedVersion(version) }
        var document = try decoder.decode(StudioDocument.self, from: data)
        // Heal legacy v1 files that accumulated empty ghost scenes from earlier cross-scene deletions,
        // and normalize all decoded v1 text runs to Unicode NFC on load.
        for e in document.episodes.indices {
            for a in document.episodes[e].acts.indices.reversed() {
                document.episodes[e].acts[a].scenes.removeAll { $0.elements.isEmpty }
                if document.episodes[e].acts[a].scenes.isEmpty {
                    document.episodes[e].acts.remove(at: a)
                    continue
                }
                for s in document.episodes[e].acts[a].scenes.indices {
                    for el in document.episodes[e].acts[a].scenes[s].elements.indices {
                        for r in document.episodes[e].acts[a].scenes[s].elements[el].runs.indices {
                            let raw = document.episodes[e].acts[a].scenes[s].elements[el].runs[r].text
                            let nfc = raw.precomposedStringWithCanonicalMapping
                            if !raw.utf8.elementsEqual(nfc.utf8) {
                                document.episodes[e].acts[a].scenes[s].elements[el].runs[r].text = nfc
                            }
                        }
                    }
                }
            }
        }
        try document.validate()
        return document
    }
}
