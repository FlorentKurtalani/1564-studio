import AppKit

@MainActor
final class TextSystemAdapter {
    private final class UndoBox {
        weak var target: TextSystemAdapter?
        init(_ target: TextSystemAdapter) { self.target = target }
    }

    private final class TextDelta {
        let episode: Int
        let act: Int
        let scene: Int
        let rowStart: Int
        let elementIndex: Int
        let beforeElements: [ScriptElement]
        let beforeSelection: NSRange
        var afterElements: [ScriptElement]
        var afterSelection: NSRange

        init(episode: Int, act: Int, scene: Int, rowStart: Int, elementIndex: Int,
             beforeElements: [ScriptElement], beforeSelection: NSRange,
             afterElements: [ScriptElement], afterSelection: NSRange) {
            self.episode = episode
            self.act = act
            self.scene = scene
            self.rowStart = rowStart
            self.elementIndex = elementIndex
            self.beforeElements = beforeElements
            self.beforeSelection = beforeSelection
            self.afterElements = afterElements
            self.afterSelection = afterSelection
        }
    }

    private(set) var activeEpisode = 0
    private(set) var document: StudioDocument
    private(set) var documentRevision: UInt64 = 0
    private(set) var structureRevision: UInt64 = 0
    private(set) var projection: TextStorageProjection
    weak var view: ScreenplayTextView?

    var activeEpisodeID: UUID? {
        guard document.episodes.indices.contains(activeEpisode) else { return nil }
        return document.episodes[activeEpisode].id
    }
    let history = UndoManager()
    let smartTypeCache = SmartTypeCache()
    var onEpisodeChange: (() -> Void)?
    var onChange: ((StudioDocument) -> Void)?
    var ink = NSColor.white {
        didSet {
            if ink != oldValue { attributeCache.removeAll() }
        }
    }
    static let idKey = NSAttributedString.Key("StudioElementID")

    private lazy var undoBox = UndoBox(self)
    private var cachedTypographyFingerprint: String = ""
    private var attributeCache: [ElementType: [NSAttributedString.Key: Any]] = [:]
    private var activeCoalesce: TextDelta?
    private var lastCoalesceTime: TimeInterval = 0
    private var lastCoalesceEndedWithSpace = false

    init(_ document: StudioDocument) {
        self.document = document
        projection = TextStorageProjection(document)
        history.groupsByEvent = false
        history.levelsOfUndo = 300
    }

    func invalidateTypography() {
        attributeCache.removeAll()
        cachedTypographyFingerprint = ""
    }

    func breakUndoCoalescing() {
        activeCoalesce = nil
    }

    private func baseAttributes(for type: ElementType) -> [NSAttributedString.Key: Any] {
        let layoutMode = document.layoutMode
        let profile = document.typographyProfile
        let fp = ElementMetrics.fingerprint(layoutMode: layoutMode, typography: profile)
        if fp != cachedTypographyFingerprint {
            attributeCache.removeAll()
            cachedTypographyFingerprint = fp
        }
        if let cached = attributeCache[type] { return cached }
        let style = profile.resolved(for: type)
        let metrics = ElementMetrics.for(type, layoutMode: layoutMode, typography: profile)
        let lineHeight = ElementMetrics.lineHeight(for: style, lineHeightMultiple: metrics.lineHeightMultiple)
        let p = NSMutableParagraphStyle()
        p.headIndent = metrics.left - A4Geometry.containerInset
        p.firstLineHeadIndent = p.headIndent + metrics.firstLineHeadIndent
        p.tailIndent = metrics.right - A4Geometry.right
        p.alignment = metrics.alignment.nsTextAlignment
        p.paragraphSpacingBefore = metrics.spaceBefore
        p.paragraphSpacing = metrics.spaceAfter
        p.minimumLineHeight = lineHeight
        p.maximumLineHeight = lineHeight
        var result: [NSAttributedString.Key: Any] = [
            .font: style.nsFont,
            .foregroundColor: ink,
            .paragraphStyle: p
        ]
        if style.isUnderline {
            result[.underlineStyle] = NSUnderlineStyle.single.rawValue
        }
        attributeCache[type] = result
        return result
    }

    func attributes(_ element: ScriptElement) -> [NSAttributedString.Key: Any] {
        var result = baseAttributes(for: element.type)
        result[Self.idKey] = element.id.uuidString
        return result
    }

    private func clampSelection(_ range: NSRange, maxLength: Int) -> NSRange {
        let loc = max(0, min(range.location, maxLength))
        let len = max(0, min(range.length, maxLength - loc))
        return NSRange(location: loc, length: len)
    }

    private func scrollRangeToVisibleSafely(_ range: NSRange, in view: ScreenplayTextView) {
        let length = view.textStorage?.length ?? 0
        guard length > 0 else { return }
        // In non-contiguous TextKit 1 layout, anchor glyph 0 in O(1) before scrolling to a later range
        // so overflowing glyphs (e.g. emoji under fixed line height) never hit an uninitialized _NSLayoutTree root.
        if let layout = view.layoutManager, layout.firstUnlaidCharacterIndex() == 0 {
            layout.ensureLayout(forCharacterRange: NSRange(location: 0, length: 1))
        }
        view.scrollRangeToVisible(clampSelection(range, maxLength: length))
    }

    private func rendered(_ elements: [ScriptElement], trailingBreak: Bool) -> NSAttributedString {
        let value = NSMutableAttributedString(string: "")
        for (i, element) in elements.enumerated() {
            let separator = i < elements.count - 1 || trailingBreak ? "\n" : ""
            value.append(NSAttributedString(string: element.text + separator, attributes: attributes(element)))
        }
        return value
    }

    func renderAll() {
        guard let view else { return }
        let selection = view.selectedRange()
        let content = rendered(projection.rows.map { document[$0] }, trailingBreak: false)
        view.textStorage?.setAttributedString(content)
        view.setSelectedRange(clampSelection(selection, maxLength: content.length))
        syncTypingStyle()
    }

    func syncTypingStyle() {
        guard let view, !view.hasMarkedText(), !projection.rows.isEmpty else { return }
        view.typingAttributes = attributes(document[projection.rows[projection.row(at: view.selectedRange().location)]])
    }

    private func restore(_ old: StudioDocument, episode: Int, selection: NSRange) {
        guard let view else { return }
        activeCoalesce = nil
        view.smartType.dismiss()
        let current = document
        let caret = view.selectedRange()
        let previous = activeEpisode
        history.registerUndo(withTarget: undoBox) { $0.target?.restore(current, episode: previous, selection: caret) }
        document = old
        documentRevision &+= 1
        structureRevision &+= 1
        activeEpisode = episode
        projection = TextStorageProjection(old, episode: episode)
        invalidateTypography()
        smartTypeCache.invalidate()
        view.setSelectedRange(NSRange(location: 0, length: 0))
        renderAll()
        let clamped = clampSelection(selection, maxLength: view.textStorage?.length ?? 0)
        view.setSelectedRange(clamped)
        scrollRangeToVisibleSafely(clamped, in: view)
        syncTypingStyle()
        if previous != episode { onEpisodeChange?() }
        onChange?(document)
    }

    private func applyUndoDelta(_ delta: TextDelta, undoing: Bool) {
        guard let view else { return }
        activeCoalesce = nil
        view.smartType.dismiss()
        let fromElements = undoing ? delta.afterElements : delta.beforeElements
        let toElements = undoing ? delta.beforeElements : delta.afterElements
        let targetSelection = undoing ? delta.beforeSelection : delta.afterSelection
        history.registerUndo(withTarget: undoBox) { $0.target?.applyUndoDelta(delta, undoing: !undoing) }
        document.episodes[delta.episode].acts[delta.act].scenes[delta.scene].elements.replaceSubrange(
            delta.elementIndex..<(delta.elementIndex + fromElements.count), with: toElements)
        documentRevision &+= 1
        structureRevision &+= 1
        smartTypeCache.invalidate()
        if activeEpisode != delta.episode {
            activeEpisode = delta.episode
            projection = TextStorageProjection(document, episode: delta.episode)
            view.setSelectedRange(NSRange(location: 0, length: 0))
            renderAll()
            let clamped = clampSelection(targetSelection, maxLength: view.textStorage?.length ?? 0)
            view.setSelectedRange(clamped)
            scrollRangeToVisibleSafely(clamped, in: view)
            syncTypingStyle()
            onEpisodeChange?()
            onChange?(document)
            return
        }
        let span = delta.rowStart...(delta.rowStart + fromElements.count - 1)
        let first = projection.rows[span.lowerBound]
        let last = projection.rows[span.upperBound]
        let trailing = span.upperBound + 1 < projection.rows.count
        projection.replace(span, lengths: toElements.map { $0.text.utf16.count })
        let range = NSRange(location: first.start, length: last.end - first.start + (trailing ? 1 : 0))
        view.textStorage?.replaceCharacters(in: range, with: rendered(toElements, trailingBreak: trailing))
        let clamped = clampSelection(targetSelection, maxLength: view.textStorage?.length ?? 0)
        view.setSelectedRange(clamped)
        scrollRangeToVisibleSafely(clamped, in: view)
        syncTypingStyle()
        onChange?(document)
    }

    func navigate(episode: Int, act: Int? = nil, scene: Int? = nil, elementIndex: Int? = nil, focus: Bool = true) {
        guard let view, document.episodes.indices.contains(episode) else { return }
        if view.hasMarkedText() { view.unmarkText() }
        activeCoalesce = nil
        view.smartType.dismiss()
        if activeEpisode != episode {
            activeEpisode = episode
            projection = TextStorageProjection(document, episode: episode)
            view.setSelectedRange(NSRange(location: 0, length: 0))
            renderAll()
            onEpisodeChange?()
        }
        guard let row = projection.rows.first(where: {
            (act == nil || $0.act == act)
                && (scene == nil || $0.scene == scene)
                && (elementIndex == nil || $0.index == elementIndex)
        }) else { return }
        let range = NSRange(location: row.start, length: 0)
        if focus { view.window?.makeFirstResponder(view) }
        view.setSelectedRange(range)
        scrollRangeToVisibleSafely(range, in: view)
        syncTypingStyle()
    }

    func finalizeMarkedTextIfNeeded() {
        if let view, view.hasMarkedText() {
            view.unmarkText()
        }
    }

    @discardableResult
    func mutateDocument(episode: Int? = nil, _ transform: (inout StudioDocument) -> Void) -> Bool {
        finalizeMarkedTextIfNeeded()
        var next = document
        let before = next
        transform(&next)
        let targetEpisode = episode ?? activeEpisode
        guard next != before || targetEpisode != activeEpisode else { return false }
        commit(next, episode: targetEpisode)
        return true
    }

    func commit(_ next: StudioDocument, episode: Int) {
        guard let view else { return }
        if view.hasMarkedText() { view.unmarkText() }
        activeCoalesce = nil
        view.smartType.dismiss()
        let old = document, previous = activeEpisode, selected = view.selectedRange()
        history.beginUndoGrouping()
        history.registerUndo(withTarget: undoBox) { $0.target?.restore(old, episode: previous, selection: selected) }
        history.endUndoGrouping()
        document = next
        documentRevision &+= 1
        structureRevision &+= 1
        activeEpisode = episode
        projection = TextStorageProjection(next, episode: episode)
        invalidateTypography()
        smartTypeCache.invalidate()
        view.setSelectedRange(NSRange(location: 0, length: 0))
        renderAll()
        if previous != episode { onEpisodeChange?() }
        onChange?(next)
    }

    /// Replaces the in-memory document after an external sync pull/conflict resolution on disk
    /// without marking the workspace dirty or firing `onChange`.
    func reloadExternalDocument(_ next: StudioDocument) {
        if let view {
            if view.hasMarkedText() { view.unmarkText() }
            view.smartType.dismiss()
        }
        activeCoalesce = nil
        history.removeAllActions()
        document = next
        documentRevision &+= 1
        structureRevision &+= 1
        activeEpisode = min(activeEpisode, max(0, next.episodes.count - 1))
        projection = TextStorageProjection(next, episode: activeEpisode)
        invalidateTypography()
        smartTypeCache.invalidate()
        view?.setSelectedRange(NSRange(location: 0, length: 0))
        renderAll()
    }

    private func apply(_ span: ClosedRange<Int>, _ elements: [ScriptElement], caret: Int,
                       coalesceable: Bool = false, endedWithSpace: Bool = false, recordUndo: Bool = true) {
        guard let view else { return }
        let rows = projection.rows[span]
        guard let first = rows.first, let last = rows.last else { return }
        let trailing = span.upperBound + 1 < projection.rows.count
        let selection = view.selectedRange()
        let sameScene = (first.episode, first.act, first.scene) == (last.episode, last.act, last.scene)
        let oldSingleElement = (span.count == 1 && elements.count == 1) ? document[first] : nil

        if recordUndo {
            if sameScene {
                let beforeElements = Array(document.episodes[first.episode].acts[first.act].scenes[first.scene].elements[first.index...last.index])
                let now = Date.timeIntervalSinceReferenceDate
                if coalesceable, span.count == 1, elements.count == 1,
                   let active = activeCoalesce,
                   active.episode == activeEpisode,
                   active.act == first.act, active.scene == first.scene,
                   active.rowStart == span.lowerBound, active.elementIndex == first.index,
                   active.afterElements.count == 1,
                   selection.length == 0, selection.location == active.afterSelection.location,
                   now - lastCoalesceTime < 0.6,
                   !(lastCoalesceEndedWithSpace && !endedWithSpace) {
                    active.afterElements = elements
                    active.afterSelection = NSRange(location: caret, length: 0)
                    lastCoalesceTime = now
                    lastCoalesceEndedWithSpace = endedWithSpace
                } else {
                    let delta = TextDelta(episode: activeEpisode, act: first.act, scene: first.scene,
                                          rowStart: span.lowerBound, elementIndex: first.index,
                                          beforeElements: beforeElements, beforeSelection: selection,
                                          afterElements: elements, afterSelection: NSRange(location: caret, length: 0))
                    history.beginUndoGrouping()
                    history.registerUndo(withTarget: undoBox) { $0.target?.applyUndoDelta(delta, undoing: true) }
                    history.endUndoGrouping()
                    if coalesceable && span.count == 1 && elements.count == 1 {
                        activeCoalesce = delta
                        lastCoalesceTime = now
                        lastCoalesceEndedWithSpace = endedWithSpace
                    } else {
                        activeCoalesce = nil
                    }
                }
            } else {
                activeCoalesce = nil
                let old = document
                let episode = activeEpisode
                history.beginUndoGrouping()
                history.registerUndo(withTarget: undoBox) { $0.target?.restore(old, episode: episode, selection: selection) }
                history.endUndoGrouping()
            }
        }

        let pruned = document.replace(rows, with: elements)
        documentRevision &+= 1
        let touchesStructure = pruned
            || span.count != elements.count
            || oldSingleElement?.type == .sceneHeading
            || elements.contains(where: { $0.type == .sceneHeading })
        if touchesStructure {
            structureRevision &+= 1
        }
        if pruned {
            projection = TextStorageProjection(document, episode: activeEpisode)
        } else {
            projection.replace(span, lengths: elements.map { $0.text.utf16.count })
        }

        if !pruned, let oldEl = oldSingleElement, let newEl = elements.first {
            if oldEl.type == .character || oldEl.type == .sceneHeading ||
                newEl.type == .character || newEl.type == .sceneHeading {
                smartTypeCache.updateSingle(
                    e: first.episode,
                    a: first.act,
                    s: first.scene,
                    i: first.index,
                    element: newEl,
                    intros: document.smartTypeConfig.resolvedParsingIntros()
                )
            }
        } else {
            smartTypeCache.invalidate()
        }

        let range = NSRange(location: first.start, length: last.end - first.start + (trailing ? 1 : 0))
        view.textStorage?.replaceCharacters(in: range, with: rendered(elements, trailingBreak: trailing))
        let clampedCaret = min(caret, view.textStorage?.length ?? 0)
        view.setSelectedRange(NSRange(location: clampedCaret, length: 0))
        syncTypingStyle()
        view.didChangeText()
        scrollRangeToVisibleSafely(view.selectedRange(), in: view)
        onChange?(document)
    }

    private func normalized(_ runs: [TextRun], as type: ElementType) -> [TextRun] {
        let style = document.typographyProfile.resolved(for: type)
        var merged: [TextRun] = []
        for run in runs where !run.text.isEmpty {
            if merged.last?.attributes == run.attributes {
                merged[merged.count - 1].text += run.text
            } else { merged.append(run) }
        }
        return merged.map { TextRun(text: style.formatText($0.text), attributes: $0.attributes) }
    }

    func replace(_ range: NSRange, text: String, transition: Bool = false, fragment: [ScriptElement]? = nil, convertTo: ElementType? = nil) {
        replaceInternal(range, text: text, transition: transition, fragment: fragment, convertTo: convertTo, recordUndo: true)
    }

    private func replaceInternal(_ range: NSRange, text: String, transition: Bool, fragment: [ScriptElement]?, convertTo: ElementType?, recordUndo: Bool) {
        guard let lastRow = projection.rows.last,
              range.location >= 0, NSMaxRange(range) <= lastRow.end else { return }
        let lo = projection.row(at: range.location), hi = projection.row(at: NSMaxRange(range))
        let first = projection.rows[lo], last = projection.rows[hi]
        let left = document[first], right = document[last]
        let prefix = left.slice(NSRange(location: 0, length: range.location - first.start))
        let suffix = right.slice(NSRange(location: NSMaxRange(range) - last.start, length: last.end - NSMaxRange(range)))
        let input = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let lines = (input as NSString).components(separatedBy: "\n")
        let fullParagraph = prefix.isEmpty && suffix.isEmpty
        var autoConvertedToSceneHeading = false
        var elements: [ScriptElement] = []
        var caret = first.start
        for (i, line) in lines.enumerated() {
            var element = i == 0 ? left : ScriptElement(type: left.type)
            if i > 0, transition { element.type = ElementTransitionTable.afterReturn(for: left.type, layoutMode: document.layoutMode) }
            if i == 0, let targetType = convertTo {
                element.type = targetType
            }
            if let part = fragment?[i], (lines.count > 1 || fullParagraph) {
                element.type = part.type
                element.attributes = part.attributes
                element.sourceMetadata = part.sourceMetadata
            }
            let replacedSlice = (i == 0 && lo == hi && range.length > 0)
                ? left.slice(NSRange(location: range.location - first.start, length: range.length))
                : []
            var inherited = replacedSlice.first?.attributes ?? prefix.last?.attributes ?? suffix.first?.attributes ?? [:]
            inherited.removeValue(forKey: "characterExtension")
            var runs = (i == 0 ? prefix : []) + (fragment?[i].runs ?? [TextRun(text: line, attributes: inherited)])

            // Intuitive Action -> Scene Heading auto-conversion when typing a trailing space after a Scene Intro trigger.
            if i == 0,
               convertTo == nil,
               fragment == nil,
               !transition,
               lines.count == 1,
               lo == hi,
               element.type == .action,
               suffix.isEmpty,
               line.hasSuffix(" "),
               document.layoutMode.supportsSceneHeadingAutoDetect {
                let candidateText = runs.map(\.text).joined()
                if let matchedTrigger = SmartTypeEngine.matchingActionIntroWithTrailingSpace(for: candidateText, config: document.smartTypeConfig) {
                    element.type = .sceneHeading
                    autoConvertedToSceneHeading = true
                    runs = [TextRun(text: matchedTrigger + " ", attributes: inherited)]
                }
            }

            let beforeCaret = normalized(runs, as: element.type)
            caret += beforeCaret.reduce(0) { $0 + $1.text.utf16.count } + (i == 0 ? 0 : 1)
            if i == lines.count - 1 { runs += suffix }
            element.runs = normalized(runs, as: element.type)
            elements.append(element)
        }
        let end = first.start + elements.reduce(lines.count - 1) { $0 + $1.text.utf16.count }
        let coalesceable = recordUndo
            && fragment == nil
            && convertTo == nil
            && !autoConvertedToSceneHeading
            && !transition
            && range.length == 0
            && lines.count == 1
            && !input.isEmpty
        let endedWithSpace = input.last?.isWhitespace ?? false
        apply(lo...hi, elements, caret: min(caret, end),
              coalesceable: coalesceable, endedWithSpace: endedWithSpace, recordUndo: recordUndo)
    }

    func move(from source: NSRange, to destination: Int, text: String, fragment: [ScriptElement]? = nil) {
        guard let view, let lastRow = projection.rows.last,
              source.length > 0, NSMaxRange(source) <= lastRow.end,
              destination >= 0, destination <= lastRow.end else { return }
        activeCoalesce = nil
        let old = document, episode = activeEpisode, selection = view.selectedRange()
        history.beginUndoGrouping()
        history.registerUndo(withTarget: undoBox) { $0.target?.restore(old, episode: episode, selection: selection) }
        history.endUndoGrouping()
        let adjusted = destination > source.location ? destination - source.length : destination
        replaceInternal(source, text: "", transition: false, fragment: nil, convertTo: nil, recordUndo: false)
        let target = min(adjusted, projection.rows.last?.end ?? 0)
        replaceInternal(NSRange(location: target, length: 0), text: text, transition: false, fragment: fragment, convertTo: nil, recordUndo: false)
    }

    func newline(_ range: NSRange) {
        guard !projection.rows.isEmpty else { return }
        let atEnd = range.location == projection.rows[projection.row(at: range.location)].end
        replace(range, text: "\n", transition: range.length == 0 && atEnd)
    }

    func format(_ type: ElementType, selection: NSRange) {
        guard !projection.rows.isEmpty else { return }
        activeCoalesce = nil
        let lo = projection.row(at: selection.location)
        let hi = projection.row(at: max(selection.location, NSMaxRange(selection) - 1))
        var result: [ScriptElement] = []
        var caret = projection.rows[lo].start
        for i in lo...hi {
            let row = projection.rows[i]
            var element = document[row]
            element.type = type
            let start = min(row.length, max(0, selection.location - row.start))
            let end = min(row.length, max(start, NSMaxRange(selection) - row.start))
            var prefix = element.slice(NSRange(location: 0, length: start))
            var middle = element.slice(NSRange(location: start, length: end - start))
            let suffix = element.slice(NSRange(location: end, length: row.length - end))
            if type == .parenthetical && !document.layoutMode.isLiterary && (selection.length > 0 || row.length == 0) {
                prefix.append(TextRun(text: "("))
                middle.append(TextRun(text: ")"))
            }
            element.runs = normalized(prefix + middle + suffix, as: type)
            if i == hi {
                let before = selection.length == 0 ? prefix : prefix + middle
                caret += normalized(before, as: type).reduce(0) { $0 + $1.text.utf16.count }
            } else { caret += element.text.utf16.count + 1 }
            result.append(element)
        }
        apply(lo...hi, result, caret: caret)
    }

    // MARK: - Scene Number Markers

    func sceneNumberMarkers(using resolvedNumbers: [UUID: String]) -> [PageBreakDecoration.SceneNumberMarker] {
        guard !resolvedNumbers.isEmpty else { return [] }
        var result: [PageBreakDecoration.SceneNumberMarker] = []
        result.reserveCapacity(resolvedNumbers.count)
        for row in projection.rows {
            let element = document[row]
            if element.type == .sceneHeading, let number = resolvedNumbers[element.id] {
                result.append(PageBreakDecoration.SceneNumberMarker(
                    paragraphID: element.id,
                    offset: row.start,
                    number: number
                ))
            }
        }
        return result
    }

    // MARK: - Find & Replace (100% Undoable & Model-Synced)

    private static let searchLocale = Locale(identifier: "en_US_POSIX")

    func findMatches(query: String, caseSensitive: Bool) -> [NSRange] {
        let normalizedQuery = query.precomposedStringWithCanonicalMapping
        guard !normalizedQuery.isEmpty else { return [] }
        let fullText: NSString = (view?.string ?? projection.rows.map { document[$0].text }.joined(separator: "\n")) as NSString
        let totalLength = fullText.length
        guard totalLength > 0 else { return [] }

        let options: NSString.CompareOptions = caseSensitive ? [] : [.caseInsensitive]
        var matches: [NSRange] = []
        var searchLocation = 0
        while searchLocation < totalLength {
            let searchRange = NSRange(location: searchLocation, length: totalLength - searchLocation)
            let found = fullText.range(of: normalizedQuery, options: options, range: searchRange, locale: Self.searchLocale)
            if found.location == NSNotFound || found.length == 0 { break }
            matches.append(found)
            searchLocation = NSMaxRange(found)
        }
        return matches
    }

    @discardableResult
    func replaceMatch(at range: NSRange, with replacement: String) -> NSRange? {
        guard let view else { return nil }
        if view.hasMarkedText() { view.unmarkText() }
        let totalLength = projection.rows.last?.end ?? 0
        guard range.location >= 0, NSMaxRange(range) <= totalLength else { return nil }
        breakUndoCoalescing()
        let beforeEnd = totalLength
        replace(range, text: replacement)
        let afterEnd = projection.rows.last?.end ?? 0
        let delta = afterEnd - beforeEnd
        let newLength = max(0, range.length + delta)
        return NSRange(location: range.location, length: newLength)
    }

    @discardableResult
    func replaceAll(query: String, with replacement: String, caseSensitive: Bool) -> Int {
        let normalizedQuery = query.precomposedStringWithCanonicalMapping
        guard !normalizedQuery.isEmpty, document.episodes.indices.contains(activeEpisode) else { return 0 }
        if let view, view.hasMarkedText() { view.unmarkText() }

        let options: NSString.CompareOptions = caseSensitive ? [] : [.caseInsensitive]
        let cleanReplacement = replacement
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .precomposedStringWithCanonicalMapping
        let replacementLines = (cleanReplacement as NSString).components(separatedBy: "\n")

        var nextDoc = document
        var totalReplacements = 0

        for a in nextDoc.episodes[activeEpisode].acts.indices {
            for s in nextDoc.episodes[activeEpisode].acts[a].scenes.indices {
                var newElements: [ScriptElement] = []
                let oldElements = nextDoc.episodes[activeEpisode].acts[a].scenes[s].elements
                newElements.reserveCapacity(oldElements.count)

                for element in oldElements {
                    let nsText = element.text as NSString
                    var localMatches: [NSRange] = []
                    var searchLoc = 0
                    while searchLoc < nsText.length {
                        let found = nsText.range(
                            of: normalizedQuery,
                            options: options,
                            range: NSRange(location: searchLoc, length: nsText.length - searchLoc),
                            locale: Self.searchLocale
                        )
                        if found.location == NSNotFound || found.length == 0 { break }
                        localMatches.append(found)
                        searchLoc = NSMaxRange(found)
                    }

                    guard !localMatches.isEmpty else {
                        newElements.append(element)
                        continue
                    }

                    totalReplacements += localMatches.count

                    if replacementLines.count == 1 {
                        var updated = element
                        for match in localMatches.reversed() {
                            let currentLen = updated.text.utf16.count
                            let prefix = updated.slice(NSRange(location: 0, length: match.location))
                            let matchedSlice = updated.slice(match)
                            let suffix = updated.slice(NSRange(location: NSMaxRange(match), length: max(0, currentLen - NSMaxRange(match))))
                            var inherited = matchedSlice.first?.attributes ?? prefix.last?.attributes ?? suffix.first?.attributes ?? [:]
                            inherited.removeValue(forKey: "characterExtension")
                            var combined = prefix
                            if !cleanReplacement.isEmpty {
                                combined.append(TextRun(text: cleanReplacement, attributes: inherited))
                            }
                            combined.append(contentsOf: suffix)
                            updated.runs = normalized(combined, as: updated.type)
                        }
                        newElements.append(updated)
                    } else {
                        // Split across multiple paragraphs while preserving element type and metadata on the first paragraph.
                        var segments: [[TextRun]] = [[]]
                        var cursor = 0
                        for match in localMatches {
                            if match.location > cursor {
                                segments[segments.count - 1].append(contentsOf: element.slice(NSRange(location: cursor, length: match.location - cursor)))
                            }
                            let matchedSlice = element.slice(match)
                            var inherited = matchedSlice.first?.attributes ?? segments[segments.count - 1].last?.attributes ?? [:]
                            inherited.removeValue(forKey: "characterExtension")
                            for (lineIdx, lineText) in replacementLines.enumerated() {
                                if lineIdx > 0 { segments.append([]) }
                                if !lineText.isEmpty {
                                    segments[segments.count - 1].append(TextRun(text: lineText, attributes: inherited))
                                }
                            }
                            cursor = NSMaxRange(match)
                        }
                        if cursor < nsText.length {
                            segments[segments.count - 1].append(contentsOf: element.slice(NSRange(location: cursor, length: nsText.length - cursor)))
                        }
                        for (segIdx, segRuns) in segments.enumerated() {
                            var part = segIdx == 0 ? element : ScriptElement(type: element.type)
                            part.runs = normalized(segRuns, as: part.type)
                            newElements.append(part)
                        }
                    }
                }
                nextDoc.episodes[activeEpisode].acts[a].scenes[s].elements = newElements
            }
        }

        guard totalReplacements > 0 else { return 0 }

        let oldSelection = view?.selectedRange() ?? NSRange(location: 0, length: 0)
        commitFormattedDocument(nextDoc, selection: oldSelection)
        return totalReplacements
    }

    // MARK: - Smart Screenplay Paste & Format Assistant / Reformat

    private func commitFormattedDocument(_ nextDoc: StudioDocument, selection targetSelection: NSRange) {
        activeCoalesce = nil
        view?.smartType.dismiss()
        let old = document
        let previousEpisode = activeEpisode
        let oldSelection = view?.selectedRange() ?? NSRange(location: 0, length: 0)
        history.beginUndoGrouping()
        history.registerUndo(withTarget: undoBox) { $0.target?.restore(old, episode: previousEpisode, selection: oldSelection) }
        history.endUndoGrouping()

        document = nextDoc
        documentRevision &+= 1
        structureRevision &+= 1
        projection = TextStorageProjection(nextDoc, episode: activeEpisode)
        smartTypeCache.invalidate()
        renderAll()
        if let view {
            let clamped = clampSelection(targetSelection, maxLength: view.textStorage?.length ?? 0)
            view.setSelectedRange(clamped)
            view.scrollRangeToVisible(clamped)
            syncTypingStyle()
            view.didChangeText()
        }
        onChange?(document)
    }

    func activeEpisodeParagraphs() -> [ScriptElement] {
        projection.rows.map { document[$0] }
    }

    func selectAndHighlightParagraph(at rowIndex: Int) {
        guard let view, projection.rows.indices.contains(rowIndex) else { return }
        let row = projection.rows[rowIndex]
        let range = NSRange(location: row.start, length: row.length)
        view.setSelectedRange(range)
        view.scrollRangeToVisible(range)
        syncTypingStyle()
    }

    func insertSmartScreenplayElements(_ parsed: [ScriptElement], at range: NSRange) {
        guard !parsed.isEmpty,
              let lastRow = projection.rows.last,
              range.location >= 0, NSMaxRange(range) <= lastRow.end else { return }
        activeCoalesce = nil
        view?.smartType.dismiss()

        let lo = projection.row(at: range.location)
        let hi = projection.row(at: NSMaxRange(range))
        let first = projection.rows[lo]
        let last = projection.rows[hi]
        let left = document[first]
        let right = document[last]

        let prefix = left.slice(NSRange(location: 0, length: range.location - first.start))
        let suffix = right.slice(NSRange(location: NSMaxRange(range) - last.start, length: last.end - NSMaxRange(range)))

        let normalizedParsed: [ScriptElement] = parsed.map { item in
            let cleanText = SmartScreenplayParser.trimHorizontalWhitespace(SmartScreenplayParser.normalizeNFC(item.text))
            var el = ScriptElement(id: UUID(), type: item.type, runs: [TextRun(text: cleanText)], attributes: item.attributes, sourceMetadata: item.sourceMetadata)
            el.runs = normalized(el.runs, as: el.type)
            return el
        }

        let trimmedLeft = SmartScreenplayParser.trimHorizontalWhitespace(left.text)
        let replacesCurrentCleanly = (lo == hi && trimmedLeft.isEmpty)
            || (lo == hi && left.type == .parenthetical && trimmedLeft == "()")
            || (prefix.isEmpty && suffix.isEmpty)

        var elements: [ScriptElement] = []
        let caret: Int
        if replacesCurrentCleanly {
            elements = normalizedParsed
            caret = first.start + elements.reduce(max(0, elements.count - 1)) { $0 + $1.text.utf16.count }
        } else {
            if !prefix.isEmpty {
                var head = left
                head.runs = normalized(prefix, as: left.type)
                elements.append(head)
            }
            elements.append(contentsOf: normalizedParsed)
            caret = first.start + elements.reduce(max(0, elements.count - 1)) { $0 + $1.text.utf16.count }
            if !suffix.isEmpty {
                var tail = ScriptElement(type: right.type)
                tail.runs = normalized(suffix, as: right.type)
                elements.append(tail)
            }
        }

        apply(lo...hi, elements, caret: caret, coalesceable: false, endedWithSpace: false, recordUndo: true)
    }

    @discardableResult
    func reformatSelection() -> Int {
        guard let view, !projection.rows.isEmpty else { return 0 }
        finalizeMarkedTextIfNeeded()
        let range = view.selectedRange()
        guard range.length > 0 else { return 0 }

        let lo = projection.row(at: range.location)
        let hi = projection.row(at: max(range.location, NSMaxRange(range) - 1))
        let original = (lo...hi).map { document[projection.rows[$0]] }
        let parsed = SmartScreenplayParser.reformat(paragraphs: original)
        guard !parsed.isEmpty else { return 0 }

        let reformatted: [ScriptElement] = parsed.map { item in
            let cleanText = SmartScreenplayParser.trimHorizontalWhitespace(SmartScreenplayParser.normalizeNFC(item.text))
            var el = ScriptElement(id: UUID(), type: item.type, runs: [TextRun(text: cleanText)])
            el.runs = normalized(el.runs, as: el.type)
            return el
        }

        let unchanged = original.count == reformatted.count
            && zip(original, reformatted).allSatisfy { $0.type == $1.type && $0.text.utf8.elementsEqual($1.text.utf8) }
        guard !unchanged else { return 0 }

        var nextDoc = document
        nextDoc.replace(projection.rows[lo...hi], with: reformatted)
        let startOffset = projection.rows[lo].start
        let newLength = reformatted.reduce(max(0, reformatted.count - 1)) { $0 + $1.text.utf16.count }
        commitFormattedDocument(nextDoc, selection: NSRange(location: startOffset, length: newLength))
        return reformatted.count
    }

    @discardableResult
    func reformatActiveEpisode() -> Int {
        guard document.episodes.indices.contains(activeEpisode) else { return 0 }
        finalizeMarkedTextIfNeeded()

        var nextDoc = document
        var totalElements = 0
        var anyChanged = false

        for a in nextDoc.episodes[activeEpisode].acts.indices {
            let act = nextDoc.episodes[activeEpisode].acts[a]
            let originalElements = act.scenes.flatMap(\.elements)
            guard !originalElements.isEmpty else { continue }

            var explicitSceneNumbersByHeading: [String: [String]] = [:]
            for scene in act.scenes {
                if let num = scene.number, !num.isEmpty,
                   let heading = scene.elements.first(where: { $0.type == .sceneHeading })?.text {
                    let key = SmartScreenplayParser.trimHorizontalWhitespace(SmartScreenplayParser.normalizeNFC(heading)).uppercased(with: Locale(identifier: "en_US_POSIX"))
                    explicitSceneNumbersByHeading[key, default: []].append(num)
                }
            }

            let parsed = SmartScreenplayParser.reformat(paragraphs: originalElements)
            let reformatted: [ScriptElement]
            if parsed.isEmpty {
                reformatted = [ScriptElement(id: originalElements[0].id, type: originalElements[0].type, runs: [TextRun(text: "")])]
            } else {
                reformatted = parsed.map { item in
                    let cleanText = SmartScreenplayParser.trimHorizontalWhitespace(SmartScreenplayParser.normalizeNFC(item.text))
                    var el = ScriptElement(id: UUID(), type: item.type, runs: [TextRun(text: cleanText)])
                    el.runs = normalized(el.runs, as: el.type)
                    return el
                }
            }

            totalElements += reformatted.count
            let actUnchanged = originalElements.count == reformatted.count
                && zip(originalElements, reformatted).allSatisfy { $0.type == $1.type && $0.text.utf8.elementsEqual($1.text.utf8) }
            if !actUnchanged {
                anyChanged = true
                var rebuiltScenes: [Scene] = []
                for el in reformatted {
                    if el.type == .sceneHeading {
                        let key = el.text.uppercased(with: Locale(identifier: "en_US_POSIX"))
                        var num: String? = nil
                        if var list = explicitSceneNumbersByHeading[key], !list.isEmpty {
                            num = list.removeFirst()
                            explicitSceneNumbersByHeading[key] = list
                        }
                        rebuiltScenes.append(Scene(number: num, heading: el.text, elements: [el]))
                    } else {
                        if rebuiltScenes.isEmpty {
                            rebuiltScenes.append(Scene(elements: [el]))
                        } else {
                            rebuiltScenes[rebuiltScenes.count - 1].elements.append(el)
                        }
                    }
                }
                nextDoc.episodes[activeEpisode].acts[a].scenes = rebuiltScenes
            }
        }

        guard anyChanged else { return 0 }
        commitFormattedDocument(nextDoc, selection: NSRange(location: 0, length: 0))
        return totalElements
    }

    @discardableResult
    func fixFormatIssue(_ issue: FormatIssue) -> Bool {
        guard projection.rows.indices.contains(issue.paragraphIndex) else { return false }
        finalizeMarkedTextIfNeeded()
        let row = projection.rows[issue.paragraphIndex]
        let current = document[row]
        guard current.id == issue.elementID else { return false }

        var nextDoc = document
        if issue.removesParagraph {
            guard projection.rows.count > 1 else { return false }
            nextDoc.episodes[row.episode].acts[row.act].scenes[row.scene].elements.remove(at: row.index)
            pruneEmptyContainers(in: &nextDoc, episodeIndex: activeEpisode)
            commitFormattedDocument(nextDoc, selection: NSRange(location: row.start, length: 0))
            return true
        }

        let singleIssue = FormatIssue(
            id: issue.id,
            paragraphIndex: 0,
            elementID: issue.elementID,
            elementType: issue.elementType,
            kind: issue.kind,
            excerpt: issue.excerpt,
            suggestedType: issue.suggestedType,
            removesParagraph: issue.removesParagraph
        )
        guard var updated = SmartScreenplayParser.fix(issue: singleIssue, in: [current]).first else { return false }
        updated.runs = normalized(updated.runs, as: updated.type)
        guard updated != current else { return false }
        nextDoc.episodes[row.episode].acts[row.act].scenes[row.scene].elements[row.index] = updated
        commitFormattedDocument(nextDoc, selection: NSRange(location: row.start, length: updated.text.utf16.count))
        return true
    }

    @discardableResult
    func fixAllFormatIssues() -> Int {
        guard document.episodes.indices.contains(activeEpisode) else { return 0 }
        finalizeMarkedTextIfNeeded()
        let original = activeEpisodeParagraphs()
        let (fixedRaw, fixedCount) = SmartScreenplayParser.fixAll(paragraphs: original)
        guard fixedCount > 0 else { return 0 }

        var fixedByID: [UUID: ScriptElement] = [:]
        fixedByID.reserveCapacity(fixedRaw.count)
        for item in fixedRaw {
            var el = item
            el.runs = normalized(el.runs, as: el.type)
            fixedByID[el.id] = el
        }

        var nextDoc = document
        for a in nextDoc.episodes[activeEpisode].acts.indices {
            for s in nextDoc.episodes[activeEpisode].acts[a].scenes.indices {
                nextDoc.episodes[activeEpisode].acts[a].scenes[s].elements =
                    nextDoc.episodes[activeEpisode].acts[a].scenes[s].elements.compactMap { fixedByID[$0.id] }
            }
        }
        pruneEmptyContainers(in: &nextDoc, episodeIndex: activeEpisode)

        guard nextDoc != document else { return 0 }
        commitFormattedDocument(nextDoc, selection: NSRange(location: 0, length: 0))
        return fixedCount
    }

    @discardableResult
    func reassignParagraph(at rowIndex: Int, to type: ElementType) -> Bool {
        guard projection.rows.indices.contains(rowIndex) else { return false }
        finalizeMarkedTextIfNeeded()
        let row = projection.rows[rowIndex]
        let current = document[row]
        var updated = current
        var cleanText = SmartScreenplayParser.trimHorizontalWhitespace(SmartScreenplayParser.normalizeNFC(current.text))
        if type == .parenthetical && !document.layoutMode.isLiterary && !cleanText.isEmpty,
           !(cleanText.hasPrefix("(") && cleanText.hasSuffix(")")) {
            cleanText = "(\(cleanText))"
        }
        updated.type = type
        updated.runs = normalized([TextRun(text: cleanText)], as: type)
        guard updated != current else { return false }

        var nextDoc = document
        nextDoc.episodes[row.episode].acts[row.act].scenes[row.scene].elements[row.index] = updated
        commitFormattedDocument(nextDoc, selection: NSRange(location: row.start, length: updated.text.utf16.count))
        return true
    }

    func setAVScriptTable(_ table: AVScriptTable) {
        let existing = document.customData[StudioDocument.avScriptTableCustomDataKey]
        let encoded = table.toJSONValue(preserving: existing)
        guard existing != encoded else { return }
        document.customData[StudioDocument.avScriptTableCustomDataKey] = encoded
        documentRevision &+= 1
        onChange?(document)
    }

    private func pruneEmptyContainers(in doc: inout StudioDocument, episodeIndex: Int) {
        guard doc.episodes.indices.contains(episodeIndex) else { return }
        for a in doc.episodes[episodeIndex].acts.indices.reversed() {
            doc.episodes[episodeIndex].acts[a].scenes.removeAll { $0.elements.isEmpty }
            if doc.episodes[episodeIndex].acts[a].scenes.isEmpty {
                doc.episodes[episodeIndex].acts.remove(at: a)
            }
        }
        if doc.episodes[episodeIndex].acts.isEmpty {
            doc.episodes[episodeIndex].acts = [Act(scenes: [Scene(elements: [ScriptElement(type: .action, runs: [TextRun(text: "")])])])]
        }
    }
}
