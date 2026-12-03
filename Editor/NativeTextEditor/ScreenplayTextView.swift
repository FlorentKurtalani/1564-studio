import AppKit

@MainActor
final class ScreenplayTextView: NSTextView {
    let pageDecoration = PageBreakDecoration()
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if pageDecoration.hasDecorations { pageDecoration.draw(in: self, dirty: dirtyRect) }
    }

    private var currentCaretLineHeight: CGFloat {
        let rows = adapter.projection.rows
        guard !rows.isEmpty else { return ElementMetrics.lineHeight }
        let row = rows[adapter.projection.row(at: selectedRange().location)]
        let type = adapter.document[row].type
        let layoutMode = adapter.document.layoutMode
        let profile = adapter.document.typographyProfile
        let style = profile.resolved(for: type)
        let metrics = ElementMetrics.for(type, layoutMode: layoutMode, typography: profile)
        return ElementMetrics.lineHeight(for: style, lineHeightMultiple: metrics.lineHeightMultiple)
    }

    private func clampedCaretRect(_ rect: NSRect) -> NSRect {
        let lineHeight = currentCaretLineHeight
        guard rect.height > lineHeight + 4 else { return rect }
        var caret = rect
        caret.origin.y = caret.maxY - lineHeight
        caret.size.height = lineHeight
        return caret
    }

    override func drawInsertionPoint(in rect: NSRect, color: NSColor, turnedOn flag: Bool) {
        super.drawInsertionPoint(in: clampedCaretRect(rect), color: color, turnedOn: flag)
    }

    override func setNeedsDisplay(_ rect: NSRect, avoidAdditionalLayout flag: Bool) {
        let lineHeight = currentCaretLineHeight
        let target = (rect.width <= 3 && rect.height > lineHeight + 4) ? clampedCaretRect(rect) : rect
        super.setNeedsDisplay(target, avoidAdditionalLayout: flag)
    }

    override func scrollRangeToVisible(_ range: NSRange) {
        let length = textStorage?.length ?? 0
        guard length > 0 else { return }
        if let layout = layoutManager, layout.firstUnlaidCharacterIndex() == 0 {
            layout.ensureLayout(forCharacterRange: NSRange(location: 0, length: 1))
        }
        let loc = max(0, min(range.location, length))
        let len = max(0, min(range.length, length - loc))
        super.scrollRangeToVisible(NSRange(location: loc, length: len))
    }
    let smartType = SmartTypePopoverController()
    override func keyDown(with event: NSEvent) {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if modifiers.isEmpty, smartType.handle(event.keyCode) { return }
        smartType.dismiss()
        super.keyDown(with: event)
    }
    override func mouseDown(with event: NSEvent) {
        smartType.dismiss()
        adapter.breakUndoCoalescing()
        super.mouseDown(with: event)
    }
    override func resignFirstResponder() -> Bool { smartType.dismiss(); return super.resignFirstResponder() }
    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil { smartType.dismiss() }
        super.viewWillMove(toWindow: newWindow)
    }
    override func didChangeText() { super.didChangeText(); smartType.refresh() }
    private(set) var adapter: TextSystemAdapter
    private var stagingComposition = false
    private var composition: (range: NSRange, original: NSAttributedString, selection: NSRange)?
    private static let fragment = NSPasteboard.PasteboardType("studio.1564.elements.v1")

    override init(frame frameRect: NSRect, textContainer container: NSTextContainer?) {
        adapter = TextSystemAdapter(StudioDocument())
        super.init(frame: frameRect, textContainer: container)
    }

    init(document: StudioDocument, renderImmediately: Bool = true) {
        adapter = TextSystemAdapter(document)
        super.init(frame: NSRect(x: 0, y: 0, width: A4Geometry.width, height: A4Geometry.height))
        adapter = TextSystemAdapter(document)
        if let layout = layoutManager {
            layout.allowsNonContiguousLayout = true
            layout.usesFontLeading = false
            layout.delegate = pageDecoration
        }
        if let container = textContainer {
            container.size = NSSize(width: A4Geometry.width, height: CGFloat.greatestFiniteMagnitude)
            container.widthTracksTextView = true
            container.lineFragmentPadding = 0
        }
        textContainerInset = NSSize(width: A4Geometry.containerInset, height: A4Geometry.containerInset)
        adapter.view = self
        smartType.editor = self
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        isRichText = false
        importsGraphics = false
        allowsUndo = false // The adapter registers text and structural edits on the same undoManager.
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
        if renderImmediately { adapter.renderAll() }
    }

    required init?(coder: NSCoder) { fatalError("Use init(document:)") }
    override var undoManager: UndoManager? { stagingComposition ? nil : adapter.history }

    @objc func undo(_ sender: Any?) {
        if hasMarkedText() { unmarkText() }
        adapter.history.undo()
    }

    @objc func redo(_ sender: Any?) {
        if hasMarkedText() { unmarkText() }
        adapter.history.redo()
    }

    @objc func applyElementFormat(_ sender: NSMenuItem) {
        let all = ElementType.allCases
        guard all.indices.contains(sender.tag) else { return }
        if hasMarkedText() { unmarkText(); return }
        adapter.format(all[sender.tag], selection: selectedRange())
    }

    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(undo(_:)) { return adapter.history.canUndo }
        if item.action == #selector(redo(_:)) { return adapter.history.canRedo }
        if item.action == #selector(applyElementFormat(_:)) { return !adapter.projection.rows.isEmpty }
        if item.action == #selector(paste(_:)) || item.action == #selector(pasteAsPlainText(_:)) {
            return NSPasteboard.general.string(forType: .string) != nil
        }
        return super.validateUserInterfaceItem(item)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.numericPad, .capsLock])
        if flags == .command, let key = event.charactersIgnoringModifiers, let type = ElementTransitionTable.shortcuts[key] {
            if hasMarkedText() { unmarkText(); return true }
            adapter.format(type, selection: selectedRange())
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        smartType.dismiss()
        if composition == nil, let storage = textStorage {
            let original = replacementRange.location == NSNotFound ? self.selectedRange() : replacementRange
            guard original.location != NSNotFound, original.location <= storage.length,
                  original.length <= storage.length - original.location else { return }
            composition = (original, storage.attributedSubstring(from: original), self.selectedRange())
        }
        let wasStaging = stagingComposition
        stagingComposition = true
        defer { stagingComposition = wasStaging }
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
    }

    private func finishComposition(_ value: String?) {
        guard let pending = composition, let storage = textStorage else { return }
        let marked = markedRange()
        let markedText = hasMarkedText() && marked.location != NSNotFound && NSMaxRange(marked) <= storage.length
            ? (storage.string as NSString).substring(with: marked)
            : nil
        stagingComposition = true
        super.unmarkText()
        composition = nil

        // AppKit may change the marked span while unmarking. Measure the span
        // again between the unchanged prefix and suffix of the model.
        let originalLength = adapter.projection.rows.last?.end ?? 0
        let suffixLength = originalLength - NSMaxRange(pending.range)
        let end = storage.length - suffixLength
        guard !hasMarkedText(), suffixLength >= 0,
              pending.range.location <= end, end <= storage.length else {
            stagingComposition = false
            adapter.renderAll()
            return
        }
        let safeRange = NSRange(location: pending.range.location, length: end - pending.range.location)
        let actual = storage.attributedSubstring(from: safeRange)
        let committed = value ?? markedText ?? actual.string
        if !actual.isEqual(to: pending.original) {
            storage.replaceCharacters(in: safeRange, with: pending.original)
        }
        let start = min(pending.selection.location, storage.length)
        setSelectedRange(NSRange(location: start, length: min(pending.selection.length, storage.length - start)))
        stagingComposition = false
        if !committed.utf8.elementsEqual(pending.original.string.utf8) {
            adapter.replace(pending.range, text: committed)
        } else {
            setSelectedRange(NSRange(location: NSMaxRange(pending.range), length: 0))
            adapter.syncTypingStyle()
        }
    }

    override func unmarkText() {
        if composition != nil && !stagingComposition { finishComposition(nil) }
        else { super.unmarkText() }
    }

    override func insertText(_ string: Any, replacementRange: NSRange) {
        let value = (string as? NSAttributedString)?.string ?? string as? String ?? ""
        if composition != nil && !stagingComposition { finishComposition(value); return }
        if stagingComposition { super.insertText(string, replacementRange: replacementRange); return }
        adapter.replace(replacementRange.location == NSNotFound ? selectedRange() : replacementRange, text: value)
    }

    override func shouldChangeText(in affectedCharRange: NSRange, replacementString: String?) -> Bool {
        if stagingComposition { return super.shouldChangeText(in: affectedCharRange, replacementString: replacementString) }
        if hasMarkedText() { unmarkText() }
        if let replacementString {
            let maxLen = textStorage?.length ?? 0
            let loc = min(max(0, affectedCharRange.location), maxLen)
            let len = min(max(0, affectedCharRange.length), maxLen - loc)
            adapter.replace(NSRange(location: loc, length: len), text: replacementString)
        }
        return false
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        if hasMarkedText() { unmarkText() }
        let pboard = sender.draggingPasteboard
        guard let text = pboard.string(forType: .string) else { return false }
        let dropPoint = convert(sender.draggingLocation, from: nil)
        let dropIndex = characterIndexForInsertion(at: dropPoint)
        let fragment = decodeFragment(from: pboard, matching: text)
        if (sender.draggingSource as AnyObject?) === self {
            let sourceRange = selectedRange()
            guard sourceRange.length > 0 else { return false }
            if dropIndex >= sourceRange.location && dropIndex <= NSMaxRange(sourceRange) { return false }
            let isCopy = sender.draggingSourceOperationMask.contains(.copy) && NSEvent.modifierFlags.contains(.option)
            if isCopy {
                adapter.replace(NSRange(location: dropIndex, length: 0), text: text, fragment: fragment)
            } else {
                adapter.move(from: sourceRange, to: dropIndex, text: text, fragment: fragment)
            }
            return true
        }
        adapter.replace(NSRange(location: dropIndex, length: 0), text: text, fragment: fragment)
        return true
    }

    override func insertNewline(_ sender: Any?) {
        if hasMarkedText() { unmarkText(); return }
        adapter.newline(selectedRange())
    }
    override func insertTab(_ sender: Any?) {
        if hasMarkedText() { unmarkText(); return }
        guard !adapter.projection.rows.isEmpty else { return }
        let range = selectedRange()
        let row = adapter.projection.rows[adapter.projection.row(at: range.location)]
        if range.length == 0, let next = ElementTransitionTable.tab(adapter.document[row], layoutMode: adapter.document.layoutMode) {
            adapter.format(next, selection: range)
        } else { insertText("\t", replacementRange: range) }
    }
    override func deleteBackward(_ sender: Any?) {
        let range = selectedRange()
        if !hasMarkedText(), !adapter.projection.rows.isEmpty,
           range.length == 0, range.location > 0, range.location < string.utf16.count {
            let pair = NSRange(location: range.location - 1, length: 2)
            let row = adapter.projection.rows[adapter.projection.row(at: range.location)]
            if adapter.document[row].type == .parenthetical, (string as NSString).substring(with: pair) == "()" {
                adapter.replace(pair, text: "")
                return
            }
        }
        super.deleteBackward(sender)
    }

    override func writeSelection(to pboard: NSPasteboard, types: [NSPasteboard.PasteboardType]) -> Bool {
        let range = selectedRange()
        guard range.length > 0, !hasMarkedText(), !adapter.projection.rows.isEmpty else { return false }
        pboard.declareTypes([.string], owner: nil)
        guard pboard.setString((string as NSString).substring(with: range), forType: .string) else { return false }
        let lo = adapter.projection.row(at: range.location), hi = adapter.projection.row(at: NSMaxRange(range))
        let elements = (lo...hi).map { i -> ScriptElement in
            let row = adapter.projection.rows[i]
            let start = max(0, range.location - row.start)
            let end = min(row.length, NSMaxRange(range) - row.start)
            var part = adapter.document[row]
            part.runs = part.slice(NSRange(location: start, length: end - start))
            return part
        }
        if let data = try? JSONEncoder().encode(elements) {
            pboard.addTypes([Self.fragment], owner: nil)
            pboard.setData(data, forType: Self.fragment)
        }
        return true
    }

    private func decodeFragment(from pboard: NSPasteboard, matching text: String) -> [ScriptElement]? {
        guard let data = pboard.data(forType: Self.fragment),
              let elements = try? JSONDecoder().decode([ScriptElement].self, from: data),
              !elements.isEmpty, elements.allSatisfy({ !$0.text.contains("\n") && !$0.text.contains("\r") }),
              elements.map(\.text).joined(separator: "\n") == text else { return nil }
        return elements
    }

    @discardableResult
    func paste(from pboard: NSPasteboard, smart: Bool) -> Bool {
        guard let text = pboard.string(forType: .string) else { return false }
        if hasMarkedText() { unmarkText() }
        if !smart {
            adapter.replace(selectedRange(), text: text, fragment: nil)
            return true
        }
        if let fragment = decodeFragment(from: pboard, matching: text) {
            adapter.replace(selectedRange(), text: text, fragment: fragment)
            return true
        }
        if !adapter.document.layoutMode.isLiterary,
           let parsed = SmartScreenplayParser.parseIfScreenplay(text) {
            adapter.insertSmartScreenplayElements(parsed, at: selectedRange())
            return true
        }
        adapter.replace(selectedRange(), text: text, fragment: nil)
        return true
    }

    override func paste(_ sender: Any?) {
        _ = paste(from: .general, smart: true)
    }

    override func pasteAsPlainText(_ sender: Any?) {
        _ = paste(from: .general, smart: false)
    }

    override func readSelection(from pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        paste(from: pboard, smart: true)
    }
}
