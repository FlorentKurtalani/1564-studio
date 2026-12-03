import Foundation

public struct CharacterStatsConfig: Equatable, Codable, Sendable {
    public var includeInPDFExport: Bool

    public static let `default` = CharacterStatsConfig(includeInPDFExport: false)

    public init(includeInPDFExport: Bool = false) {
        self.includeInPDFExport = includeInPDFExport
    }

    func toJSONValue() -> JSONValue {
        .object([
            "includeInPDFExport": .bool(includeInPDFExport)
        ])
    }

    init(jsonValue: JSONValue?) {
        guard case .object(let dict) = jsonValue else {
            self = .default
            return
        }
        if case .bool(let b) = dict["includeInPDFExport"] {
            self.includeInPDFExport = b
        } else {
            self.includeInPDFExport = false
        }
    }
}

public struct CharacterStat: Equatable, Sendable {
    public let name: String
    public let scenesAppeared: Int
    public let dialogueBlocks: Int
    public let dialogueLines: Int
    public let wordCount: Int
    public let dialogueShare: Double

    public var percentageText: String {
        String(format: "%.1f%%", dialogueShare * 100.0)
    }
}

public struct CharacterStatisticsReport: Equatable, Sendable {
    public let characters: [CharacterStat]
    public let totalScenes: Int
    public let totalDialogueBlocks: Int
    public let totalDialogueWords: Int

    public static let empty = CharacterStatisticsReport(
        characters: [],
        totalScenes: 0,
        totalDialogueBlocks: 0,
        totalDialogueWords: 0
    )
}

enum CharacterStatistics {
    /// Normalizes a character cue by stripping extensions such as `(V.O.)`, `(O.S.)`, `(CONT'D)`,
    /// dual-dialogue markers (`^`), collapsing whitespace, uppercasing with `en_US_POSIX`, and enforcing NFC.
    static func normalizeCharacterName(_ raw: String) -> String {
        var cleaned = raw.precomposedStringWithCanonicalMapping
            .trimmingCharacters(in: .whitespacesAndNewlines)

        // Strip all parenthetical extension groups like "(V.O.)", "(O.S.)", "(CONT'D)".
        while let openRange = cleaned.range(of: "(") {
            if let closeRange = cleaned.range(of: ")", range: openRange.upperBound..<cleaned.endIndex) {
                cleaned.removeSubrange(openRange.lowerBound..<closeRange.upperBound)
            } else {
                // Unclosed trailing parenthesis: strip from '(' onward.
                cleaned.removeSubrange(openRange.lowerBound..<cleaned.endIndex)
                break
            }
        }

        // Remove Fountain dual-dialogue marker '^' or trailing punctuation noise.
        cleaned = cleaned.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "^")))

        // Collapse multiple internal spaces into single space.
        let collapsed = cleaned
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
            .joined(separator: " ")

        guard !collapsed.isEmpty else { return "" }
        return ElementType.character.normalize(collapsed)
    }

    static func compute(for document: StudioDocument, episodeIndex: Int? = nil) -> CharacterStatisticsReport {
        struct Accumulator {
            var scenes: Set<Int> = []
            var dialogueBlocks: Int = 0
            var dialogueLines: Int = 0
            var wordCount: Int = 0
        }

        let episodesToScan: [Episode]
        if let idx = episodeIndex, document.episodes.indices.contains(idx) {
            episodesToScan = [document.episodes[idx]]
        } else {
            episodesToScan = document.episodes
        }

        var statsByName: [String: Accumulator] = [:]
        var sceneCounter = 0
        var currentSceneID = 0
        var activeCharacter: String?
        var countedBlockForCurrentCue = false

        for episode in episodesToScan {
            activeCharacter = nil
            countedBlockForCurrentCue = false
            for act in episode.acts {
                for scene in act.scenes {
                    for element in scene.elements {
                        switch element.type {
                        case .sceneHeading:
                            activeCharacter = nil
                            countedBlockForCurrentCue = false
                            let trimmed = element.text.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !trimmed.isEmpty {
                                sceneCounter += 1
                                currentSceneID = sceneCounter
                            }

                        case .character:
                            let normalized = normalizeCharacterName(element.text)
                            if !normalized.isEmpty {
                                if currentSceneID == 0 {
                                    sceneCounter = 1
                                    currentSceneID = 1
                                }
                                activeCharacter = normalized
                                countedBlockForCurrentCue = false
                                var acc = statsByName[normalized] ?? Accumulator()
                                acc.scenes.insert(currentSceneID)
                                statsByName[normalized] = acc
                            } else {
                                activeCharacter = nil
                                countedBlockForCurrentCue = false
                            }

                        case .dialogue:
                            guard let speaker = activeCharacter else { continue }
                            let rawText = element.text.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !rawText.isEmpty else { continue }
                            var acc = statsByName[speaker] ?? Accumulator()
                            acc.scenes.insert(currentSceneID)
                            if !countedBlockForCurrentCue {
                                acc.dialogueBlocks += 1
                                countedBlockForCurrentCue = true
                            }
                            let lines = rawText
                                .components(separatedBy: .newlines)
                                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                                .filter { !$0.isEmpty }
                            acc.dialogueLines += max(1, lines.count)
                            acc.wordCount += DevelopmentPacket.wordCount(of: rawText)
                            statsByName[speaker] = acc

                        case .parenthetical:
                            // Keep activeCharacter intact for following dialogue lines.
                            continue

                        case .action, .transition:
                            activeCharacter = nil
                            countedBlockForCurrentCue = false
                        }
                    }
                }
            }
        }

        let totalBlocks = statsByName.values.reduce(0) { $0 + $1.dialogueBlocks }
        let totalWords = statsByName.values.reduce(0) { $0 + $1.wordCount }

        let sortedEntries = statsByName.sorted { lhs, rhs in
            if lhs.value.wordCount != rhs.value.wordCount {
                return lhs.value.wordCount > rhs.value.wordCount
            }
            if lhs.value.dialogueBlocks != rhs.value.dialogueBlocks {
                return lhs.value.dialogueBlocks > rhs.value.dialogueBlocks
            }
            if lhs.value.scenes.count != rhs.value.scenes.count {
                return lhs.value.scenes.count > rhs.value.scenes.count
            }
            return lhs.key < rhs.key
        }

        let characters = sortedEntries.map { name, acc -> CharacterStat in
            let share: Double
            if totalWords > 0 {
                share = Double(acc.wordCount) / Double(totalWords)
            } else if totalBlocks > 0 {
                share = Double(acc.dialogueBlocks) / Double(totalBlocks)
            } else {
                share = 0
            }
            return CharacterStat(
                name: name,
                scenesAppeared: acc.scenes.count,
                dialogueBlocks: acc.dialogueBlocks,
                dialogueLines: acc.dialogueLines,
                wordCount: acc.wordCount,
                dialogueShare: share
            )
        }

        return CharacterStatisticsReport(
            characters: characters,
            totalScenes: sceneCounter,
            totalDialogueBlocks: totalBlocks,
            totalDialogueWords: totalWords
        )
    }
}

extension StudioDocument {
    static let characterStatsCustomDataKey = "characterStats"

    var characterStatsConfig: CharacterStatsConfig {
        get {
            CharacterStatsConfig(jsonValue: customData[Self.characterStatsCustomDataKey])
        }
        set {
            if newValue == .default {
                customData.removeValue(forKey: Self.characterStatsCustomDataKey)
            } else {
                customData[Self.characterStatsCustomDataKey] = newValue.toJSONValue()
            }
        }
    }
}
