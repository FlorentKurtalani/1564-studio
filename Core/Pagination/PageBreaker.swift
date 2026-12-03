import CoreGraphics
import CoreText
import Foundation

struct PageCursor: Equatable {
    var paragraph = 0
    var line = 0
    var continuation: String?
}
struct PageLine: Equatable {
    enum Kind: Equatable { case source(UUID, NSRange), more, continued }
    let kind: Kind
    let text: String
    let x: CGFloat
    let top: CGFloat
    let maxWidth: CGFloat
    let alignment: ElementAlignment
    let elementType: ElementType?
    let sceneNumber: String?

    init(kind: Kind, text: String, x: CGFloat, top: CGFloat, maxWidth: CGFloat,
         alignment: ElementAlignment = .left,
         elementType: ElementType? = nil, sceneNumber: String? = nil) {
        self.kind = kind
        self.text = text
        self.x = x
        self.top = top
        self.maxWidth = maxWidth
        self.alignment = alignment
        self.elementType = elementType
        self.sceneNumber = sceneNumber
    }
}
struct ScriptPage: Equatable {
    var start: PageCursor
    var end: PageCursor
    let style: String
    let lines: [PageLine]
}
struct PaginationResult: Equatable {
    let pages: [ScriptPage]
}

struct PageBreaker {
    let blocks: [MeasuredBlock]
    let speakers: [String]
    let profile: TypographyProfile
    let sceneNumbers: [UUID: String]
    let layoutMode: LayoutMode

    init(source: [PaginationParagraph], blocks: [MeasuredBlock],
         profile: TypographyProfile = .a4Standard,
         sceneNumbers: [UUID: String] = [:],
         layoutMode: LayoutMode = .screenplayA4) {
        self.blocks = blocks
        self.profile = profile
        self.sceneNumbers = sceneNumbers
        self.layoutMode = layoutMode
        var scene: UUID?
        var speaker = ""
        speakers = source.map { paragraph in
            if scene != paragraph.scene { scene = paragraph.scene; speaker = "" }
            if paragraph.type == .character { speaker = paragraph.text }
            return speaker
        }
    }

    func page(from start: PageCursor) -> ScriptPage {
        let moresStyle = profile.resolved(for: .moresAndContinueds)
        let moresLineHeight = ElementMetrics.lineHeight(for: moresStyle)
        var cursor = start
        var lines = [PageLine]()
        var y = A4Geometry.top
        let bottom = A4Geometry.height - A4Geometry.bottom
        if let cue = cursor.continuation {
            let charMetrics = ElementMetrics.for(.character, layoutMode: layoutMode, typography: profile)
            let formattedCue = moresStyle.formatText(cue)
            let charWidth = charMetrics.right - charMetrics.left
            let cueX: CGFloat
            if charMetrics.alignment == .center {
                let ctLine = CTLineCreateWithAttributedString(LineMeasurer.attributed(formattedCue, font: moresStyle.ctFont))
                let w = CGFloat(CTLineGetTypographicBounds(ctLine, nil, nil, nil) - CTLineGetTrailingWhitespaceWidth(ctLine))
                cueX = max(charMetrics.left, charMetrics.left + (charWidth - w) / 2)
            } else {
                cueX = charMetrics.left
            }
            lines.append(PageLine(kind: .continued, text: formattedCue, x: cueX, top: y,
                                  maxWidth: max(1, charMetrics.right - cueX), alignment: charMetrics.alignment))
            y += moresLineHeight
            cursor.continuation = nil
        }
        while cursor.paragraph < blocks.count {
            let i = cursor.paragraph
            let block = blocks[i]
            let lineHeight = block.lineHeight
            let count = block.lineFragments.count - cursor.line
            let dialogue = block.elementType == .dialogue && !layoutMode.isLiterary
            let spacing = cursor.line == 0 && !lines.isEmpty ? block.spacing : 0
            let available = Int((bottom - y - spacing) / lineHeight)
            if cursor.line == 0 && block.keepWithNext && !lines.isEmpty {
                let needed = block.height + followingHeight(i)
                if needed <= A4Geometry.bodyHeight && needed > bottom - y {
                    break
                }
            }
            let split = count > available
            if split && !block.splittable && !lines.isEmpty { break }
            let dialogueMoreReserve = dialogue ? max(1, Int((moresLineHeight / lineHeight).rounded(.up))) : 0
            let take = split ? ContinuationRules.splitCount(block, from: cursor.line, capacity: available - dialogueMoreReserve) : count
            guard take > 0 else { break }
            y += spacing
            let metrics = ElementMetrics.for(block.elementType, layoutMode: layoutMode, typography: profile)
            for offsetIdx in 0..<take {
                let fragmentIdx = cursor.line + offsetIdx
                let line = block.lineFragments[fragmentIdx]
                let number = (block.elementType == .sceneHeading && fragmentIdx == 0) ? sceneNumbers[block.paragraphID] : nil
                let lineMaxWidth = metrics.alignment == .center
                    ? max(1, metrics.right - metrics.left)
                    : max(1, metrics.right - line.x)
                lines.append(PageLine(kind: .source(block.paragraphID, line.range), text: line.text, x: line.x, top: y,
                                      maxWidth: lineMaxWidth, alignment: metrics.alignment,
                                      elementType: block.elementType, sceneNumber: number))
                y += lineHeight
            }
            if take == count {
                y += block.spaceAfter
                cursor.paragraph += 1
                cursor.line = 0
            } else {
                cursor.line += take
                if dialogue {
                    let parenMetrics = ElementMetrics.for(.parenthetical, layoutMode: layoutMode, typography: profile)
                    lines.append(PageLine(kind: .more, text: moresStyle.formatText(ContinuationRules.more), x: parenMetrics.left, top: y,
                                          maxWidth: parenMetrics.right - parenMetrics.left, alignment: parenMetrics.alignment))
                    cursor.continuation = moresStyle.formatText(ContinuationRules.cue(speakers[i]))
                }
                break
            }
        }
        return ScriptPage(start: start, end: cursor, style: ElementMetrics.fingerprint(layoutMode: layoutMode, typography: profile), lines: lines)
    }

    private func followingHeight(_ i: Int) -> CGFloat {
        var reserve: CGFloat = 0
        var steps = 0
        for index in (i + 1)..<blocks.count {
            steps += 1
            let block = blocks[index]
            let line = block.lineHeight
            if block.keepWithNext || !block.splittable {
                reserve += block.height
                if (block.keepWithNext || block.elementType == .parenthetical) && steps < 3 { continue }
            } else {
                let contentHeight = CGFloat(block.lineFragments.count) * line
                reserve += block.spacing + min(contentHeight, block.elementType == .dialogue ? 2 * line : line)
            }
            break
        }
        return reserve
    }
}
