import CryptoKit
import Foundation

struct LegacyAVMigrationArtifact: Equatable {
    let migratedDocument: StudioDocument
    let migratedRowCount: Int
    let originalBytesArchive: Data
    let archiveFileURL: URL?
    let originalSHA256: String
}

public struct AVScriptColumn: Codable, Equatable, Sendable, Identifiable {
    public static let visualsID = "visuals"
    public static let narrationID = "narration"
    public static let soundID = "sound"
    static let reservedNumberID = "av.number"
    private static let ownedJSONKeys: Set<String> = ["id", "title", "isVisible"]

    public var id: String
    public var title: String
    public var isVisible: Bool
    var unknownFields: [String: JSONValue] = [:]

    private enum CodingKeys: String, CodingKey {
        case id
        case title
        case isVisible
    }

    public init(id: String, title: String, isVisible: Bool = true) {
        self.id = id
        self.title = title.precomposedStringWithCanonicalMapping
        self.isVisible = isVisible
        self.unknownFields = [:]
    }

    func toJSONValue(preserving existing: JSONValue? = nil) -> JSONValue {
        LosslessJSON.mergeObject(
            existing: existing,
            unknownFields: unknownFields,
            ownedKeys: Self.ownedJSONKeys
        ) { merged in
            merged["id"] = .string(id)
            merged["title"] = .string(title.precomposedStringWithCanonicalMapping)
            merged["isVisible"] = .bool(isVisible)
        }
    }

    init?(jsonValue: JSONValue) {
        guard case .object(let dict) = jsonValue,
              case .string(let id) = dict["id"], !id.isEmpty,
              case .string(let title) = dict["title"] else {
            return nil
        }
        let visible: Bool
        if case .bool(let flag) = dict["isVisible"] {
            visible = flag
        } else {
            visible = true
        }
        self.init(id: id, title: title, isVisible: visible)
        self.unknownFields = LosslessJSON.unknownFields(in: dict, ownedKeys: Self.ownedJSONKeys)
    }
}

public struct AVScriptRow: Codable, Equatable, Sendable, Identifiable {
    private static let ownedJSONKeys: Set<String> = ["id", "cells", "visuals", "narration", "sound"]

    public var id: UUID
    public var cells: [String: String]
    var unknownFields: [String: JSONValue] = [:]
    var unknownCellFields: [String: JSONValue] = [:]

    public var visuals: String {
        get { text(for: AVScriptColumn.visualsID) }
        set { setText(newValue, for: AVScriptColumn.visualsID) }
    }

    public var narration: String {
        get { text(for: AVScriptColumn.narrationID) }
        set { setText(newValue, for: AVScriptColumn.narrationID) }
    }

    public var sound: String {
        get { text(for: AVScriptColumn.soundID) }
        set { setText(newValue, for: AVScriptColumn.soundID) }
    }

    private static func normalizeCellText(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .precomposedStringWithCanonicalMapping
    }

    public init(
        id: UUID = UUID(),
        visuals: String = "",
        narration: String = "",
        sound: String = ""
    ) {
        var initial: [String: String] = [:]
        let v = Self.normalizeCellText(visuals)
        let n = Self.normalizeCellText(narration)
        let s = Self.normalizeCellText(sound)
        if !v.isEmpty { initial[AVScriptColumn.visualsID] = v }
        if !n.isEmpty { initial[AVScriptColumn.narrationID] = n }
        if !s.isEmpty { initial[AVScriptColumn.soundID] = s }
        self.id = id
        self.cells = initial
    }

    public init(id: UUID = UUID(), cells: [String: String]) {
        self.id = id
        var normalized: [String: String] = [:]
        normalized.reserveCapacity(cells.count)
        for (key, value) in cells where !key.isEmpty && key != AVScriptColumn.reservedNumberID && key != "#" {
            let clean = Self.normalizeCellText(value)
            if !clean.isEmpty {
                normalized[key] = clean
            }
        }
        self.cells = normalized
    }

    public func text(for columnID: String) -> String {
        cells[columnID] ?? ""
    }

    public mutating func setText(_ value: String, for columnID: String) {
        guard !columnID.isEmpty, columnID != AVScriptColumn.reservedNumberID, columnID != "#" else { return }
        let nfc = Self.normalizeCellText(value)
        if nfc.isEmpty {
            cells.removeValue(forKey: columnID)
        } else {
            cells[columnID] = nfc
        }
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case cells
        case visuals
        case narration
        case sound
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedID = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        var merged: [String: String] = [:]
        if let v = try container.decodeIfPresent(String.self, forKey: .visuals), !v.isEmpty {
            merged[AVScriptColumn.visualsID] = v
        }
        if let n = try container.decodeIfPresent(String.self, forKey: .narration), !n.isEmpty {
            merged[AVScriptColumn.narrationID] = n
        }
        if let s = try container.decodeIfPresent(String.self, forKey: .sound), !s.isEmpty {
            merged[AVScriptColumn.soundID] = s
        }
        if let decodedCells = try container.decodeIfPresent([String: String].self, forKey: .cells) {
            for (k, v) in decodedCells {
                if v.isEmpty {
                    merged.removeValue(forKey: k)
                } else {
                    merged[k] = v
                }
            }
        }
        self.init(id: decodedID, cells: merged)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(cells, forKey: .cells)
        try container.encode(visuals, forKey: .visuals)
        try container.encode(narration, forKey: .narration)
        try container.encode(sound, forKey: .sound)
    }

    func toJSONValue(preserving existing: JSONValue? = nil) -> JSONValue {
        LosslessJSON.mergeObject(
            existing: existing,
            unknownFields: unknownFields,
            ownedKeys: Self.ownedJSONKeys
        ) { merged in
            var cellValues: [String: JSONValue] = [:]
            if case .object(let existingCells) = merged["cells"] {
                for (key, value) in existingCells {
                    if case .string = value { continue }
                    cellValues[key] = value
                }
            }
            for (key, value) in unknownCellFields {
                cellValues[key] = value
            }
            cellValues.reserveCapacity(cellValues.count + cells.count)
            for (key, value) in cells where !value.isEmpty {
                cellValues[key] = .string(value.precomposedStringWithCanonicalMapping)
            }

            merged["id"] = .string(id.uuidString)
            merged["cells"] = .object(cellValues)
            merged["visuals"] = .string(visuals.precomposedStringWithCanonicalMapping)
            merged["narration"] = .string(narration.precomposedStringWithCanonicalMapping)
            merged["sound"] = .string(sound.precomposedStringWithCanonicalMapping)
        }
    }

    init?(jsonValue: JSONValue) {
        guard case .object(let dict) = jsonValue else { return nil }
        let parsedID: UUID
        if case .string(let rawID) = dict["id"], let uuid = UUID(uuidString: rawID) {
            parsedID = uuid
        } else {
            parsedID = UUID()
        }
        var merged: [String: String] = [:]
        var nonStringCells: [String: JSONValue] = [:]
        if case .string(let v) = dict["visuals"], !v.isEmpty {
            merged[AVScriptColumn.visualsID] = v
        }
        if case .string(let n) = dict["narration"], !n.isEmpty {
            merged[AVScriptColumn.narrationID] = n
        }
        if case .string(let s) = dict["sound"], !s.isEmpty {
            merged[AVScriptColumn.soundID] = s
        }
        if case .object(let cellsDict) = dict["cells"] {
            for (key, val) in cellsDict {
                if case .string(let str) = val {
                    if str.isEmpty {
                        merged.removeValue(forKey: key)
                    } else {
                        merged[key] = str
                    }
                } else {
                    nonStringCells[key] = val
                }
            }
        }
        self.init(id: parsedID, cells: merged)
        self.unknownFields = LosslessJSON.unknownFields(in: dict, ownedKeys: Self.ownedJSONKeys)
        self.unknownCellFields = nonStringCells
    }
}

public struct AVScriptTable: Codable, Equatable, Sendable {
    public static let minEditableColumns = 2
    public static let maxEditableColumns = 6
    public static let defaultBlankRowCount = 2
    private static let ownedJSONKeys: Set<String> = ["isTabularMode", "columns", "rows"]

    public var columns: [AVScriptColumn]
    public var rows: [AVScriptRow]
    public var isTabularMode: Bool
    var unknownFields: [String: JSONValue] = [:]

    private enum CodingKeys: String, CodingKey {
        case columns
        case rows
        case isTabularMode
    }

    public init(
        columns: [AVScriptColumn] = AVScriptTable.defaultColumns(),
        rows: [AVScriptRow] = AVScriptTable.defaultBlankRows(),
        isTabularMode: Bool = true
    ) {
        self.columns = Self.normalizedColumns(columns)
        self.rows = Self.sanitizedRows(rows)
        self.isTabularMode = isTabularMode
        self.unknownFields = [:]
        enforceMinimumVisibleColumns()
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedColumns = try container.decodeIfPresent([AVScriptColumn].self, forKey: .columns) ?? Self.defaultColumns()
        let decodedRows = try container.decodeIfPresent([AVScriptRow].self, forKey: .rows) ?? Self.defaultBlankRows()
        let decodedTabular = try container.decodeIfPresent(Bool.self, forKey: .isTabularMode) ?? true
        self.init(columns: decodedColumns, rows: decodedRows, isTabularMode: decodedTabular)
    }

    public static let defaultVisualsTitle = "Visuals"
    public static let defaultNarrationTitle = "Narration"
    public static let defaultSoundTitle = "Sound / SFX"

    public static func defaultColumnTitle(number: Int) -> String {
        "Column \(number)"
    }

    public static func defaultColumns(
        visualsTitle: String = AVScriptTable.defaultVisualsTitle,
        narrationTitle: String = AVScriptTable.defaultNarrationTitle,
        soundTitle: String = AVScriptTable.defaultSoundTitle
    ) -> [AVScriptColumn] {
        [
            AVScriptColumn(id: AVScriptColumn.visualsID, title: visualsTitle, isVisible: true),
            AVScriptColumn(id: AVScriptColumn.narrationID, title: narrationTitle, isVisible: true),
            AVScriptColumn(id: AVScriptColumn.soundID, title: soundTitle, isVisible: true)
        ]
    }

    public static func defaultBlankRows() -> [AVScriptRow] {
        (0..<defaultBlankRowCount).map { _ in AVScriptRow() }
    }

    public var visibleColumns: [AVScriptColumn] {
        columns.filter(\.isVisible)
    }

    public var isThreeColumnLayout: Bool {
        visibleColumns.count >= 3
    }

    public var canAddColumn: Bool {
        visibleColumns.count < Self.maxEditableColumns
    }

    public var canDeleteColumn: Bool {
        visibleColumns.count > Self.minEditableColumns
    }

    public var canDeleteRow: Bool {
        rows.count > 1
    }

    public mutating func enforceMinimumVisibleColumns() {
        columns = Self.normalizedColumns(columns)
        if columns.filter(\.isVisible).count < Self.minEditableColumns {
            for idx in columns.indices where columns.filter(\.isVisible).count < Self.minEditableColumns {
                if !columns[idx].isVisible {
                    columns[idx].isVisible = true
                }
            }
        }
    }

    @discardableResult
    public mutating func addColumn(title: String? = nil, defaultTitle: String? = nil) -> AVScriptColumn? {
        guard visibleColumns.count < Self.maxEditableColumns else { return nil }
        // If legacy hidden columns occupy slots at the max cap, drop a hidden slot first.
        if columns.count >= Self.maxEditableColumns,
           let hiddenIdx = columns.lastIndex(where: { !$0.isVisible }) {
            columns.remove(at: hiddenIdx)
        }
        guard columns.count < Self.maxEditableColumns else { return nil }

        let rawTitle = title?.precomposedStringWithCanonicalMapping.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let fallbackTitle = defaultTitle?.precomposedStringWithCanonicalMapping.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let resolvedTitle: String
        if !rawTitle.isEmpty {
            resolvedTitle = rawTitle
        } else if !fallbackTitle.isEmpty {
            resolvedTitle = fallbackTitle
        } else {
            resolvedTitle = Self.defaultColumnTitle(number: visibleColumns.count + 1)
        }
        let uniqueID = "col_\(UUID().uuidString.prefix(8).lowercased())"
        let column = AVScriptColumn(id: uniqueID, title: resolvedTitle, isVisible: true)
        columns.append(column)
        return column
    }

    @discardableResult
    public mutating func deleteColumn(at visibleIndex: Int) -> Bool {
        let visible = visibleColumns
        guard visible.count > Self.minEditableColumns,
              visible.indices.contains(visibleIndex) else {
            return false
        }
        let targetID = visible[visibleIndex].id
        guard let rawIdx = columns.firstIndex(where: { $0.id == targetID }) else { return false }
        columns.remove(at: rawIdx)
        for rowIdx in rows.indices {
            rows[rowIdx].cells.removeValue(forKey: targetID)
        }
        enforceMinimumVisibleColumns()
        return true
    }

    @discardableResult
    public mutating func deleteColumn(id: String) -> Bool {
        guard let visibleIdx = visibleColumns.firstIndex(where: { $0.id == id }) else { return false }
        return deleteColumn(at: visibleIdx)
    }

    @discardableResult
    public mutating func addRow(at index: Int? = nil) -> Int {
        let insertAt = min(max(0, index ?? rows.count), rows.count)
        rows.insert(AVScriptRow(), at: insertAt)
        return insertAt
    }

    @discardableResult
    public mutating func deleteRow(at index: Int) -> Bool {
        guard rows.count > 1, rows.indices.contains(index) else { return false }
        rows.remove(at: index)
        return true
    }

    @discardableResult
    public mutating func setColumnVisibility(_ isVisible: Bool, for columnID: String) -> Bool {
        guard let idx = columns.firstIndex(where: { $0.id == columnID }) else { return false }
        if !isVisible && columns.filter(\.isVisible).count <= Self.minEditableColumns && columns[idx].isVisible {
            return false
        }
        if isVisible && !columns[idx].isVisible && columns.filter(\.isVisible).count >= Self.maxEditableColumns {
            return false
        }
        columns[idx].isVisible = isVisible
        enforceMinimumVisibleColumns()
        return true
    }

    public mutating func setThreeColumnLayout(_ threeColumns: Bool) {
        columns = Self.normalizedColumns(columns)
        for idx in columns.indices {
            if columns[idx].id == AVScriptColumn.soundID {
                columns[idx].isVisible = threeColumns
            } else if columns[idx].id == AVScriptColumn.visualsID || columns[idx].id == AVScriptColumn.narrationID {
                columns[idx].isVisible = true
            }
        }
        enforceMinimumVisibleColumns()
    }

    @discardableResult
    public mutating func renameColumn(id: String, to newTitle: String) -> Bool {
        let trimmed = newTitle.precomposedStringWithCanonicalMapping.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let idx = columns.firstIndex(where: { $0.id == id }) else { return false }
        guard columns[idx].title != trimmed else { return false }
        columns[idx].title = trimmed
        return true
    }

    private static func normalizedColumns(_ input: [AVScriptColumn]) -> [AVScriptColumn] {
        var seen = Set<String>()
        var result: [AVScriptColumn] = []
        for col in input {
            let trimmedID = col.id.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedID.isEmpty,
                  trimmedID != AVScriptColumn.reservedNumberID,
                  trimmedID != "#",
                  !seen.contains(trimmedID) else { continue }
            seen.insert(trimmedID)
            result.append(col)
            if result.count == maxEditableColumns { break }
        }
        if result.count < minEditableColumns {
            for fallback in defaultColumns() where !seen.contains(fallback.id) {
                seen.insert(fallback.id)
                result.append(fallback)
                if result.count >= minEditableColumns { break }
            }
        }
        return result
    }

    private static func sanitizedRows(_ input: [AVScriptRow]) -> [AVScriptRow] {
        guard !input.isEmpty else { return defaultBlankRows() }
        var seen = Set<UUID>()
        seen.reserveCapacity(input.count)
        return input.map { row in
            if seen.insert(row.id).inserted {
                return row
            }
            var uniqueRow = row
            var fresh = UUID()
            while !seen.insert(fresh).inserted {
                fresh = UUID()
            }
            uniqueRow.id = fresh
            return uniqueRow
        }
    }

    func toJSONValue(preserving existing: JSONValue? = nil) -> JSONValue {
        LosslessJSON.mergeObject(
            existing: existing,
            unknownFields: unknownFields,
            ownedKeys: Self.ownedJSONKeys
        ) { merged in
            var existingColsByID: [String: JSONValue] = [:]
            if case .list(let existingCols) = merged["columns"] {
                for colVal in existingCols {
                    if case .object(let dict) = colVal,
                       case .string(let id) = dict["id"],
                       existingColsByID[id] == nil {
                        existingColsByID[id] = colVal
                    }
                }
            }

            var existingRowsByID: [UUID: JSONValue] = [:]
            if case .list(let existingRows) = merged["rows"] {
                for rowVal in existingRows {
                    if case .object(let dict) = rowVal,
                       case .string(let rawID) = dict["id"],
                       let uuid = UUID(uuidString: rawID),
                       existingRowsByID[uuid] == nil {
                        existingRowsByID[uuid] = rowVal
                    }
                }
            }

            merged["isTabularMode"] = .bool(isTabularMode)
            merged["columns"] = .list(columns.map { $0.toJSONValue(preserving: existingColsByID[$0.id]) })
            merged["rows"] = .list(rows.map { $0.toJSONValue(preserving: existingRowsByID[$0.id]) })
        }
    }

    init?(jsonValue: JSONValue?) {
        guard case .object(let dict) = jsonValue else { return nil }
        let tabular: Bool
        if case .bool(let flag) = dict["isTabularMode"] {
            tabular = flag
        } else {
            tabular = true
        }
        let parsedColumns: [AVScriptColumn]
        if case .list(let colList) = dict["columns"] {
            let decoded = colList.compactMap { AVScriptColumn(jsonValue: $0) }
            parsedColumns = decoded.isEmpty ? Self.defaultColumns() : decoded
        } else {
            parsedColumns = Self.defaultColumns()
        }
        let parsedRows: [AVScriptRow]
        if case .list(let rowList) = dict["rows"] {
            let decoded = rowList.compactMap { AVScriptRow(jsonValue: $0) }
            parsedRows = decoded.isEmpty ? Self.defaultBlankRows() : decoded
        } else {
            parsedRows = Self.defaultBlankRows()
        }
        self.init(columns: parsedColumns, rows: parsedRows, isTabularMode: tabular)
        self.unknownFields = LosslessJSON.unknownFields(in: dict, ownedKeys: Self.ownedJSONKeys)
    }

    // MARK: - Single-Pass Legacy Row UUID Migration

    static func deterministicLegacyRowUUID(documentID: UUID, rowIndex: Int, collisionNonce: Int = 0) -> UUID {
        let seed = collisionNonce == 0
            ? "1564.av.row.v1|\(documentID.uuidString)|\(rowIndex)"
            : "1564.av.row.v1|\(documentID.uuidString)|\(rowIndex)|\(collisionNonce)"
        let digest = Array(SHA256.hash(data: Data(seed.utf8)))
        var b = Array(digest.prefix(16))
        b[6] = (b[6] & 0x0F) | 0x50
        b[8] = (b[8] & 0x3F) | 0x80
        return UUID(uuid: (
            b[0], b[1], b[2], b[3],
            b[4], b[5], b[6], b[7],
            b[8], b[9], b[10], b[11],
            b[12], b[13], b[14], b[15]
        ))
    }

    static func needsLegacyRowIDMigration(in customDataValue: JSONValue?) -> Bool {
        guard case .object(let tableDict) = customDataValue,
              case .list(let rawRows) = tableDict["rows"] else {
            return false
        }
        var seen = Set<UUID>()
        for rowVal in rawRows {
            guard case .object(let rowDict) = rowVal else { continue }
            guard case .string(let rawID) = rowDict["id"],
                  let uuid = UUID(uuidString: rawID),
                  seen.insert(uuid).inserted else {
                return true
            }
        }
        return false
    }

    /// Single-pass migration for legacy AV tables missing valid or unique row UUIDs.
    /// Archives the original input bytes (returned in the artifact and optionally persisted & SHA-256-verified
    /// in `archiveDirectory`), writes deterministic UUIDs once while preserving all unknown keys,
    /// and returns `nil` when all rows already carry valid unique UUIDs.
    static func migrateLegacyRowIDs(
        in rawDocumentData: Data,
        archiveTo archiveDirectory: URL? = nil,
        sourceFilename: String = "document.1564"
    ) throws -> LegacyAVMigrationArtifact? {
        var document = try StudioFileCodec.decode(rawDocumentData)
        guard needsLegacyRowIDMigration(in: document.customData[StudioDocument.avScriptTableCustomDataKey]),
              case .object(var tableDict) = document.customData[StudioDocument.avScriptTableCustomDataKey],
              case .list(let rawRows) = tableDict["rows"] else {
            return nil
        }

        let originalHash = StudioFileCodec.sha256Hex(rawDocumentData)
        let archiveURL: URL?
        if let archiveDirectory {
            let virtualSource = archiveDirectory.appendingPathComponent(sourceFilename)
            archiveURL = try AtomicDocumentWriter.archiveAndVerifyBytes(
                rawDocumentData,
                sourceURL: virtualSource,
                in: archiveDirectory,
                label: "legacy-av-archive"
            )
        } else {
            archiveURL = nil
        }

        var seen = Set<UUID>()
        var migratedCount = 0
        var updatedRows: [JSONValue] = []
        updatedRows.reserveCapacity(rawRows.count)

        for (index, rowVal) in rawRows.enumerated() {
            guard case .object(var rowDict) = rowVal else {
                updatedRows.append(rowVal)
                continue
            }
            if case .string(let rawID) = rowDict["id"],
               let existingUUID = UUID(uuidString: rawID),
               seen.insert(existingUUID).inserted {
                updatedRows.append(.object(rowDict))
            } else {
                var nonce = 0
                var generated = deterministicLegacyRowUUID(documentID: document.documentID, rowIndex: index, collisionNonce: nonce)
                while !seen.insert(generated).inserted {
                    nonce += 1
                    generated = deterministicLegacyRowUUID(documentID: document.documentID, rowIndex: index, collisionNonce: nonce)
                }
                rowDict["id"] = .string(generated.uuidString)
                updatedRows.append(.object(rowDict))
                migratedCount += 1
            }
        }

        tableDict["rows"] = .list(updatedRows)
        document.customData[StudioDocument.avScriptTableCustomDataKey] = .object(tableDict)

        return LegacyAVMigrationArtifact(
            migratedDocument: document,
            migratedRowCount: migratedCount,
            originalBytesArchive: rawDocumentData,
            archiveFileURL: archiveURL,
            originalSHA256: originalHash
        )
    }

    /// Migrates a legacy AV `.1564` file on disk in a single pass, archiving original bytes first
    /// and persisting the stabilized document via `AtomicDocumentWriter.writeGuarded(.matchingBase)`.
    @discardableResult
    static func migrateLegacyRowIDs(
        fileAt url: URL,
        archiveDirectory: URL? = nil
    ) throws -> LegacyAVMigrationArtifact? {
        let standardized = url.standardizedFileURL
        let rawData = try Data(contentsOf: standardized)
        let baseRev = try AtomicDocumentWriter.readRevision(
            of: standardized,
            precomputedHash: StudioFileCodec.sha256Hex(rawData)
        )
        guard let artifact = try migrateLegacyRowIDs(
            in: rawData,
            archiveTo: archiveDirectory ?? standardized.deletingLastPathComponent(),
            sourceFilename: standardized.lastPathComponent
        ) else {
            return nil
        }
        let encoded = try StudioFileCodec.encode(artifact.migratedDocument)
        _ = try AtomicDocumentWriter.writeGuarded(encoded, to: standardized, mode: .matchingBase(baseRev))
        return artifact
    }
}

extension StudioDocument {
    static let avScriptTableCustomDataKey = "avScriptTable"

    var avScriptTable: AVScriptTable? {
        get { AVScriptTable(jsonValue: customData[Self.avScriptTableCustomDataKey]) }
        set {
            if let newValue {
                let existing = customData[Self.avScriptTableCustomDataKey]
                customData[Self.avScriptTableCustomDataKey] = newValue.toJSONValue(preserving: existing)
            } else {
                customData.removeValue(forKey: Self.avScriptTableCustomDataKey)
            }
        }
    }

    var isTabularAVMode: Bool {
        avScriptTable?.isTabularMode == true
    }
}
