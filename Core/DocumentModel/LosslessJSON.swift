import Foundation

enum LosslessJSON {
    static func objectDictionary(_ value: JSONValue?) -> [String: JSONValue] {
        if case .object(let dict) = value {
            return dict
        }
        return [:]
    }

    static func unknownFields(in dict: [String: JSONValue], ownedKeys: Set<String>) -> [String: JSONValue] {
        var extras: [String: JSONValue] = [:]
        for (key, value) in dict where !ownedKeys.contains(key) {
            extras[key] = value
        }
        return extras
    }

    static func hasUnknownKeys(in value: JSONValue?, ownedKeys: Set<String>) -> Bool {
        guard case .object(let dict) = value else { return false }
        return dict.keys.contains { !ownedKeys.contains($0) }
    }

    /// Merges owned keys into an existing JSON object while preserving all unknown sibling keys
    /// and any carried `unknownFields`.
    static func mergeObject(
        existing: JSONValue?,
        unknownFields: [String: JSONValue] = [:],
        ownedKeys: Set<String>,
        applyOwned: (inout [String: JSONValue]) -> Void
    ) -> JSONValue {
        var merged = objectDictionary(existing)
        for (key, value) in unknownFields where !ownedKeys.contains(key) {
            merged[key] = value
        }
        applyOwned(&merged)
        return .object(merged)
    }
}
