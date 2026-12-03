import AppKit
import CoreText
import Foundation

public enum ElementAlignment: String, Codable, Equatable, Sendable {
    case left
    case center
    case right

    public var nsTextAlignment: NSTextAlignment {
        switch self {
        case .left: return .left
        case .center: return .center
        case .right: return .right
        }
    }
}

struct ElementMetrics: Equatable {
    static let lineHeight: CGFloat = 14
    static let sceneNumberLeftRightEdge: CGFloat = A4Geometry.left - 16
    static let sceneNumberRightLeftEdge: CGFloat = A4Geometry.right + 16
    static let sceneNumberMaxWidth: CGFloat = 46

    static func lineHeight(for style: ResolvedTypographyStyle, lineHeightMultiple: CGFloat = 1.0) -> CGFloat {
        let base: CGFloat
        if abs(style.fontSize - 12) < 0.01 {
            base = lineHeight
        } else {
            base = max(11, (style.fontSize * (lineHeight / 12.0)).rounded(.up))
        }
        if abs(lineHeightMultiple - 1.0) < 0.001 {
            return base
        }
        return (base * lineHeightMultiple).rounded(.up)
    }

    static let font: CTFont = {
        let prime = CTFontCreateWithName("Courier Prime" as CFString, 12, nil)
        return CTFontCopyFamilyName(prime) as String == "Courier Prime"
            ? prime : CTFontCreateWithName("Courier" as CFString, 12, nil)
    }()

    // Both preview and export reuse this fixed configuration.
    static let fingerprint = "a4-screenplay-v1:" + (CTFontCopyPostScriptName(font) as String)

    static func fingerprint(layoutMode: LayoutMode, typography: TypographyProfile) -> String {
        if layoutMode == .screenplayA4 {
            return typography.fingerprint
        }
        return "\(layoutMode.rawValue)|\(typography.fingerprint)"
    }

    let left: CGFloat
    let right: CGFloat
    let alignment: ElementAlignment
    let spaceBefore: CGFloat
    let spaceAfter: CGFloat
    let firstLineHeadIndent: CGFloat
    let lineHeightMultiple: CGFloat

    var spacing: CGFloat { spaceBefore }
    var rightAligned: Bool { alignment == .right }

    static func `for`(
        _ kind: ElementType,
        layoutMode: LayoutMode = .screenplayA4,
        typography: TypographyProfile = .a4Standard
    ) -> ElementMetrics {
        ElementMetrics(kind, layoutMode: layoutMode, typography: typography)
    }

    init(
        _ kind: ElementType,
        layoutMode: LayoutMode = .screenplayA4,
        typography: TypographyProfile = .a4Standard
    ) {
        _ = typography
        switch layoutMode {
        case .screenplayA4, .commercialA4, .documentaryA4:
            firstLineHeadIndent = 0
            lineHeightMultiple = 1.0
            switch kind {
            case .character:
                left = 256
                right = A4Geometry.right
                alignment = .left
                spaceBefore = 10
                spaceAfter = 0
            case .dialogue:
                left = 180
                right = A4Geometry.right - 48
                alignment = .left
                spaceBefore = 0
                spaceAfter = 0
            case .parenthetical:
                left = 216
                right = A4Geometry.right - 48
                alignment = .left
                spaceBefore = 0
                spaceAfter = 0
            case .transition:
                left = A4Geometry.left
                right = A4Geometry.right
                alignment = .right
                spaceBefore = 10
                spaceAfter = 0
            case .sceneHeading, .action:
                left = A4Geometry.left
                right = A4Geometry.right
                alignment = .left
                spaceBefore = 10
                spaceAfter = 0
            }

        case .stagePlayModernA4, .stagePlayTraditionalA4:
            firstLineHeadIndent = 0
            lineHeightMultiple = 1.0
            switch kind {
            case .sceneHeading:
                left = A4Geometry.left
                right = A4Geometry.right
                alignment = .center
                spaceBefore = 24
                spaceAfter = 12
            case .character:
                left = A4Geometry.left
                right = A4Geometry.right
                alignment = .center
                spaceBefore = 14
                spaceAfter = 0
            case .dialogue:
                left = A4Geometry.left
                right = A4Geometry.right
                alignment = .left
                spaceBefore = 0
                spaceAfter = 10
            case .action:
                left = 216
                right = A4Geometry.right
                alignment = .left
                spaceBefore = 10
                spaceAfter = 10
            case .parenthetical:
                left = 180
                right = 460
                alignment = .left
                spaceBefore = 0
                spaceAfter = 0
            case .transition:
                left = A4Geometry.left
                right = A4Geometry.right
                alignment = .center
                spaceBefore = 18
                spaceAfter = 12
            }

        case .proseA4:
            // 1" A4 margins (72pt left, 72pt right -> right = 523.276pt), 24pt first-line prose indent, 1.35x line height.
            switch kind {
            case .sceneHeading:
                left = A4Geometry.containerInset
                right = A4Geometry.right
                alignment = .center
                spaceBefore = 32
                spaceAfter = 18
                firstLineHeadIndent = 0
                lineHeightMultiple = 1.35
            case .action:
                left = A4Geometry.containerInset
                right = A4Geometry.right
                alignment = .left
                spaceBefore = 0
                spaceAfter = 4
                firstLineHeadIndent = 24
                lineHeightMultiple = 1.35
            case .character:
                left = A4Geometry.containerInset
                right = A4Geometry.right
                alignment = .left
                spaceBefore = 18
                spaceAfter = 6
                firstLineHeadIndent = 0
                lineHeightMultiple = 1.35
            case .parenthetical:
                left = 108
                right = A4Geometry.right - 36
                alignment = .left
                spaceBefore = 8
                spaceAfter = 10
                firstLineHeadIndent = 0
                lineHeightMultiple = 1.30
            case .dialogue:
                left = 108
                right = A4Geometry.right - 36
                alignment = .left
                spaceBefore = 8
                spaceAfter = 8
                firstLineHeadIndent = 0
                lineHeightMultiple = 1.35
            case .transition:
                left = A4Geometry.containerInset
                right = A4Geometry.right
                alignment = .center
                spaceBefore = 16
                spaceAfter = 16
                firstLineHeadIndent = 0
                lineHeightMultiple = 1.35
            }

        case .poetryA4:
            // Generous poetry margins (126pt left, 108pt right), stanza spacing, zero first-line indent.
            let poetryLeft: CGFloat = 126
            let poetryRight: CGFloat = A4Geometry.width - 108
            firstLineHeadIndent = 0
            switch kind {
            case .sceneHeading:
                left = poetryLeft
                right = poetryRight
                alignment = .left
                spaceBefore = 24
                spaceAfter = 16
                lineHeightMultiple = 1.35
            case .action:
                left = poetryLeft
                right = poetryRight
                alignment = .left
                spaceBefore = 0
                spaceAfter = 10
                lineHeightMultiple = 1.35
            case .character:
                left = poetryLeft
                right = poetryRight
                alignment = .left
                spaceBefore = 4
                spaceAfter = 14
                lineHeightMultiple = 1.30
            case .parenthetical:
                left = 154
                right = poetryRight - 18
                alignment = .left
                spaceBefore = 8
                spaceAfter = 12
                lineHeightMultiple = 1.25
            case .dialogue:
                left = 154
                right = poetryRight
                alignment = .left
                spaceBefore = 6
                spaceAfter = 10
                lineHeightMultiple = 1.35
            case .transition:
                left = poetryLeft
                right = poetryRight
                alignment = .center
                spaceBefore = 14
                spaceAfter = 14
                lineHeightMultiple = 1.35
            }

        case .essayA4:
            // Clean 1" A4 margins, block paragraphs (no first-line indent), crisp headings & blockquotes.
            firstLineHeadIndent = 0
            switch kind {
            case .sceneHeading:
                left = A4Geometry.containerInset
                right = A4Geometry.right
                alignment = .left
                spaceBefore = 24
                spaceAfter = 10
                lineHeightMultiple = 1.30
            case .action:
                left = A4Geometry.containerInset
                right = A4Geometry.right
                alignment = .left
                spaceBefore = 0
                spaceAfter = 10
                lineHeightMultiple = 1.35
            case .character:
                left = A4Geometry.containerInset
                right = A4Geometry.right
                alignment = .left
                spaceBefore = 16
                spaceAfter = 6
                lineHeightMultiple = 1.30
            case .parenthetical:
                left = 96
                right = A4Geometry.right - 24
                alignment = .left
                spaceBefore = 4
                spaceAfter = 8
                lineHeightMultiple = 1.25
            case .dialogue:
                left = 108
                right = A4Geometry.right - 36
                alignment = .left
                spaceBefore = 10
                spaceAfter = 10
                lineHeightMultiple = 1.30
            case .transition:
                left = A4Geometry.containerInset
                right = A4Geometry.right
                alignment = .center
                spaceBefore = 14
                spaceAfter = 14
                lineHeightMultiple = 1.35
            }
        }
    }
}
