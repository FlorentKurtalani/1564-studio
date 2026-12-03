import AppKit

@MainActor
final class PageBreakDecoration: NSObject, @preconcurrency NSLayoutManagerDelegate {
    struct Marker: Equatable {
        let paragraphID: UUID
        let localOffset: Int
        let offset: Int
        let page: Int
        let more: String?
        let continued: String?
    }

    struct SceneNumberMarker: Equatable {
        let paragraphID: UUID
        let offset: Int
        let number: String
    }

    struct SceneNumberLayoutFrame: Equatable {
        let baselineY: CGFloat
        let lineUsedMinY: CGFloat
        let leftRect: NSRect
        let rightRect: NSRect?
    }

    private struct LayoutKey: Hashable {
        let paragraphID: UUID
        let localOffset: Int
    }

    private struct SemanticKey: Equatable {
        let paragraphID: UUID
        let localOffset: Int
        let page: Int
        let more: String?
        let continued: String?
    }

    static let gap: CGFloat = 54
    private static let markerFont = NSFont.monospacedSystemFont(ofSize: 10, weight: .medium)
    private static let gutterParagraphStyle: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        return style
    }()
    private static let sceneNumberLeftParagraphStyle: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.alignment = .right
        style.lineBreakMode = .byTruncatingTail
        return style
    }()
    private static let sceneNumberRightParagraphStyle: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.alignment = .left
        style.lineBreakMode = .byTruncatingTail
        return style
    }()

    private(set) var markers: [Marker] = []
    private(set) var sceneNumbers: [SceneNumberMarker] = []
    private(set) var sceneNumberMode: SceneNumberingConfig.Mode = .off
    private(set) var typographyProfile: TypographyProfile = .a4Standard
    private(set) var layoutMode: LayoutMode = .screenplayA4

    var hasDecorations: Bool {
        !markers.isEmpty || (sceneNumberMode != .off && !sceneNumbers.isEmpty)
    }

    private var offsets = Set<Int>()
    private var lastTextLength = 0

    // Cached drawing attributes to keep draw(in:dirty:) allocation-free at 120Hz.
    private var cachedInk: NSColor?
    private var cachedTextInk: NSColor?
    private var cachedProfile: TypographyProfile?
    private var cachedMarkerAttrs: [NSAttributedString.Key: Any] = [:]
    private var cachedMoresAttrs: [NSAttributedString.Key: Any] = [:]
    private var cachedGutterAttrs: [NSAttributedString.Key: Any] = [:]
    private var cachedSceneNumberLeftAttrs: [NSAttributedString.Key: Any] = [:]
    private var cachedSceneNumberRightAttrs: [NSAttributedString.Key: Any] = [:]
    private var cachedSceneNumberStyle: ResolvedTypographyStyle = TypographyProfile.a4Standard.resolved(for: .sceneNumbers)
    private var cachedSceneNumberBaselineOffset: CGFloat = 11
    private var cachedSceneNumberLineHeight: CGFloat = ElementMetrics.lineHeight

    func update(
        _ result: PaginationResult,
        rows: [ParagraphLocation],
        in view: NSTextView,
        sceneNumbers nextSceneNumbers: [SceneNumberMarker] = [],
        sceneNumberMode nextMode: SceneNumberingConfig.Mode = .off,
        typographyProfile nextProfile: TypographyProfile = .a4Standard,
        layoutMode nextLayoutMode: LayoutMode = .screenplayA4
    ) {
        let next = result.pages.dropFirst().enumerated().compactMap { index, page -> Marker? in
            guard rows.indices.contains(page.start.paragraph),
                  let first = page.lines.first(where: { if case .source = $0.kind { return true }; return false }),
                  case .source(let id, let range) = first.kind else { return nil }
            return Marker(paragraphID: id, localOffset: range.location,
                          offset: rows[page.start.paragraph].start + range.location, page: index + 2,
                          more: result.pages[index].lines.last.flatMap { $0.kind == .more ? $0.text : nil },
                          continued: page.start.continuation)
        }
        let length = view.textStorage?.length ?? 0
        let delta = length - lastTextLength
        lastTextLength = length

        let sceneNumbersChanged = (sceneNumbers != nextSceneNumbers) || (sceneNumberMode != nextMode)
        let profileChanged = typographyProfile != nextProfile
        let layoutChanged = layoutMode != nextLayoutMode
        let markersChanged = markers != next

        guard markersChanged || sceneNumbersChanged || profileChanged || layoutChanged else { return }

        sceneNumbers = nextSceneNumbers
        sceneNumberMode = nextMode
        layoutMode = nextLayoutMode
        if profileChanged {
            typographyProfile = nextProfile
            cachedProfile = nil
        }

        if markersChanged {
            let oldMarkers = markers
            let oldSemantic = oldMarkers.map { SemanticKey(paragraphID: $0.paragraphID, localOffset: $0.localOffset, page: $0.page, more: $0.more, continued: $0.continued) }
            let newSemantic = next.map { SemanticKey(paragraphID: $0.paragraphID, localOffset: $0.localOffset, page: $0.page, more: $0.more, continued: $0.continued) }
            markers = next
            offsets = Set(next.map(\.offset))

            if oldSemantic != newSemantic {
                let oldKeys = Set(oldMarkers.map { LayoutKey(paragraphID: $0.paragraphID, localOffset: $0.localOffset) })
                let newKeys = Set(next.map { LayoutKey(paragraphID: $0.paragraphID, localOffset: $0.localOffset) })
                if oldKeys != newKeys, let layout = view.layoutManager, length > 0 {
                    var targets = Set<Int>()
                    for m in oldMarkers where !newKeys.contains(LayoutKey(paragraphID: m.paragraphID, localOffset: m.localOffset)) {
                        targets.insert(max(0, min(m.offset, length - 1)))
                        if delta != 0 { targets.insert(max(0, min(m.offset + delta, length - 1))) }
                    }
                    for m in next where !oldKeys.contains(LayoutKey(paragraphID: m.paragraphID, localOffset: m.localOffset)) {
                        targets.insert(max(0, min(m.offset, length - 1)))
                    }
                    for pos in targets {
                        layout.invalidateLayout(forCharacterRange: NSRange(location: pos, length: 1), actualCharacterRange: nil)
                    }
                }
                view.setNeedsDisplay(view.visibleRect)
                return
            }
        }

        if sceneNumbersChanged || profileChanged || layoutChanged {
            view.setNeedsDisplay(view.visibleRect)
        }
    }

    func layoutManager(_ layoutManager: NSLayoutManager, shouldSetLineFragmentRect fragment: UnsafeMutablePointer<NSRect>,
                       lineFragmentUsedRect used: UnsafeMutablePointer<NSRect>, baselineOffset baseline: UnsafeMutablePointer<CGFloat>,
                       in textContainer: NSTextContainer, forGlyphRange glyphs: NSRange) -> Bool {
        guard glyphs.length > 0, offsets.contains(layoutManager.characterIndexForGlyph(at: glyphs.location)) else { return false }
        fragment.pointee.size.height += Self.gap
        used.pointee.size.height += Self.gap
        baseline.pointee += Self.gap
        return true
    }

    private func ensureCachedAttributes(accentInk: NSColor, textInk: NSColor, layoutManager: NSLayoutManager) {
        if cachedInk == accentInk && cachedTextInk == textInk && cachedProfile == typographyProfile {
            return
        }
        cachedInk = accentInk
        cachedTextInk = textInk
        cachedProfile = typographyProfile

        cachedMarkerAttrs = [.font: Self.markerFont, .foregroundColor: accentInk]
        cachedGutterAttrs = [
            .font: Self.markerFont, .foregroundColor: accentInk, .paragraphStyle: Self.gutterParagraphStyle
        ]

        let moresStyle = typographyProfile.resolved(for: .moresAndContinueds)
        let moresDisplaySize = min(moresStyle.fontSize, 12)
        let moresFont = TypographyFontCatalog.resolveCTFont(
            family: moresStyle.fontFamily,
            size: moresDisplaySize,
            bold: moresStyle.isBold,
            italic: moresStyle.isItalic
        ) as NSFont
        var mAttrs: [NSAttributedString.Key: Any] = [.font: moresFont, .foregroundColor: accentInk]
        if moresStyle.isUnderline {
            mAttrs[.underlineStyle] = NSUnderlineStyle.single.rawValue
        }
        cachedMoresAttrs = mAttrs

        let snStyle = typographyProfile.resolved(for: .sceneNumbers)
        cachedSceneNumberStyle = snStyle
        let snFont = snStyle.nsFont
        let snBaselineOffset = layoutManager.defaultBaselineOffset(for: snFont)
        cachedSceneNumberBaselineOffset = snBaselineOffset
        cachedSceneNumberLineHeight = max(
            ElementMetrics.lineHeight(for: snStyle),
            snFont.ascender - snFont.descender + 4,
            snBaselineOffset + abs(snFont.descender) + 2
        )

        let snColor = textInk.withAlphaComponent(0.72)
        var leftAttrs: [NSAttributedString.Key: Any] = [
            .font: snFont,
            .foregroundColor: snColor,
            .paragraphStyle: Self.sceneNumberLeftParagraphStyle
        ]
        var rightAttrs: [NSAttributedString.Key: Any] = [
            .font: snFont,
            .foregroundColor: snColor,
            .paragraphStyle: Self.sceneNumberRightParagraphStyle
        ]
        if snStyle.isUnderline {
            leftAttrs[.underlineStyle] = NSUnderlineStyle.single.rawValue
            rightAttrs[.underlineStyle] = NSUnderlineStyle.single.rawValue
        }
        cachedSceneNumberLeftAttrs = leftAttrs
        cachedSceneNumberRightAttrs = rightAttrs
    }

    private func computeSceneNumberGeometry(
        offset: Int,
        origin: NSPoint,
        layout: NSLayoutManager,
        includeRight: Bool
    ) -> SceneNumberLayoutFrame? {
        let glyph = layout.glyphIndexForCharacter(at: offset)
        guard glyph != NSNotFound else { return nil }
        let fragment = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        let used = layout.lineFragmentUsedRect(forGlyphAt: glyph, effectiveRange: nil)
        let glyphLocation = layout.location(forGlyphAt: glyph)
        // `fragment.minY + glyphLocation.y` is the exact rendered text baseline in text-container coordinates,
        // automatically accounting for paragraphSpacingBefore, page-break gap, and font metrics.
        let baselineY = origin.y + fragment.minY + glyphLocation.y
        let y = baselineY - cachedSceneNumberBaselineOffset
        let leftRectX = ElementMetrics.sceneNumberLeftRightEdge - ElementMetrics.sceneNumberMaxWidth
        let rightRectX = ElementMetrics.sceneNumberRightLeftEdge
        let leftRect = NSRect(x: leftRectX, y: y, width: ElementMetrics.sceneNumberMaxWidth, height: cachedSceneNumberLineHeight)
        let rightRect = includeRight
            ? NSRect(x: rightRectX, y: y, width: ElementMetrics.sceneNumberMaxWidth, height: cachedSceneNumberLineHeight)
            : nil
        return SceneNumberLayoutFrame(
            baselineY: baselineY,
            lineUsedMinY: origin.y + used.minY,
            leftRect: leftRect,
            rightRect: rightRect
        )
    }

    func sceneNumberLayoutFrame(for marker: SceneNumberMarker, in view: NSTextView) -> SceneNumberLayoutFrame? {
        guard sceneNumberMode != .off,
              let layout = view.layoutManager,
              let storage = view.textStorage,
              marker.offset >= 0, marker.offset < storage.length else { return nil }
        let accentInk = view.insertionPointColor ?? NSColor.controlAccentColor
        let textInk = (view as? ScreenplayTextView)?.adapter.ink ?? NSColor.labelColor
        ensureCachedAttributes(accentInk: accentInk, textInk: textInk, layoutManager: layout)
        layout.ensureLayout(forCharacterRange: NSRange(location: marker.offset, length: 1))
        return computeSceneNumberGeometry(
            offset: marker.offset,
            origin: view.textContainerOrigin,
            layout: layout,
            includeRight: sceneNumberMode == .both
        )
    }

    func draw(in view: NSTextView, dirty: NSRect) {
        guard let layout = view.layoutManager, let container = view.textContainer else { return }
        let origin = view.textContainerOrigin
        let visible = layout.glyphRange(forBoundingRect: dirty.offsetBy(dx: -origin.x, dy: -origin.y), in: container)
        let characters = layout.characterRange(forGlyphRange: visible, actualGlyphRange: nil)
        let accentInk = view.insertionPointColor ?? NSColor.controlAccentColor
        let textInk = (view as? ScreenplayTextView)?.adapter.ink ?? NSColor.labelColor
        ensureCachedAttributes(accentInk: accentInk, textInk: textInk, layoutManager: layout)

        let charEnd = NSMaxRange(characters)

        // 1. Page break markers and Mores & Continueds (binary search: O(log p + v))
        if !markers.isEmpty {
            let ruleColor = accentInk.withAlphaComponent(0.36)
            var low = 0
            var high = markers.count
            while low < high {
                let mid = (low + high) / 2
                if markers[mid].offset < characters.location {
                    low = mid + 1
                } else {
                    high = mid
                }
            }
            for idx in low..<markers.count {
                let mark = markers[idx]
                if mark.offset >= charEnd { break }
                let glyph = layout.glyphIndexForCharacter(at: mark.offset)
                var line = NSRange()
                let fragment = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: &line)
                let y = origin.y + fragment.minY
                let number = A4Geometry.pageNumber(mark.page) ?? ""
                if glyph == line.location {
                    ruleColor.setFill()
                    NSRect(x: A4Geometry.left, y: y + 25, width: A4Geometry.right - A4Geometry.left, height: 1).fill()
                    if let more = mark.more {
                        let parenMetrics = ElementMetrics.for(.parenthetical, layoutMode: layoutMode, typography: typographyProfile)
                        (more as NSString).draw(at: NSPoint(x: parenMetrics.left, y: y + 6), withAttributes: cachedMoresAttrs)
                    }
                    if let cue = mark.continued {
                        let charMetrics = ElementMetrics.for(.character, layoutMode: layoutMode, typography: typographyProfile)
                        let nsCue = cue as NSString
                        let cueX: CGFloat
                        if charMetrics.alignment == .center {
                            let width = nsCue.size(withAttributes: cachedMoresAttrs).width
                            cueX = max(charMetrics.left, charMetrics.left + (charMetrics.right - charMetrics.left - width) / 2)
                        } else {
                            cueX = charMetrics.left
                        }
                        nsCue.draw(at: NSPoint(x: cueX, y: y + 32), withAttributes: cachedMoresAttrs)
                    }
                    if !number.isEmpty {
                        let nsNumber = number as NSString
                        let width = nsNumber.size(withAttributes: cachedMarkerAttrs).width
                        nsNumber.draw(at: NSPoint(x: A4Geometry.right - width, y: y + 29), withAttributes: cachedMarkerAttrs)
                    }
                } else {
                    // A native soft wrap can differ for fallback glyphs. Mark the source boundary in the gutter.
                    let text = [number, mark.more, mark.continued].compactMap { $0 }.joined(separator: " ")
                    let gutterRect = NSRect(x: 6, y: y, width: 96, height: ElementMetrics.lineHeight)
                    (text as NSString).draw(with: gutterRect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: cachedGutterAttrs)
                }
            }
        }

        // 2. Non-destructive Scene Numbers in Left (and optionally Right) A4 margin
        if sceneNumberMode != .off && !sceneNumbers.isEmpty {
            let storageLength = view.textStorage?.length ?? 0
            // Binary search to first scene number at or after characters.location
            var low = 0
            var high = sceneNumbers.count
            while low < high {
                let mid = (low + high) / 2
                if sceneNumbers[mid].offset < characters.location {
                    low = mid + 1
                } else {
                    high = mid
                }
            }
            let includeRight = sceneNumberMode == .both
            for idx in low..<sceneNumbers.count {
                let item = sceneNumbers[idx]
                if item.offset >= charEnd { break }
                guard item.offset < storageLength,
                      let frame = computeSceneNumberGeometry(
                          offset: item.offset,
                          origin: origin,
                          layout: layout,
                          includeRight: includeRight
                      ) else { continue }
                let displayNumber = cachedSceneNumberStyle.formatText(item.number) as NSString

                displayNumber.draw(with: frame.leftRect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: cachedSceneNumberLeftAttrs)

                if let rightRect = frame.rightRect {
                    displayNumber.draw(with: rightRect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: cachedSceneNumberRightAttrs)
                }
            }
        }
    }
}
