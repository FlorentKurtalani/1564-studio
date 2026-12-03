import Foundation

public enum DevelopmentSection: String, CaseIterable, Codable, Equatable, Sendable {
    case logline
    case synopsis
    case stepOutline
    case treatment

    public var targetWordRange: ClosedRange<Int>? {
        switch self {
        case .logline: return 25...35
        case .synopsis: return 300...500
        case .stepOutline, .treatment: return nil
        }
    }

    public var targetWordMax: Int? {
        targetWordRange?.upperBound
    }
}

public struct DevelopmentPacket: Codable, Equatable, Sendable {
    public var logline: String
    public var synopsis: String
    public var stepOutline: String
    public var treatment: String
    public var includeInPDFExport: Bool

    public static let empty = DevelopmentPacket()

    public init(
        logline: String = "",
        synopsis: String = "",
        stepOutline: String = "",
        treatment: String = "",
        includeInPDFExport: Bool = false
    ) {
        self.logline = logline.precomposedStringWithCanonicalMapping
        self.synopsis = synopsis.precomposedStringWithCanonicalMapping
        self.stepOutline = stepOutline.precomposedStringWithCanonicalMapping
        self.treatment = treatment.precomposedStringWithCanonicalMapping
        self.includeInPDFExport = includeInPDFExport
    }

    public var isEmpty: Bool {
        !hasContent && !includeInPDFExport
    }

    public var hasContent: Bool {
        DevelopmentSection.allCases.contains {
            !text(for: $0).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    public func text(for section: DevelopmentSection) -> String {
        switch section {
        case .logline: return logline
        case .synopsis: return synopsis
        case .stepOutline: return stepOutline
        case .treatment: return treatment
        }
    }

    public mutating func setText(_ value: String, for section: DevelopmentSection) {
        let normalized = value.precomposedStringWithCanonicalMapping
        switch section {
        case .logline: logline = normalized
        case .synopsis: synopsis = normalized
        case .stepOutline: stepOutline = normalized
        case .treatment: treatment = normalized
        }
    }

    public static func wordCount(of text: String) -> Int {
        text.split(whereSeparator: { $0.isWhitespace || $0.isNewline })
            .filter { token in token.contains(where: { $0.isLetter || $0.isNumber }) }
            .count
    }

    public func wordCount(for section: DevelopmentSection) -> Int {
        Self.wordCount(of: text(for: section))
    }

    static let ownedJSONKeys: Set<String> = [
        "logline", "synopsis", "stepOutline", "treatment", "includeInPDFExport"
    ]

    func toJSONValue() -> JSONValue {
        .object([
            "logline": .string(logline.precomposedStringWithCanonicalMapping),
            "synopsis": .string(synopsis.precomposedStringWithCanonicalMapping),
            "stepOutline": .string(stepOutline.precomposedStringWithCanonicalMapping),
            "treatment": .string(treatment.precomposedStringWithCanonicalMapping),
            "includeInPDFExport": .bool(includeInPDFExport)
        ])
    }

    func mergedJSONValue(preserving existing: JSONValue?) -> JSONValue? {
        if isEmpty && !LosslessJSON.hasUnknownKeys(in: existing, ownedKeys: Self.ownedJSONKeys) {
            return nil
        }
        return LosslessJSON.mergeObject(existing: existing, ownedKeys: Self.ownedJSONKeys) { merged in
            merged["logline"] = .string(logline.precomposedStringWithCanonicalMapping)
            merged["synopsis"] = .string(synopsis.precomposedStringWithCanonicalMapping)
            merged["stepOutline"] = .string(stepOutline.precomposedStringWithCanonicalMapping)
            merged["treatment"] = .string(treatment.precomposedStringWithCanonicalMapping)
            merged["includeInPDFExport"] = .bool(includeInPDFExport)
        }
    }

    init(jsonValue: JSONValue?) {
        guard case .object(let dict) = jsonValue else {
            self = .empty
            return
        }
        func str(_ key: String) -> String {
            if case .string(let s) = dict[key] {
                return s.precomposedStringWithCanonicalMapping
            }
            return ""
        }
        let includePDF: Bool
        if case .bool(let b) = dict["includeInPDFExport"] {
            includePDF = b
        } else {
            includePDF = false
        }
        self.init(
            logline: str("logline"),
            synopsis: str("synopsis"),
            stepOutline: str("stepOutline"),
            treatment: str("treatment"),
            includeInPDFExport: includePDF
        )
    }
}

extension StudioDocument {
    static let developmentPacketCustomDataKey = "developmentPacket"

    var developmentPacket: DevelopmentPacket {
        get {
            DevelopmentPacket(jsonValue: customData[Self.developmentPacketCustomDataKey])
        }
        set {
            let normalized = DevelopmentPacket(
                logline: newValue.logline,
                synopsis: newValue.synopsis,
                stepOutline: newValue.stepOutline,
                treatment: newValue.treatment,
                includeInPDFExport: newValue.includeInPDFExport
            )
            if let merged = normalized.mergedJSONValue(preserving: customData[Self.developmentPacketCustomDataKey]) {
                customData[Self.developmentPacketCustomDataKey] = merged
            } else {
                customData.removeValue(forKey: Self.developmentPacketCustomDataKey)
            }
        }
    }
}
