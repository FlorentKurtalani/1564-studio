import CoreText
import Foundation

struct PaginationParagraph: Equatable {
    let id: UUID
    let type: ElementType
    let text: String
    let scene: UUID
    init(_ element: ScriptElement, scene: UUID) {
        id = element.id
        type = element.type
        text = element.text
        self.scene = scene
    }
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id && lhs.scene == rhs.scene && lhs.type == rhs.type && lhs.text.utf16.elementsEqual(rhs.text.utf16)
    }

    static func episode(_ episode: Episode) -> [Self] {
        episode.acts.flatMap { act in
            act.scenes.flatMap { scene in scene.elements.map { Self($0, scene: scene.id) } }
        }
    }
}

struct LineFragment: Equatable {
    let range: NSRange
    let text: String
    let x: CGFloat
    var endsSentence: Bool {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        return trimmed.last(where: { !"\"'”’)]".contains($0) }).map { ".!?…".contains($0) } ?? false
    }
}

struct MeasuredBlock: Equatable {
    enum SplitPolicy: Equatable { case line, sentence, whole }
    let paragraphID: UUID
    let elementType: ElementType
    let lineFragments: [LineFragment]
    let spacing: CGFloat
    let spaceAfter: CGFloat
    let alignment: ElementAlignment
    let lineHeight: CGFloat
    let keepWithNext: Bool
    let splitPolicy: SplitPolicy
    var height: CGFloat { CGFloat(lineFragments.count) * lineHeight + spacing + spaceAfter }
    var splittable: Bool { splitPolicy != .whole }
}

enum LineMeasurer {
    static func attributed(_ text: String, font: CTFont = ElementMetrics.font, underline: Bool = false) -> NSAttributedString {
        var attrs: [NSAttributedString.Key: Any] = [NSAttributedString.Key(kCTFontAttributeName as String): font]
        if underline {
            attrs[NSAttributedString.Key(kCTUnderlineStyleAttributeName as String)] = CTUnderlineStyle.single.rawValue
        }
        return NSAttributedString(string: text, attributes: attrs)
    }

    static func measure(
        _ p: PaginationParagraph,
        profile: TypographyProfile = .a4Standard,
        layoutMode: LayoutMode = .screenplayA4
    ) -> MeasuredBlock {
        let metrics = ElementMetrics.for(p.type, layoutMode: layoutMode, typography: profile)
        let style = profile.resolved(for: p.type)
        let font = style.ctFont
        let lineHeight = ElementMetrics.lineHeight(for: style, lineHeightMultiple: metrics.lineHeightMultiple)
        let baseMaxWidth = metrics.right - metrics.left
        let displayText = style.formatText(p.text)
        let source = displayText as NSString
        let rawLength = (p.text as NSString).length
        let preserveExactRanges = source.length == rawLength
        let typesetter = CTTypesetterCreateWithAttributedString(attributed(displayText, font: font))
        var lines = [LineFragment]()
        var offset = 0
        while offset < source.length {
            let isFirstLine = lines.isEmpty
            let lineLeft = (isFirstLine && metrics.alignment == .left)
                ? (metrics.left + metrics.firstLineHeadIndent)
                : metrics.left
            let maxWidth = max(1, metrics.right - lineLeft)
            let suggested = CTTypesetterSuggestLineBreak(typesetter, offset, maxWidth)
            var count = suggested > 0 ? suggested : source.rangeOfComposedCharacterSequence(at: offset).length
            var line = CTTypesetterCreateLine(typesetter, CFRange(location: offset, length: count))
            var width = CTLineGetTypographicBounds(line, nil, nil, nil) - CTLineGetTrailingWhitespaceWidth(line)
            if width > maxWidth + 0.5 {
                let cluster = CTTypesetterSuggestClusterBreak(typesetter, offset, maxWidth)
                let fallback = cluster > 0 ? cluster : source.rangeOfComposedCharacterSequence(at: offset).length
                if fallback < count {
                    count = fallback
                    line = CTTypesetterCreateLine(typesetter, CFRange(location: offset, length: count))
                    width = CTLineGetTypographicBounds(line, nil, nil, nil) - CTLineGetTrailingWhitespaceWidth(line)
                }
            }
            let displayRange = NSRange(location: offset, length: count)
            let sourceRange: NSRange
            if preserveExactRanges {
                sourceRange = displayRange
            } else {
                let clampedLoc = min(offset, rawLength)
                sourceRange = NSRange(location: clampedLoc, length: min(count, rawLength - clampedLoc))
            }
            let lineX: CGFloat
            switch metrics.alignment {
            case .left:
                lineX = lineLeft
            case .center:
                lineX = max(metrics.left, metrics.left + (baseMaxWidth - width) / 2)
            case .right:
                lineX = max(metrics.left, metrics.right - width)
            }
            lines.append(LineFragment(range: sourceRange, text: source.substring(with: displayRange), x: lineX))
            offset += count
        }
        if lines.isEmpty {
            let emptyX = metrics.alignment == .left ? (metrics.left + metrics.firstLineHeadIndent) : metrics.left
            lines.append(LineFragment(range: NSRange(location: 0, length: 0), text: "", x: emptyX))
        }
        let splitPolicy: MeasuredBlock.SplitPolicy
        if layoutMode.isLiterary {
            splitPolicy = (p.type == .sceneHeading || p.type == .transition) ? .whole : .line
        } else {
            splitPolicy = p.type == .dialogue ? .sentence : p.type == .action ? .line : .whole
        }
        return MeasuredBlock(paragraphID: p.id,
                             elementType: p.type, lineFragments: lines, spacing: metrics.spaceBefore,
                             spaceAfter: metrics.spaceAfter, alignment: metrics.alignment,
                             lineHeight: lineHeight,
                             keepWithNext: p.type == .sceneHeading || p.type == .character,
                             splitPolicy: splitPolicy)
    }
}
