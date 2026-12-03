import Foundation

struct PaginationCache {
    private var paragraphs: [PaginationParagraph] = []
    private var measured: [UUID: (PaginationParagraph, MeasuredBlock)] = [:]
    private var speakers: [String] = []
    private var profile: TypographyProfile = .a4Standard
    private var sceneNumbers: [UUID: String] = [:]
    private var layoutMode: LayoutMode = .screenplayA4
    private(set) var result = PaginationResult(pages: [])
    private(set) var generatedPages = 0

    mutating func update(
        _ source: [PaginationParagraph],
        profile: TypographyProfile = .a4Standard,
        sceneNumbers: [UUID: String] = [:],
        layoutMode: LayoutMode = .screenplayA4
    ) -> PaginationResult {
        generatedPages = 0
        let profileChanged = profile != self.profile
        let numbersChanged = sceneNumbers != self.sceneNumbers
        let layoutChanged = layoutMode != self.layoutMode
        if !profileChanged && !numbersChanged && !layoutChanged && source == paragraphs && !result.pages.isEmpty { return result }
        if profileChanged || layoutChanged {
            measured.removeAll()
        }
        let resetAll = profileChanged || numbersChanged || layoutChanged
        let old = resetAll ? [] : result.pages
        let prefix = resetAll ? 0 : zip(paragraphs, source).prefix { $0 == $1 }.count
        let suffix = resetAll ? 0 : zip(paragraphs.dropFirst(prefix).reversed(), source.dropFirst(prefix).reversed()).prefix { $0 == $1 }.count
        let newSuffix = source.count - suffix
        let shift = source.count - paragraphs.count
        var nextMeasured: [UUID: (PaginationParagraph, MeasuredBlock)] = [:]
        let blocks = source.map { paragraph in
            let block = measured[paragraph.id].flatMap { $0.0 == paragraph ? $0.1 : nil }
                ?? LineMeasurer.measure(paragraph, profile: profile, layoutMode: layoutMode)
            nextMeasured[paragraph.id] = (paragraph, block)
            return block
        }
        let breaker = PageBreaker(source: source, blocks: blocks, profile: profile, sceneNumbers: sceneNumbers, layoutMode: layoutMode)
        // The preceding page may have moved a heading/cue with this paragraph.
        var affected = prefix
        while affected > 0 && blocks.indices.contains(affected - 1) &&
            (blocks[affected - 1].keepWithNext || blocks[affected - 1].elementType == .parenthetical) { affected -= 1 }
        var pages = Array(old.prefix { $0.end.paragraph < affected })
        var oldIndex = pages.count
        var cursor = pages.last?.end ?? PageCursor()
        repeat {
            let page = breaker.page(from: cursor)
            generatedPages += 1
            pages.append(page)
            cursor = page.end
            if suffix > 0, cursor.paragraph >= newSuffix {
                while oldIndex < old.count && old[oldIndex].end.paragraph + shift < cursor.paragraph {
                    oldIndex += 1
                }
                if old.indices.contains(oldIndex) {
                    var previousEnd = old[oldIndex].end
                    previousEnd.paragraph += shift
                    let speakerMatches = cursor.paragraph == source.count ||
                        (speakers.indices.contains(old[oldIndex].end.paragraph) && speakers[old[oldIndex].end.paragraph] == breaker.speakers[cursor.paragraph])
                    if previousEnd == cursor && speakerMatches && old[oldIndex].style == page.style {
                        pages += old.dropFirst(oldIndex + 1).map { oldPage in
                            var updated = oldPage
                            updated.start.paragraph += shift
                            updated.end.paragraph += shift
                            return updated
                        }
                        break
                    }
                }
            }
        } while cursor.paragraph < blocks.count
        measured = nextMeasured
        paragraphs = source
        speakers = breaker.speakers
        self.profile = profile
        self.sceneNumbers = sceneNumbers
        self.layoutMode = layoutMode
        result = PaginationResult(pages: pages)
        return result
    }
}
