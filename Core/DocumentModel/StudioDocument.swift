import Foundation

enum JSONValue: Codable, Equatable, Sendable {
    case null, bool(Bool), number(Decimal), string(String), list([Self]), object([String: Self])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let n = try? c.decode(Decimal.self) { self = .number(n) }
        else if let s = try? c.decode(String.self) { self = .string(s) }
        else if let a = try? c.decode([Self].self) { self = .list(a) }
        else { self = .object(try c.decode([String: Self].self)) }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let b): try c.encode(b)
        case .number(let n): try c.encode(n)
        case .string(let s): try c.encode(s)
        case .list(let a): try c.encode(a)
        case .object(let d): try c.encode(d)
        }
    }
}

typealias Properties = [String: JSONValue]
enum FormatProfile: String, Codable { case screenplay, stagePlay }
enum ElementType: String, Codable, CaseIterable {
    case sceneHeading, action, character, parenthetical, dialogue, transition

    func normalize(_ text: String) -> String {
        let uppercase = self == .sceneHeading || self == .character || self == .transition
        let value = uppercase ? text.uppercased(with: Locale(identifier: "en_US_POSIX")) : text
        return value.precomposedStringWithCanonicalMapping
    }
}

struct TextRun: Codable, Equatable {
    var text: String
    var attributes: Properties = [:]
}

struct ScriptElement: Codable, Equatable {
    var id = UUID()
    var type: ElementType = .sceneHeading
    var runs = [TextRun(text: "")]
    var attributes: Properties = [:]
    var sourceMetadata: Properties?
    var text: String { runs.map(\.text).joined() }

    func slice(_ range: NSRange) -> [TextRun] {
        var offset = 0
        return runs.compactMap { run in
            let length = run.text.utf16.count
            defer { offset += length }
            let overlap = NSIntersectionRange(range, NSRange(location: offset, length: length))
            guard overlap.length > 0 else { return nil }
            let local = NSRange(location: overlap.location - offset, length: overlap.length)
            return TextRun(text: (run.text as NSString).substring(with: local), attributes: run.attributes)
        }
    }
}

struct Scene: Codable, Equatable {
    var id = UUID()
    var number: String?
    var heading: String?
    var elements = [ScriptElement()]
}
struct Act: Codable, Equatable { var id = UUID(); var title: String?; var scenes = [Scene()] }
struct Episode: Codable, Equatable { var id = UUID(); var title = "Episodi 1"; var acts = [Act()] }
struct TitlePage: Codable, Equatable {
    struct Contact: Codable, Equatable { var location: String?; var email: String?; var phone: String? }
    var title = ""
    var episodeDraft: String?
    var basedOn: String?
    var author = ""
    var date: String?
    var contact = Contact()
}
struct StudioDocument: Codable, Equatable {
    var schemaVersion = 1
    var documentID = UUID()
    var metadata: Properties = [:]
    var titlePage = TitlePage()
    var formatProfile = FormatProfile.screenplay
    var episodes = [Episode()]
    var customData: Properties = [:]
}
