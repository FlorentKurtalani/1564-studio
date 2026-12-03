import Foundation

struct SourceLine {
    let range: Range<Int>
    let original: String
    let normalized: String
}

enum UTF8Decoder {
    static func lines(_ data: Data) throws -> [SourceLine] {
        guard String(data: data, encoding: .utf8) != nil else { throw CocoaError(.fileReadInapplicableStringEncoding) }
        let bytes = Array(data)
        var result = [SourceLine](), start = 0
        while start < bytes.count {
            var end = start
            while end < bytes.count && bytes[end] != 10 && bytes[end] != 13 { end += 1 }
            let rawText = String(decoding: bytes[start..<end], as: UTF8.self)
            let stripped = start == 0 && rawText.hasPrefix("\u{FEFF}") ? String(rawText.dropFirst()) : rawText
            if end < bytes.count {
                let cr = bytes[end] == 13
                end += 1
                if cr && end < bytes.count && bytes[end] == 10 { end += 1 }
            }
            result.append(SourceLine(range: start..<end, original: String(decoding: bytes[start..<end], as: UTF8.self),
                                     normalized: stripped.precomposedStringWithCanonicalMapping.trimmingCharacters(in: .whitespaces)))
            start = end
        }
        return result
    }
}

enum LegacyToken { case scene(String), location(String), time(String), speaker(String), text(String) }
enum LineClassifier {
    static func classify(_ line: SourceLine) -> LegacyToken {
        let s = line.normalized
        if s.range(of: #"^SKENA\s+([0-9]+[A-Za-z]?|[IVXLCDM]+)\s*[:.\-]?$"#, options: [.regularExpression, .caseInsensitive]) != nil {
            return .scene(String(s.dropFirst(5)).trimmingCharacters(in: .whitespaces.union(.punctuationCharacters)))
        }
        if let colon = s.firstIndex(of: ":") {
            let value = String(s[s.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            switch Normalization.key(String(s[..<colon]).trimmingCharacters(in: .whitespaces)) {
            case "vendndodhja": return .location(value)
            case "koha": return .time(value)
            case "emri": return .speaker(value)
            default: break
            }
        }
        return .text(s)
    }
}
enum Confidence: String { case exact, contextual, ambiguous }
struct Transform {
    let sourceRange: Range<Int>
    let originalText: String
    let proposedElements: [ScriptElement]
    let confidence: Confidence
    let diagnostic: String?
    var number: String?
}
enum ContextualResolver {
    private static let posix = Locale(identifier: "en_US_POSIX")

    static func resolve(_ lines: [SourceLine]) -> [Transform] {
        var result = [Transform](), i = 0, dialogue = false
        while i < lines.count {
            let start = i, token = LineClassifier.classify(lines[i])
            i += 1
            var confidence = Confidence.exact, diagnostic: String?, number: String?
            var kind = ElementType.action, text = lines[start].normalized
            switch token {
            case .scene(let n):
                number = n; dialogue = false; kind = .sceneHeading
                var place = "", time = ""
                header: while i < lines.count {
                    var look = i
                    while look < lines.count, case .text(let blank) = LineClassifier.classify(lines[look]), blank.isEmpty {
                        look += 1
                    }
                    guard look < lines.count else { break header }
                    switch LineClassifier.classify(lines[look]) {
                    case .location(let value) where place.isEmpty:
                        place = value
                        i = look + 1
                    case .time(let value) where time.isEmpty:
                        time = value
                        i = look + 1
                    default: break header
                    }
                }
                text = place.uppercased(with: posix)
                if !FormatProfile.screenplayA4.intros.contains(where: { text.hasPrefix($0 + " ") }) {
                    confidence = .ambiguous; diagnostic = "Përcakto nëse skena është brenda apo jashtë."
                }
                if text.isEmpty { text = "SKENA " + n }
                if !time.isEmpty { text += " - " + time }
            case .speaker(let name) where !name.isEmpty:
                kind = .character; text = name; dialogue = true
            case .text(let content):
                if content.isEmpty { dialogue = false }
                kind = dialogue ? .dialogue : .action
                confidence = .contextual
                if !dialogue && !content.isEmpty && content != content.lowercased(with: posix) && content == content.uppercased(with: posix) {
                    confidence = .ambiguous; diagnostic = "Kontrollo nëse ky rresht është personazh."
                }
            default:
                dialogue = false; confidence = .ambiguous; diagnostic = "Kontrollo etiketën pa kontekst."
            }
            result.append(Transform(sourceRange: lines[start].range.lowerBound..<lines[i-1].range.upperBound,
                                    originalText: lines[start..<i].map(\.original).joined(),
                                    proposedElements: [ScriptElement(type: kind,runs: [TextRun(text: kind.normalize(text))])],
                                    confidence: confidence, diagnostic: diagnostic, number: number))
        }
        return result
    }
}
enum ScreenplayNormalizer {
    static func plan(_ data: Data) throws -> [Transform] { ContextualResolver.resolve(try UTF8Decoder.lines(data)) }
    static func scenes(_ records: [Transform]) -> [Scene] {
        var scenes = [Scene]()
        for item in records {
            if scenes.isEmpty || item.number != nil { scenes.append(Scene(number: item.number,elements: [])) }
            scenes[scenes.count-1].elements += item.proposedElements
        }
        return scenes
    }
}
