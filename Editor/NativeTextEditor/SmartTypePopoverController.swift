import AppKit

@MainActor
final class SmartTypePopoverController: NSObject {
    weak var editor: ScreenplayTextView?
    private let list = NSStackView()
    private var panel: NSPanel?
    private var suggestion: Completion?
    private var anchorRect: NSRect = .zero
    private var selected = 0

    func dismiss() {
        guard suggestion != nil || panel?.isVisible == true else { return }
        if let panel {
            panel.parent?.removeChildWindow(panel)
            panel.orderOut(nil)
        }
        suggestion = nil
    }

    func refresh() {
        dismiss()
        guard let v = editor, !v.hasMarkedText(), let window = v.window, window.isVisible,
              window.firstResponder === v, v.selectedRange().length == 0,
              !v.adapter.projection.rows.isEmpty else { return }
        let caret = v.selectedRange().location
        let row = v.adapter.projection.rows[v.adapter.projection.row(at: caret)]
        guard caret == row.end,
              let result = SmartTypeEngine.suggest(v.adapter.document, row: row,
                                                   prefix: v.adapter.document[row].text,
                                                   cache: v.adapter.smartTypeCache) else { return }
        suggestion = result
        selected = 0
        if panel == nil {
            let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = true
            p.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            list.orientation = .vertical
            list.alignment = .leading
            list.spacing = 2
            list.edgeInsets = NSEdgeInsets(top: 6, left: 10, bottom: 6, right: 10)
            list.wantsLayer = true
            list.layer?.cornerRadius = StudioBrand.radiusCompact
            list.layer?.backgroundColor = StudioBrand.bgElevated.cgColor
            list.layer?.borderWidth = 1
            list.layer?.borderColor = StudioBrand.borderSubtle.cgColor
            p.contentView = list
            panel = p
        }
        anchorRect = v.firstRect(forCharacterRange: v.selectedRange(), actualRange: nil)
        draw()
        if let panel {
            window.addChildWindow(panel, ordered: .above)
            panel.orderFront(nil)
        }
    }

    private func draw() {
        guard let choices = suggestion?.choices, let panel else { return }
        for view in list.arrangedSubviews {
            list.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        let palette = StudioSheetPalette.current
        panel.appearance = AppThemeMode.current.nsAppearance
        list.layer?.backgroundColor = palette.cardBg.cgColor
        list.layer?.borderColor = palette.borderColor.cgColor
        let start = max(0, selected - 4)
        for i in start..<min(start + 5, choices.count) {
            let button = NSButton(title: choices[i], target: self, action: #selector(click(_:)))
            button.tag = i
            button.isBordered = false
            button.font = .systemFont(ofSize: 12.5, weight: i == selected ? .semibold : .regular)
            button.contentTintColor = i == selected ? palette.accent : palette.primaryText
            list.addArrangedSubview(button)
        }
        let fitting = list.fittingSize
        let size = NSSize(width: max(190, fitting.width), height: fitting.height)
        let visible = editor?.window?.screen?.visibleFrame ?? NSScreen.main?.visibleFrame
        var x = anchorRect.minX
        var y = anchorRect.minY - size.height
        if let visible {
            x = min(max(x, visible.minX + 8), max(visible.minX + 8, visible.maxX - size.width - 8))
            if y < visible.minY + 8 {
                y = min(anchorRect.maxY + 4, visible.maxY - size.height - 8)
            }
            y = max(y, visible.minY + 8)
        }
        panel.setFrame(NSRect(origin: NSPoint(x: x, y: y), size: size), display: true)
    }

    @objc private func click(_ sender: NSButton) { selected = sender.tag; accept(advanceToDialogue: false) }

    private func accept(advanceToDialogue: Bool) {
        guard let v = editor, let s = suggestion, !v.hasMarkedText() else { dismiss(); return }
        let value = s.choices[selected]
        let rowIndex = v.adapter.projection.row(at: s.range.location)
        let isCharacterName = !s.isExtension
            && s.targetElementType == nil
            && v.adapter.projection.rows.indices.contains(rowIndex)
            && v.adapter.document[v.adapter.projection.rows[rowIndex]].type == .character
        dismiss()
        if let targetType = s.targetElementType {
            let triggers = v.adapter.document.smartTypeConfig.resolvedActionIntroTriggers()
            let isBareIntro = targetType == .sceneHeading
                && triggers.contains { Normalization.key($0) == Normalization.key(value) }
            let inserted = value + (isBareIntro ? s.suffix : "")
            v.adapter.replace(s.range, text: inserted, convertTo: targetType)
        } else if advanceToDialogue && isCharacterName {
            v.adapter.replace(s.range, text: value + "\n", transition: true)
        } else {
            let fragment = s.isExtension ? [ScriptElement(type: .character, runs: [TextRun(text: value, attributes: ["characterExtension": .string(value)])])] : nil
            v.adapter.replace(s.range, text: value + s.suffix, fragment: fragment)
        }
    }

    func handle(_ code: UInt16) -> Bool {
        guard let s = suggestion, let v = editor, !v.hasMarkedText(),
              v.selectedRange() == NSRange(location: NSMaxRange(s.range), length: 0) else { dismiss(); return false }
        switch code {
        case 125: selected = (selected + 1) % s.choices.count; draw()
        case 126: selected = (selected + s.choices.count - 1) % s.choices.count; draw()
        case 48: accept(advanceToDialogue: false)
        case 36, 76: accept(advanceToDialogue: true)
        case 53: dismiss()
        default: return false
        }
        return true
    }
}
