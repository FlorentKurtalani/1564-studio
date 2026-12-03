import AppKit

// MARK: - Padded Multiline Cell Field (Single Shared Window Field Editor)

@MainActor
private final class AVPaddedTextFieldCell: NSTextFieldCell {
    static let horizontalInset: CGFloat = 8
    static let verticalInset: CGFloat = 8

    override func drawingRect(forBounds rect: NSRect) -> NSRect {
        rect.insetBy(dx: Self.horizontalInset, dy: Self.verticalInset)
    }

    override func titleRect(forBounds rect: NSRect) -> NSRect {
        rect.insetBy(dx: Self.horizontalInset, dy: Self.verticalInset)
    }

    override func edit(
        withFrame rect: NSRect,
        in controlView: NSView,
        editor textObj: NSText,
        delegate: Any?,
        event: NSEvent?
    ) {
        let inset = drawingRect(forBounds: rect)
        super.edit(withFrame: inset, in: controlView, editor: textObj, delegate: delegate, event: event)
    }

    override func select(
        withFrame rect: NSRect,
        in controlView: NSView,
        editor textObj: NSText,
        delegate: Any?,
        start selStart: Int,
        length selLength: Int
    ) {
        let inset = drawingRect(forBounds: rect)
        super.select(withFrame: inset, in: controlView, editor: textObj, delegate: delegate, start: selStart, length: selLength)
    }
}

@MainActor
private final class AVCellTextField: NSTextField {
    override class var cellClass: AnyClass? {
        get { AVPaddedTextFieldCell.self }
        set {}
    }

    var columnID: String = AVScriptColumn.visualsID
    var onBecomeActive: ((AVCellTextField) -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        isEditable = true
        isSelectable = true
        isBordered = false
        isBezeled = false
        drawsBackground = false
        focusRingType = .none
        usesSingleLineMode = false
        lineBreakMode = .byWordWrapping
        allowsEditingTextAttributes = false
        importsGraphics = false
        maximumNumberOfLines = 0
        if let cell = cell as? NSTextFieldCell {
            cell.wraps = true
            cell.isScrollable = false
            cell.usesSingleLineMode = false
            cell.lineBreakMode = .byWordWrapping
        }
        translatesAutoresizingMaskIntoConstraints = false
    }

    required init?(coder: NSCoder) { fatalError() }

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        if ok {
            onBecomeActive?(self)
        }
        return ok
    }

    override func mouseDown(with event: NSEvent) {
        if currentEditor() == nil, let window {
            window.makeFirstResponder(self)
        }
        super.mouseDown(with: event)
    }
}

// MARK: - Virtualized Row Number & Editable Cell Views

@MainActor
private final class AVRowNumberCellView: NSTableCellView {
    let numberLabel = NSTextField(labelWithString: "")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        numberLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        numberLabel.alignment = .center
        numberLabel.isEditable = false
        numberLabel.isSelectable = false
        numberLabel.refusesFirstResponder = true
        numberLabel.translatesAutoresizingMaskIntoConstraints = false

        addSubview(numberLabel)
        NSLayoutConstraint.activate([
            numberLabel.topAnchor.constraint(equalTo: topAnchor, constant: 9),
            numberLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            numberLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4)
        ])
    }

    required init?(coder: NSCoder) { fatalError() }
}

@MainActor
private final class AVHeaderRenameTextField: NSTextField {
    let originalTitle: String

    init(title: String) {
        self.originalTitle = title
        super.init(frame: .zero)
        self.stringValue = title
    }

    required init?(coder: NSCoder) { fatalError() }
}

@MainActor
private final class AVCellFieldEditor: NSTextView {
    weak var tableEditor: AVTableEditorView?

    override init(frame frameRect: NSRect, textContainer container: NSTextContainer?) {
        super.init(frame: frameRect, textContainer: container)
        configure()
    }

    init() {
        super.init(frame: .zero)
        configure()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func configure() {
        isFieldEditor = true
        allowsUndo = false
        isRichText = false
        importsGraphics = false
        drawsBackground = false
        backgroundColor = .clear
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
    }

    override var undoManager: UndoManager? { tableEditor?.undoManager }

    @objc func undo(_ sender: Any?) {
        tableEditor?.performUndo()
    }

    @objc func redo(_ sender: Any?) {
        tableEditor?.performRedo()
    }

    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(undo(_:)) {
            return tableEditor?.canPerformUndo ?? false
        }
        if item.action == #selector(redo(_:)) {
            return tableEditor?.canPerformRedo ?? false
        }
        return super.validateUserInterfaceItem(item)
    }
}

@MainActor
private final class AVFocusFrameView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

@MainActor
private final class AVGridRowView: NSTableRowView {
    override var isOpaque: Bool { false }
    override func drawBackground(in dirtyRect: NSRect) {}
    override func drawSelection(in dirtyRect: NSRect) {}
    override func drawSeparator(in dirtyRect: NSRect) {}
}

@MainActor
private final class AVEditableCellView: NSTableCellView {
    let editableField = AVCellTextField(frame: .zero)
    private let focusFrameView = AVFocusFrameView(frame: .zero)

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        toolTip = nil

        focusFrameView.wantsLayer = true
        focusFrameView.layer?.backgroundColor = NSColor.clear.cgColor
        focusFrameView.layer?.borderWidth = 0
        focusFrameView.layer?.borderColor = NSColor.clear.cgColor
        focusFrameView.translatesAutoresizingMaskIntoConstraints = false

        addSubview(editableField)
        addSubview(focusFrameView)
        NSLayoutConstraint.activate([
            editableField.topAnchor.constraint(equalTo: topAnchor),
            editableField.leadingAnchor.constraint(equalTo: leadingAnchor),
            editableField.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -1),
            editableField.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -1),

            focusFrameView.topAnchor.constraint(equalTo: topAnchor),
            focusFrameView.leadingAnchor.constraint(equalTo: leadingAnchor),
            focusFrameView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -1),
            focusFrameView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -1)
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    func setFocused(_ focused: Bool, accentColor: NSColor) {
        focusFrameView.layer?.borderWidth = focused ? 1.5 : 0
        focusFrameView.layer?.borderColor = focused ? accentColor.cgColor : NSColor.clear.cgColor
    }
}

// MARK: - Native Pixel-Aligned Table & Header Views

@MainActor
private final class AVCornerView: NSView {
    var fillColor: NSColor = StudioSheetPalette.current.cardBg {
        didSet { needsDisplay = true }
    }
    var borderColor: NSColor = StudioSheetPalette.current.borderColor {
        didSet { needsDisplay = true }
    }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        fillColor.setFill()
        bounds.fill()
        borderColor.setFill()
        NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1).fill()
    }
}

@MainActor
private final class AVTableHeaderView: NSTableHeaderView, NSTextFieldDelegate {
    var palette: StudioSheetPalette = .current {
        didSet {
            inlineField?.textColor = palette.primaryText
            inlineField?.backgroundColor = palette.inputBg
            inlineField?.layer?.borderColor = palette.accent.cgColor
            needsDisplay = true
        }
    }
    var lang: AppLanguage = .current {
        didSet {
            updateHoverTooltip()
        }
    }
    var activeColumnIndex: Int? {
        didSet {
            if activeColumnIndex != oldValue { needsDisplay = true }
        }
    }
    var onSelectColumn: ((Int) -> Void)?
    var onWillBeginInlineRename: (() -> Void)?
    var onRenameColumn: ((Int, String) -> Void)?
    var onDeleteColumn: ((Int) -> Void)?
    var canDeleteColumn: (() -> Bool)?

    private(set) var inlineField: AVHeaderRenameTextField?
    private var editingColumnIndex: Int?
    private var hoveredColumnIndex: Int?
    private var hoverTrackingArea: NSTrackingArea?

    var hasModifiedInlineDraft: Bool {
        guard let field = inlineField else { return false }
        let liveText = (field.currentEditor() as? NSTextView)?.string ?? field.stringValue
        return liveText != field.originalTitle
    }

    override var isFlipped: Bool { true }

    static func surfaceColor(for palette: StudioSheetPalette) -> NSColor {
        palette.isLight ? palette.cardHoverBg : palette.cardBg
    }

    func verticalDividerX(forColumn col: Int) -> CGFloat {
        guard let tv = tableView, col >= 0, col < tv.numberOfColumns else { return 0 }
        let tableX = AVGridTableView.verticalDividerX(forColumn: col, in: tv)
        if tv.window != nil && tv.window === window {
            return floor(convert(NSPoint(x: tableX, y: 0), from: tv).x)
        }
        return tableX
    }

    private func columnBoundsInHeader(_ col: Int) -> NSRect {
        guard let tv = tableView, col >= 0, col < tv.numberOfColumns else { return .zero }
        let colRect = tv.rect(ofColumn: col)
        let originX: CGFloat
        if tv.window != nil && tv.window === window {
            originX = floor(convert(NSPoint(x: colRect.minX, y: 0), from: tv).x)
        } else {
            originX = floor(colRect.minX)
        }
        let maxX = (col < tv.numberOfColumns - 1) ? (verticalDividerX(forColumn: col) + 1) : bounds.maxX
        return NSRect(x: originX, y: 0, width: max(0, maxX - originX), height: bounds.height)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverTrackingArea {
            removeTrackingArea(hoverTrackingArea)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverTrackingArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        updateHover(at: convert(event.locationInWindow, from: nil))
        super.mouseMoved(with: event)
    }

    override func mouseEntered(with event: NSEvent) {
        updateHover(at: convert(event.locationInWindow, from: nil))
        super.mouseEntered(with: event)
    }

    override func mouseExited(with event: NSEvent) {
        if hoveredColumnIndex != nil {
            hoveredColumnIndex = nil
            needsDisplay = true
        }
        toolTip = nil
        super.mouseExited(with: event)
    }

    private func updateHover(at point: NSPoint) {
        guard let tv = tableView, editingColumnIndex == nil else {
            if hoveredColumnIndex != nil {
                hoveredColumnIndex = nil
                needsDisplay = true
            }
            toolTip = nil
            return
        }
        let col = column(at: point)
        let nextHover: Int? = (col >= 1 && col < tv.numberOfColumns) ? col : nil
        if hoveredColumnIndex != nextHover {
            hoveredColumnIndex = nextHover
            needsDisplay = true
        }
        updateHoverTooltip()
    }

    private func updateHoverTooltip() {
        if editingColumnIndex == nil, let col = hoveredColumnIndex, col >= 1 {
            toolTip = AppStrings.avRenameColumnHint(lang)
        } else {
            toolTip = nil
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        Self.surfaceColor(for: palette).setFill()
        bounds.fill()

        guard let tv = tableView else { return }
        let colCount = tv.numberOfColumns
        let numberAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold),
            .foregroundColor: palette.secondaryText
        ]
        let titleStyle = NSMutableParagraphStyle()
        titleStyle.lineBreakMode = .byTruncatingTail
        titleStyle.alignment = .left
        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11.5, weight: .semibold),
            .foregroundColor: palette.primaryText,
            .paragraphStyle: titleStyle
        ]

        for col in 0..<colCount {
            let rect = columnBoundsInHeader(col)
            guard rect.width > 0 else { continue }

            // Clean Brandbook surface for all headers; subtle neutral hover feedback on editable headers only.
            if col >= 1 && col == hoveredColumnIndex && editingColumnIndex == nil {
                palette.subtleHover.setFill()
                let fillWidth = max(0, rect.width - (col < colCount - 1 ? 1 : 0))
                NSRect(x: rect.minX, y: 0, width: fillWidth, height: max(0, bounds.height - 1)).fill()
            }

            if col == 0 {
                let text = "#" as NSString
                let size = text.size(withAttributes: numberAttrs)
                let drawPoint = NSPoint(
                    x: rect.minX + ((rect.width - size.width) / 2).rounded(),
                    y: rect.minY + ((rect.height - size.height) / 2).rounded()
                )
                text.draw(at: drawPoint, withAttributes: numberAttrs)
            } else if editingColumnIndex != col {
                let title = tv.tableColumns[col].title as NSString
                let size = title.size(withAttributes: titleAttrs)
                let textRect = NSRect(
                    x: rect.minX + 8,
                    y: rect.minY + ((rect.height - size.height) / 2).rounded(),
                    width: max(8, rect.width - 16),
                    height: size.height + 2
                )
                title.draw(with: textRect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: titleAttrs)
            }

            if col < colCount - 1 {
                let dividerX = verticalDividerX(forColumn: col)
                palette.borderColor.setFill()
                NSRect(x: dividerX, y: 0, width: 1, height: bounds.height).fill()
            }
        }

        palette.borderColor.setFill()
        NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1).fill()
    }

    override func mouseDown(with event: NSEvent) {
        guard let tv = tableView else { return }
        let point = convert(event.locationInWindow, from: nil)
        let col = column(at: point)

        // Check if near a resizable border between editable columns (col >= 1)
        if col >= 1 {
            let rect = columnBoundsInHeader(col)
            let nearRight = abs(point.x - rect.maxX) <= 4 && col < tv.numberOfColumns - 1
            let nearLeft = abs(point.x - rect.minX) <= 4 && col > 1
            if nearRight || nearLeft {
                finishInlineRename(commit: true)
                super.mouseDown(with: event)
                return
            }
        }

        // Column 0 ("#") is strictly locked, non-editable, and non-selectable
        guard col >= 1, col < tv.numberOfColumns else {
            finishInlineRename(commit: true)
            return
        }

        onSelectColumn?(col)
        if event.clickCount == 2 {
            beginInlineRename(column: col)
        } else {
            finishInlineRename(commit: true)
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        let col = column(at: point)
        return contextMenu(forColumn: col)
    }

    func contextMenu(forColumn col: Int) -> NSMenu? {
        guard let tv = tableView, col >= 1, col < tv.numberOfColumns else { return nil }
        onSelectColumn?(col)
        let menu = NSMenu()
        menu.autoenablesItems = false

        let renameItem = NSMenuItem(
            title: AppStrings.avRenameColumnMenuItem(lang),
            action: #selector(handleContextRenameColumn(_:)),
            keyEquivalent: ""
        )
        renameItem.target = self
        renameItem.tag = col
        menu.addItem(renameItem)

        let deleteItem = NSMenuItem(
            title: AppStrings.avDeleteColumnButton(lang),
            action: #selector(handleContextDeleteColumn(_:)),
            keyEquivalent: ""
        )
        deleteItem.target = self
        deleteItem.tag = col
        deleteItem.isEnabled = canDeleteColumn?() ?? false
        menu.addItem(deleteItem)

        return menu
    }

    @objc private func handleContextRenameColumn(_ sender: NSMenuItem) {
        beginInlineRename(column: sender.tag)
    }

    @objc private func handleContextDeleteColumn(_ sender: NSMenuItem) {
        finishInlineRename(commit: false)
        onDeleteColumn?(sender.tag)
    }

    func beginInlineRename(column col: Int) {
        guard let tv = tableView, col >= 1, col < tv.numberOfColumns else { return }
        finishInlineRename(commit: true)
        onWillBeginInlineRename?()
        let rect = columnBoundsInHeader(col)
        let field = AVHeaderRenameTextField(title: tv.tableColumns[col].title)
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = true
        field.backgroundColor = palette.inputBg
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 11.5, weight: .semibold)
        field.textColor = palette.primaryText
        field.usesSingleLineMode = true
        field.lineBreakMode = .byTruncatingTail
        field.delegate = self
        field.frame = NSRect(x: rect.minX + 6, y: 6, width: max(24, rect.width - 13), height: 20)
        field.wantsLayer = true
        field.layer?.cornerRadius = 4
        field.layer?.borderWidth = 1
        field.layer?.borderColor = palette.accent.cgColor
        addSubview(field)
        inlineField = field
        editingColumnIndex = col
        toolTip = nil
        needsDisplay = true
        window?.makeFirstResponder(field)
        field.currentEditor()?.selectAll(nil)
    }

    func finishInlineRename(commit: Bool) {
        guard let field = inlineField, let col = editingColumnIndex else { return }
        let proposed = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        inlineField = nil
        editingColumnIndex = nil
        field.delegate = nil
        field.removeFromSuperview()
        needsDisplay = true
        if commit && !proposed.isEmpty {
            onRenameColumn?(col, proposed)
        }
        if let tv = tableView, window?.firstResponder === field || window?.firstResponder === field.currentEditor() {
            window?.makeFirstResponder(tv)
        }
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        finishInlineRename(commit: true)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            finishInlineRename(commit: true)
            return true
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            finishInlineRename(commit: false)
            return true
        }
        return false
    }
}

@MainActor
private final class AVGridTableView: NSTableView {
    static func verticalDividerX(forColumn col: Int, in tableView: NSTableView) -> CGFloat {
        floor(tableView.rect(ofColumn: col).maxX) - 1
    }

    override func validateProposedFirstResponder(_ responder: NSResponder, for event: NSEvent?) -> Bool {
        if responder is AVCellTextField {
            return true
        }
        return super.validateProposedFirstResponder(responder, for: event)
    }

    override func noteHeightOfRows(withIndexesChanged indexSet: IndexSet) {
        super.noteHeightOfRows(withIndexesChanged: indexSet)
        setNeedsDisplay(visibleRect)
    }

    override func reloadData() {
        super.reloadData()
        setNeedsDisplay(visibleRect)
    }

    override func insertRows(at indexes: IndexSet, withAnimation animationOptions: NSTableView.AnimationOptions = []) {
        super.insertRows(at: indexes, withAnimation: animationOptions)
        setNeedsDisplay(visibleRect)
    }

    override func removeRows(at indexes: IndexSet, withAnimation animationOptions: NSTableView.AnimationOptions = []) {
        super.removeRows(at: indexes, withAnimation: animationOptions)
        setNeedsDisplay(visibleRect)
    }

    override func drawGrid(inClipRect clipRect: NSRect) {
        guard numberOfColumns > 0 else { return }
        gridColor.setFill()

        if gridStyleMask.contains(.solidVerticalGridLineMask) {
            for col in 0..<(numberOfColumns - 1) {
                let lineX = Self.verticalDividerX(forColumn: col, in: self)
                if lineX + 1 >= clipRect.minX && lineX <= clipRect.maxX {
                    NSRect(x: lineX, y: clipRect.minY, width: 1, height: clipRect.height).fill()
                }
            }
        }

        if gridStyleMask.contains(.solidHorizontalGridLineMask), numberOfRows > 0 {
            let visibleRows = rows(in: clipRect)
            if visibleRows.location != NSNotFound && visibleRows.length > 0 {
                let startRow = max(0, visibleRows.location - 1)
                let endRow = min(numberOfRows, visibleRows.location + visibleRows.length + 1)
                for row in startRow..<endRow {
                    let rowRect = rect(ofRow: row)
                    let lineY = floor(rowRect.maxY) - 1
                    if lineY + 1 >= clipRect.minY && lineY <= clipRect.maxY {
                        NSRect(x: clipRect.minX, y: lineY, width: clipRect.width, height: 1).fill()
                    }
                }
            }
        }
    }
}

// MARK: - High-Performance Virtualized AV Table Editor

@MainActor
final class AVTableEditorView: NSView, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate, NSUserInterfaceValidations {
    private static let rowDragType = NSPasteboard.PasteboardType("studio.1564.avrow.v1")
    static let numberColumnID = NSUserInterfaceItemIdentifier("av.number")
    private static let editableCellID = NSUserInterfaceItemIdentifier("av.editable.cell")
    static let numberColumnWidth: CGFloat = 44
    private static let minRowHeight: CGFloat = 42
    private static let cellFont = NSFont.systemFont(ofSize: 12.5, weight: .regular)
    private static let measureAttributes: [NSAttributedString.Key: Any] = {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byWordWrapping
        return [.font: cellFont, .paragraphStyle: style]
    }()

    private final class UndoTargetBox {
        weak var owner: AVTableEditorView?
        init(_ owner: AVTableEditorView) { self.owner = owner }
    }

    private(set) var table: AVScriptTable
    private let sharedUndoManager: UndoManager
    private lazy var undoBox = UndoTargetBox(self)
    var onTableChange: ((AVScriptTable) -> Void)?

    private var warmPaper: Bool
    private var palette: StudioSheetPalette
    private var lang: AppLanguage = .current

    // Single-step undo baseline for active cell editing session
    private var editingBaselineTable: AVScriptTable?
    private var hasRecordedUndoForActiveCell = false
    private var activeEditingCell: (rowID: UUID, columnID: String)?
    private var selectedColumnID: String?
    private weak var focusedCellView: AVEditableCellView?
    private var isApplyingUndo = false

    // O(1) row-height cache keyed by row UUID; invalidated only on edited row or column resize
    private var cachedRowHeights: [UUID: CGFloat] = [:]
    private var lastViewportWidth: CGFloat = 0
    private var needsFullHeightInvalidationAfterLiveResize = false
    private var liveResizeCoalesceWorkItem: DispatchWorkItem?
    private var columnResizeFinalizeWorkItem: DispatchWorkItem?
    private weak var observedResizeWindow: NSWindow?

    // UI Hierarchy
    private let paperCard = NSView()
    private let toolbarView = NSView()
    private let toolbarDivider = StudioBrand.makeDivider()
    private let toolbarButtonSeparator = NSView()
    private let toolbarSpacer = NSView()
    private let scrollView = NSScrollView()
    private let tableView = AVGridTableView()
    private let tableHeaderView = AVTableHeaderView(frame: NSRect(x: 0, y: 0, width: 600, height: 32))
    private let tableCornerView = AVCornerView(frame: NSRect(x: 0, y: 0, width: 16, height: 32))
    private let cellFieldEditor = AVCellFieldEditor()

    // Brandbook v3.1 Toolbar Controls
    private let addRowButton = StudioPillButton(
        title: "", symbolName: "plus", shortcut: "⌘↩", style: .accent, palette: .current,
        height: 26, horizontalPadding: 9, iconGap: 5, cornerRadius: 6, fontSize: 11.5, symbolPointSize: 10.5
    )
    private let deleteRowButton = StudioPillButton(
        title: "", symbolName: "trash", style: .subtle, palette: .current,
        height: 26, horizontalPadding: 9, iconGap: 5, cornerRadius: 6, fontSize: 11.5, symbolPointSize: 10.5
    )
    private let addColumnButton = StudioPillButton(
        title: "", symbolName: "plus", style: .subtle, palette: .current,
        height: 26, horizontalPadding: 9, iconGap: 5, cornerRadius: 6, fontSize: 11.5, symbolPointSize: 10.5
    )
    private let deleteColumnButton = StudioPillButton(
        title: "", symbolName: "trash", style: .subtle, palette: .current,
        height: 26, horizontalPadding: 9, iconGap: 5, cornerRadius: 6, fontSize: 11.5, symbolPointSize: 10.5
    )
    private let rowCountLabel = NSTextField(labelWithString: "")

    // Exposed read-only accessors for verification tests
    var backingTableView: NSTableView { tableView }
    var backingHeaderView: NSTableHeaderView { tableHeaderView }
    var addRowToolbarButton: NSView { addRowButton }
    var rowCountText: String { rowCountLabel.stringValue }
    var activeInlineRenameField: NSTextField? { tableHeaderView.inlineField }
    private var hasUnrecordedCellEdit: Bool {
        !hasRecordedUndoForActiveCell && editingBaselineTable != nil && editingBaselineTable != table
    }
    var canPerformUndo: Bool {
        sharedUndoManager.canUndo || tableHeaderView.hasModifiedInlineDraft || hasUnrecordedCellEdit
    }
    var canPerformRedo: Bool {
        !tableHeaderView.hasModifiedInlineDraft && !hasUnrecordedCellEdit && sharedUndoManager.canRedo
    }

    override var undoManager: UndoManager? { sharedUndoManager }

    init(table: AVScriptTable, undoManager: UndoManager, warmPaper: Bool = false) {
        self.table = table
        self.sharedUndoManager = undoManager
        self.warmPaper = warmPaper
        self.palette = .forPaper(warm: warmPaper)
        super.init(frame: .zero)
        cellFieldEditor.tableEditor = self
        buildViewHierarchy()
        applyPaperMode(warm: warmPaper)
        applyLocalization(AppLanguage.current)
        rebuildTableColumns()
        tableView.reloadData()
        updateToolbarState()
    }

    required init?(coder: NSCoder) { fatalError() }

    deinit {
        liveResizeCoalesceWorkItem?.cancel()
        columnResizeFinalizeWorkItem?.cancel()
        NotificationCenter.default.removeObserver(self)
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if let oldWindow = observedResizeWindow {
            NotificationCenter.default.removeObserver(self, name: NSWindow.didEndLiveResizeNotification, object: oldWindow)
            observedResizeWindow = nil
        }
        super.viewWillMove(toWindow: newWindow)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let window {
            observedResizeWindow = window
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(handleWindowDidEndLiveResize),
                name: NSWindow.didEndLiveResizeNotification,
                object: window
            )
        }
    }

    override func viewDidEndLiveResize() {
        super.viewDidEndLiveResize()
        finalizeLiveResizeIfNeeded()
    }

    @objc private func handleWindowDidEndLiveResize() {
        finalizeLiveResizeIfNeeded()
    }

    func fieldEditor(for client: Any?) -> NSTextView? {
        guard client is AVCellTextField || client is AVHeaderRenameTextField else { return nil }
        cellFieldEditor.insertionPointColor = StudioBrand.paperAccent(warmPaper: warmPaper)
        return cellFieldEditor
    }

    func clearUndoState() {
        editingBaselineTable = nil
        hasRecordedUndoForActiveCell = false
    }

    func headerVerticalDividerX(forColumn col: Int) -> CGFloat {
        tableHeaderView.verticalDividerX(forColumn: col)
    }

    func bodyVerticalDividerX(forColumn col: Int) -> CGFloat {
        AVGridTableView.verticalDividerX(forColumn: col, in: tableView)
    }

    func headerContextMenu(forTableColumn col: Int) -> NSMenu? {
        tableHeaderView.contextMenu(forColumn: col)
    }

    func beginInlineColumnRename(atTableColumn col: Int) {
        tableHeaderView.beginInlineRename(column: col)
    }

    func finishInlineColumnRename(commit: Bool) {
        tableHeaderView.finishInlineRename(commit: commit)
    }

    // MARK: - Keyboard Shortcuts

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if mods == .command && (event.keyCode == 36 || event.keyCode == 76) {
            addRow()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    // MARK: - Undo / Redo Integration

    @objc func undo(_ sender: Any?) {
        performUndo()
    }

    @objc func redo(_ sender: Any?) {
        performRedo()
    }

    func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(undo(_:)) {
            return canPerformUndo
        }
        if item.action == #selector(redo(_:)) {
            return canPerformRedo
        }
        return true
    }

    func performUndo() {
        guard canPerformUndo else { return }
        if tableHeaderView.inlineField != nil {
            if tableHeaderView.hasModifiedInlineDraft {
                tableHeaderView.finishInlineRename(commit: false)
                return
            }
            tableHeaderView.finishInlineRename(commit: false)
        }
        commitActiveEditing()
        sharedUndoManager.undo()
    }

    func performRedo() {
        guard canPerformRedo else { return }
        tableHeaderView.finishInlineRename(commit: false)
        if let textField = focusedCellView?.editableField, textField.currentEditor() != nil {
            isApplyingUndo = true
            window?.endEditing(for: textField)
            isApplyingUndo = false
        }
        editingBaselineTable = nil
        hasRecordedUndoForActiveCell = false
        sharedUndoManager.redo()
    }

    func commitActiveEditing(endFieldEditor: Bool = true) {
        tableHeaderView.finishInlineRename(commit: true)
        if let textField = focusedCellView?.editableField,
           let editor = textField.currentEditor() as? NSTextView {
            let row = tableView.row(for: textField)
            if table.rows.indices.contains(row) {
                table.rows[row].setText(editor.string, for: textField.columnID)
            }
            if endFieldEditor {
                isApplyingUndo = true
                window?.endEditing(for: textField)
                isApplyingUndo = false
            }
        }
        let alreadyRecorded = hasRecordedUndoForActiveCell
        hasRecordedUndoForActiveCell = false
        guard let baseline = editingBaselineTable else { return }
        editingBaselineTable = nil
        if !alreadyRecorded && table != baseline {
            registerUndo(restoring: baseline)
            onTableChange?(table)
        }
    }

    private func registerUndo(restoring previous: AVScriptTable) {
        sharedUndoManager.beginUndoGrouping()
        sharedUndoManager.registerUndo(withTarget: undoBox) { box in
            box.owner?.applyUndoRestore(previous)
        }
        sharedUndoManager.endUndoGrouping()
    }

    private func applyUndoRestore(_ target: AVScriptTable) {
        let current = table
        isApplyingUndo = true
        defer { isApplyingUndo = false }

        editingBaselineTable = nil
        hasRecordedUndoForActiveCell = false
        activeEditingCell = nil
        tableHeaderView.finishInlineRename(commit: false)
        if let textField = focusedCellView?.editableField, textField.currentEditor() != nil {
            window?.endEditing(for: textField)
        }
        clearFocusedCellHighlight()

        sharedUndoManager.registerUndo(withTarget: undoBox) { box in
            box.owner?.applyUndoRestore(current)
        }
        let columnsChanged = table.visibleColumns.map(\.id) != target.visibleColumns.map(\.id)
            || table.visibleColumns.map(\.title) != target.visibleColumns.map(\.title)
        table = target
        cachedRowHeights.removeAll(keepingCapacity: true)
        if columnsChanged {
            rebuildTableColumns()
        }
        tableView.reloadData()
        tableView.setNeedsDisplay(tableView.visibleRect)
        tableHeaderView.needsDisplay = true
        updateToolbarState()
        onTableChange?(table)
    }

    private func mutateTable(rebuildingColumns: Bool = false, _ mutation: (inout AVScriptTable) -> Void) {
        commitActiveEditing()
        let before = table
        var next = table
        mutation(&next)
        guard next != before else { return }
        registerUndo(restoring: before)
        table = next
        if rebuildingColumns {
            cachedRowHeights.removeAll(keepingCapacity: true)
            rebuildTableColumns()
            tableView.reloadData()
        } else {
            cachedRowHeights.removeAll(keepingCapacity: true)
            tableView.reloadData()
        }
        updateToolbarState()
        onTableChange?(table)
    }

    // MARK: - Public Programmatic & Toolbar Actions

    func addRow(after index: Int? = nil, focusNewRow: Bool = true) {
        commitActiveEditing()
        let before = table
        let insertIndex: Int
        if let index, index >= 0, index < table.rows.count {
            insertIndex = index + 1
        } else {
            let active = activeRowIndex()
            insertIndex = (active >= 0 && active < table.rows.count) ? active + 1 : table.rows.count
        }
        var next = table
        let targetRow = next.addRow(at: insertIndex)
        guard next != before else { return }
        registerUndo(restoring: before)
        table = next
        cachedRowHeights[table.rows[targetRow].id] = Self.minRowHeight

        tableView.insertRows(at: IndexSet(integer: targetRow), withAnimation: [])
        refreshVisibleRowNumbers(from: targetRow)
        tableView.selectRowIndexes(IndexSet(integer: targetRow), byExtendingSelection: false)
        tableView.scrollRowToVisible(targetRow)
        updateToolbarState()
        onTableChange?(table)

        if focusNewRow, let firstCol = table.visibleColumns.first?.id {
            focusCell(row: targetRow, columnID: firstCol)
        }
    }

    func deleteRow(at row: Int) {
        guard table.canDeleteRow, table.rows.indices.contains(row) else { return }
        commitActiveEditing()
        let before = table
        let removedID = table.rows[row].id
        var next = table
        guard next.deleteRow(at: row) else { return }
        registerUndo(restoring: before)
        table = next
        cachedRowHeights.removeValue(forKey: removedID)
        if activeEditingCell?.rowID == removedID {
            activeEditingCell = nil
            clearFocusedCellHighlight()
        }

        tableView.removeRows(at: IndexSet(integer: row), withAnimation: [])
        let nextRow = min(row, table.rows.count - 1)
        refreshVisibleRowNumbers(from: nextRow)
        tableView.selectRowIndexes(IndexSet(integer: nextRow), byExtendingSelection: false)
        updateToolbarState()
        onTableChange?(table)
    }

    @objc func deleteSelectedRow() {
        let row = activeRowIndex()
        let target = table.rows.indices.contains(row) ? row : table.rows.count - 1
        deleteRow(at: target)
    }

    @discardableResult
    func addColumn(title: String? = nil) -> AVScriptColumn? {
        guard table.canAddColumn else { return nil }
        var created: AVScriptColumn?
        mutateTable(rebuildingColumns: true) { t in
            let fallback = AppStrings.avNewColumnDefaultTitle(t.visibleColumns.count + 1, lang)
            created = t.addColumn(title: title, defaultTitle: fallback)
        }
        if let created {
            selectedColumnID = created.id
            syncHeaderActiveColumn()
        }
        return created
    }

    @discardableResult
    func deleteColumn(at visibleIndex: Int) -> Bool {
        guard table.canDeleteColumn, table.visibleColumns.indices.contains(visibleIndex) else { return false }
        var deleted = false
        let removedID = table.visibleColumns[visibleIndex].id
        mutateTable(rebuildingColumns: true) { t in
            deleted = t.deleteColumn(at: visibleIndex)
        }
        if deleted {
            if selectedColumnID == removedID {
                selectedColumnID = table.visibleColumns.last?.id
            }
            syncHeaderActiveColumn()
        }
        return deleted
    }

    @objc func deleteSelectedColumn() {
        guard table.canDeleteColumn else { return }
        let visible = table.visibleColumns
        if let colID = activeEditingCell?.columnID ?? selectedColumnID,
           let idx = visible.firstIndex(where: { $0.id == colID }) {
            _ = deleteColumn(at: idx)
        } else {
            _ = deleteColumn(at: visible.count - 1)
        }
    }

    @objc func moveSelectedRowUp() {
        let row = activeRowIndex()
        guard row > 0, row < table.rows.count else { return }
        mutateTable { t in
            t.rows.swapAt(row, row - 1)
        }
        tableView.selectRowIndexes(IndexSet(integer: row - 1), byExtendingSelection: false)
        tableView.scrollRowToVisible(row - 1)
        updateToolbarState()
    }

    @objc func moveSelectedRowDown() {
        let row = activeRowIndex()
        guard row >= 0, row + 1 < table.rows.count else { return }
        mutateTable { t in
            t.rows.swapAt(row, row + 1)
        }
        tableView.selectRowIndexes(IndexSet(integer: row + 1), byExtendingSelection: false)
        tableView.scrollRowToVisible(row + 1)
        updateToolbarState()
    }

    func setThreeColumnLayout(_ threeColumns: Bool) {
        guard table.isThreeColumnLayout != threeColumns else { return }
        mutateTable(rebuildingColumns: true) { t in
            t.setThreeColumnLayout(threeColumns)
        }
    }

    func renameColumn(id: String, to newTitle: String) {
        mutateTable(rebuildingColumns: true) { t in
            _ = t.renameColumn(id: id, to: newTitle)
        }
    }

    func updateCellText(_ text: String, row: Int, columnID: String) {
        guard table.rows.indices.contains(row) else { return }
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .precomposedStringWithCanonicalMapping
        guard table.rows[row].text(for: columnID) != normalized else { return }

        commitActiveEditing()
        let before = table
        var next = table
        next.rows[row].setText(normalized, for: columnID)
        guard next != before else { return }
        registerUndo(restoring: before)
        table = next

        let rowID = table.rows[row].id
        let prevHeight = cachedRowHeights[rowID] ?? Self.minRowHeight
        let nextHeight = measureHeight(forRow: row)
        cachedRowHeights[rowID] = nextHeight

        if let colIdx = table.visibleColumns.firstIndex(where: { $0.id == columnID }),
           let cell = tableView.view(atColumn: colIdx + 1, row: row, makeIfNecessary: false) as? AVEditableCellView {
            cell.editableField.stringValue = normalized
        }
        if abs(nextHeight - prevHeight) > 0.5 {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0
                tableView.noteHeightOfRows(withIndexesChanged: IndexSet(integer: row))
            }
        }
        updateToolbarState()
        onTableChange?(table)
    }

    func focusFirstCell() {
        guard !table.rows.isEmpty, let firstCol = table.visibleColumns.first?.id else { return }
        focusCell(row: 0, columnID: firstCol)
    }

    func cachedHeight(forRowAt row: Int) -> CGFloat {
        tableView(tableView, heightOfRow: row)
    }

    // MARK: - Theme & Localization

    /// Updates ONLY the surrounding desk & card border for Day/Night chrome.
    /// Keeps the independent Paper Mode (`warmPaper`) completely untouched.
    func applyAppTheme() {
        let appPalette = StudioSheetPalette.current
        layer?.backgroundColor = appPalette.windowBg.cgColor
        paperCard.layer?.borderColor = (appPalette.isLight && warmPaper
            ? appPalette.borderColor
            : palette.borderColor).cgColor
    }

    /// Updates ONLY the AV Paper Card surface (White Paper #FAF8F4 vs. Dark Paper #1B1B19).
    /// Keeps the independent Day/Night App Appearance untouched.
    func applyPaperMode(warm: Bool) {
        self.warmPaper = warm
        self.palette = .forPaper(warm: warm)
        let appPalette = StudioSheetPalette.current
        layer?.backgroundColor = appPalette.windowBg.cgColor
        paperCard.appearance = NSAppearance(named: warm ? .aqua : .darkAqua)
        paperCard.layer?.backgroundColor = StudioBrand.paperBackground(warmPaper: warm).cgColor
        paperCard.layer?.borderColor = (appPalette.isLight && warm ? appPalette.borderColor : palette.borderColor).cgColor

        toolbarView.layer?.backgroundColor = palette.surfaceBg.cgColor
        toolbarDivider.layer?.backgroundColor = palette.borderColor.cgColor
        toolbarButtonSeparator.layer?.backgroundColor = palette.borderColor.cgColor

        addRowButton.palette = palette
        deleteRowButton.palette = palette
        addColumnButton.palette = palette
        deleteColumnButton.palette = palette
        rowCountLabel.textColor = palette.secondaryText

        tableHeaderView.palette = palette
        tableCornerView.fillColor = AVTableHeaderView.surfaceColor(for: palette)
        tableCornerView.borderColor = palette.borderColor
        cellFieldEditor.insertionPointColor = StudioBrand.paperAccent(warmPaper: warm)

        tableView.backgroundColor = StudioBrand.paperBackground(warmPaper: warm)
        tableView.gridColor = palette.borderColor

        let ink = StudioBrand.paperInk(warmPaper: warm)
        let visibleRows = tableView.rows(in: tableView.visibleRect)
        if visibleRows.location != NSNotFound && visibleRows.length > 0 {
            let endRow = min(tableView.numberOfRows, visibleRows.location + visibleRows.length)
            for row in visibleRows.location..<endRow {
                if let numCell = tableView.view(atColumn: 0, row: row, makeIfNecessary: false) as? AVRowNumberCellView {
                    numCell.numberLabel.textColor = palette.secondaryText
                }
                for col in 1..<tableView.numberOfColumns {
                    if let editCell = tableView.view(atColumn: col, row: row, makeIfNecessary: false) as? AVEditableCellView {
                        editCell.editableField.textColor = ink
                        if editCell === focusedCellView {
                            editCell.setFocused(true, accentColor: palette.accent)
                        }
                    }
                }
            }
        }
        tableView.needsDisplay = true
        tableHeaderView.needsDisplay = true
    }

    func applyLocalization(_ newLang: AppLanguage) {
        self.lang = newLang
        tableHeaderView.lang = newLang
        addRowButton.title = AppStrings.avAddRowButton(newLang)
        deleteRowButton.title = AppStrings.avDeleteRowButton(newLang)
        addColumnButton.title = AppStrings.avAddColumnButton(newLang)
        deleteColumnButton.title = AppStrings.avDeleteColumnButton(newLang)
        updateToolbarState()
    }

    // MARK: - Layout Construction

    private func buildViewHierarchy() {
        wantsLayer = true
        layer?.backgroundColor = StudioBrand.bgDesk.cgColor

        paperCard.wantsLayer = true
        paperCard.layer?.cornerRadius = 8
        paperCard.layer?.borderWidth = 1
        paperCard.layer?.masksToBounds = true
        paperCard.translatesAutoresizingMaskIntoConstraints = false
        addSubview(paperCard)

        toolbarView.wantsLayer = true
        toolbarView.translatesAutoresizingMaskIntoConstraints = false

        toolbarButtonSeparator.wantsLayer = true
        toolbarButtonSeparator.translatesAutoresizingMaskIntoConstraints = false

        toolbarSpacer.translatesAutoresizingMaskIntoConstraints = false
        toolbarSpacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        toolbarSpacer.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        for btn in [addRowButton, deleteRowButton, addColumnButton, deleteColumnButton] {
            btn.setContentHuggingPriority(.required, for: .horizontal)
            btn.setContentCompressionResistancePriority(.required, for: .horizontal)
        }

        addRowButton.onClick = { [weak self] in self?.addRow() }
        deleteRowButton.onClick = { [weak self] in self?.deleteSelectedRow() }
        addColumnButton.onClick = { [weak self] in _ = self?.addColumn() }
        deleteColumnButton.onClick = { [weak self] in self?.deleteSelectedColumn() }

        rowCountLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        rowCountLabel.alignment = .right
        rowCountLabel.setContentHuggingPriority(.required, for: .horizontal)
        rowCountLabel.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        rowCountLabel.translatesAutoresizingMaskIntoConstraints = false

        for v in [addRowButton, deleteRowButton, toolbarButtonSeparator, addColumnButton, deleteColumnButton, toolbarSpacer, rowCountLabel] {
            toolbarView.addSubview(v)
        }

        tableHeaderView.onSelectColumn = { [weak self] tableColIdx in
            guard let self else { return }
            let editableIdx = tableColIdx - 1
            guard self.table.visibleColumns.indices.contains(editableIdx) else { return }
            self.selectedColumnID = self.table.visibleColumns[editableIdx].id
            self.syncHeaderActiveColumn()
            self.updateToolbarState()
        }
        tableHeaderView.onWillBeginInlineRename = { [weak self] in
            self?.commitActiveEditing(endFieldEditor: true)
        }
        tableHeaderView.onRenameColumn = { [weak self] tableColIdx, newTitle in
            guard let self else { return }
            let editableIdx = tableColIdx - 1
            guard self.table.visibleColumns.indices.contains(editableIdx) else { return }
            self.renameColumn(id: self.table.visibleColumns[editableIdx].id, to: newTitle)
        }
        tableHeaderView.onDeleteColumn = { [weak self] tableColIdx in
            guard let self else { return }
            let editableIdx = tableColIdx - 1
            guard self.table.visibleColumns.indices.contains(editableIdx) else { return }
            _ = self.deleteColumn(at: editableIdx)
        }
        tableHeaderView.canDeleteColumn = { [weak self] in
            self?.table.canDeleteColumn ?? false
        }

        tableView.style = .plain
        tableView.headerView = tableHeaderView
        tableView.cornerView = tableCornerView
        tableView.usesAutomaticRowHeights = false
        tableView.usesAlternatingRowBackgroundColors = false
        tableView.intercellSpacing = NSSize(width: 0, height: 0)
        tableView.gridStyleMask = [.solidHorizontalGridLineMask, .solidVerticalGridLineMask]
        tableView.selectionHighlightStyle = .none
        tableView.allowsEmptySelection = true
        tableView.allowsMultipleSelection = false
        tableView.allowsColumnReordering = false
        tableView.allowsColumnResizing = true
        tableView.focusRingType = .none
        tableView.columnAutoresizingStyle = .noColumnAutoresizing
        tableView.dataSource = self
        tableView.delegate = self
        tableView.registerForDraggedTypes([Self.rowDragType])
        tableView.setDraggingSourceOperationMask(.move, forLocal: true)

        scrollView.documentView = tableView
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.focusRingType = .none
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleViewportResized),
            name: NSView.frameDidChangeNotification,
            object: scrollView
        )

        for v in [toolbarView, toolbarDivider, scrollView] {
            paperCard.addSubview(v)
        }

        let maxWidthConstraint = paperCard.widthAnchor.constraint(lessThanOrEqualToConstant: 960)
        let preferredWidth = paperCard.widthAnchor.constraint(equalTo: widthAnchor, constant: -48)
        preferredWidth.priority = .defaultHigh

        NSLayoutConstraint.activate([
            paperCard.topAnchor.constraint(equalTo: topAnchor, constant: 18),
            paperCard.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -18),
            paperCard.centerXAnchor.constraint(equalTo: centerXAnchor),
            paperCard.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 20),
            paperCard.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -20),
            paperCard.widthAnchor.constraint(greaterThanOrEqualToConstant: 560),
            maxWidthConstraint,
            preferredWidth,

            toolbarView.topAnchor.constraint(equalTo: paperCard.topAnchor),
            toolbarView.leadingAnchor.constraint(equalTo: paperCard.leadingAnchor),
            toolbarView.trailingAnchor.constraint(equalTo: paperCard.trailingAnchor),
            toolbarView.heightAnchor.constraint(equalToConstant: 42),

            addRowButton.leadingAnchor.constraint(equalTo: toolbarView.leadingAnchor, constant: 12),
            addRowButton.centerYAnchor.constraint(equalTo: toolbarView.centerYAnchor),

            deleteRowButton.leadingAnchor.constraint(equalTo: addRowButton.trailingAnchor, constant: 6),
            deleteRowButton.centerYAnchor.constraint(equalTo: toolbarView.centerYAnchor),

            toolbarButtonSeparator.leadingAnchor.constraint(equalTo: deleteRowButton.trailingAnchor, constant: 8),
            toolbarButtonSeparator.centerYAnchor.constraint(equalTo: toolbarView.centerYAnchor),
            toolbarButtonSeparator.widthAnchor.constraint(equalToConstant: 1),
            toolbarButtonSeparator.heightAnchor.constraint(equalToConstant: 16),

            addColumnButton.leadingAnchor.constraint(equalTo: toolbarButtonSeparator.trailingAnchor, constant: 8),
            addColumnButton.centerYAnchor.constraint(equalTo: toolbarView.centerYAnchor),

            deleteColumnButton.leadingAnchor.constraint(equalTo: addColumnButton.trailingAnchor, constant: 6),
            deleteColumnButton.centerYAnchor.constraint(equalTo: toolbarView.centerYAnchor),

            toolbarSpacer.leadingAnchor.constraint(equalTo: deleteColumnButton.trailingAnchor),
            toolbarSpacer.trailingAnchor.constraint(equalTo: rowCountLabel.leadingAnchor, constant: -8),
            toolbarSpacer.centerYAnchor.constraint(equalTo: toolbarView.centerYAnchor),
            toolbarSpacer.heightAnchor.constraint(equalToConstant: 1),
            toolbarSpacer.widthAnchor.constraint(greaterThanOrEqualToConstant: 8),

            rowCountLabel.trailingAnchor.constraint(equalTo: toolbarView.trailingAnchor, constant: -12),
            rowCountLabel.centerYAnchor.constraint(equalTo: toolbarView.centerYAnchor),

            toolbarDivider.topAnchor.constraint(equalTo: toolbarView.bottomAnchor),
            toolbarDivider.leadingAnchor.constraint(equalTo: paperCard.leadingAnchor),
            toolbarDivider.trailingAnchor.constraint(equalTo: paperCard.trailingAnchor),

            scrollView.topAnchor.constraint(equalTo: toolbarDivider.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: paperCard.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: paperCard.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: paperCard.bottomAnchor)
        ])
    }

    // MARK: - Column Layout & Exact Pixel Alignment

    private func columnWidths(for totalWidth: CGFloat) -> [CGFloat] {
        let count = max(1, table.visibleColumns.count)
        let usable = max(240, floor(totalWidth) - Self.numberColumnWidth)
        if count == 3 {
            let w0 = floor(usable * 0.35)
            let w1 = floor(usable * 0.39)
            let w2 = max(60, usable - w0 - w1)
            return [w0, w1, w2]
        } else if count == 2 {
            let w0 = floor(usable * 0.48)
            let w1 = max(60, usable - w0)
            return [w0, w1]
        } else {
            let each = floor(usable / CGFloat(count))
            var result = Array(repeating: each, count: count)
            let used = each * CGFloat(count - 1)
            result[count - 1] = max(60, usable - used)
            return result
        }
    }

    private func currentContentWidth() -> CGFloat {
        let clipWidth = scrollView.contentSize.width
        if clipWidth > 100 { return clipWidth }
        if paperCard.bounds.width > 100 { return paperCard.bounds.width }
        return 760
    }

    private func rebuildTableColumns() {
        tableHeaderView.finishInlineRename(commit: false)
        for col in tableView.tableColumns {
            tableView.removeTableColumn(col)
        }

        let numCol = NSTableColumn(identifier: Self.numberColumnID)
        numCol.title = "#"
        numCol.width = Self.numberColumnWidth
        numCol.minWidth = Self.numberColumnWidth
        numCol.maxWidth = Self.numberColumnWidth
        numCol.resizingMask = []
        numCol.isEditable = false
        tableView.addTableColumn(numCol)

        let totalWidth = currentContentWidth()
        lastViewportWidth = totalWidth
        let widths = columnWidths(for: totalWidth)
        let visible = table.visibleColumns
        for (idx, colModel) in visible.enumerated() {
            let tc = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(colModel.id))
            tc.title = colModel.title
            tc.width = widths[idx]
            tc.minWidth = 72
            tc.resizingMask = .userResizingMask
            tc.isEditable = true
            tableView.addTableColumn(tc)
        }

        syncHeaderActiveColumn()
        tableHeaderView.needsDisplay = true
    }

    private func syncHeaderActiveColumn() {
        if let activeID = activeEditingCell?.columnID ?? selectedColumnID,
           let idx = table.visibleColumns.firstIndex(where: { $0.id == activeID }) {
            tableHeaderView.activeColumnIndex = idx + 1
        } else {
            tableHeaderView.activeColumnIndex = nil
        }
    }

    private func visibleRowIndexSet(buffer: Int = 2) -> IndexSet {
        guard !table.rows.isEmpty else { return IndexSet() }
        let range = tableView.rows(in: tableView.visibleRect)
        guard range.location != NSNotFound && range.length > 0 else {
            return IndexSet(integersIn: 0..<min(table.rows.count, 24))
        }
        let start = max(0, range.location - buffer)
        let end = min(table.rows.count, range.location + range.length + buffer)
        guard start < end else { return IndexSet() }
        return IndexSet(integersIn: start..<end)
    }

    private func invalidateVisibleRowHeightsCoalesced() {
        guard !table.rows.isEmpty else { return }
        liveResizeCoalesceWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.liveResizeCoalesceWorkItem = nil
            let visible = self.visibleRowIndexSet(buffer: 2)
            guard !visible.isEmpty else { return }
            for row in visible where self.table.rows.indices.contains(row) {
                self.cachedRowHeights.removeValue(forKey: self.table.rows[row].id)
            }
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0
                self.tableView.noteHeightOfRows(withIndexesChanged: visible)
            }
            self.tableHeaderView.needsDisplay = true
        }
        liveResizeCoalesceWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.016, execute: work)
    }

    func finalizeLiveResizeIfNeeded() {
        liveResizeCoalesceWorkItem?.cancel()
        liveResizeCoalesceWorkItem = nil
        columnResizeFinalizeWorkItem?.cancel()
        columnResizeFinalizeWorkItem = nil
        guard needsFullHeightInvalidationAfterLiveResize else { return }
        needsFullHeightInvalidationAfterLiveResize = false
        invalidateAllRowHeightsImmediately()
    }

    private func invalidateAllRowHeightsImmediately() {
        cachedRowHeights.removeAll(keepingCapacity: true)
        if !table.rows.isEmpty {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0
                tableView.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0..<table.rows.count))
            }
        }
        tableHeaderView.needsDisplay = true
    }

    private func syncColumnWidthsToViewport() {
        let totalWidth = scrollView.contentSize.width
        guard totalWidth > 200, abs(totalWidth - lastViewportWidth) >= 0.5 else { return }
        let visible = table.visibleColumns
        guard tableView.tableColumns.count == visible.count + 1 else { return }

        lastViewportWidth = totalWidth
        let widths = columnWidths(for: totalWidth)
        tableView.tableColumns[0].width = Self.numberColumnWidth
        for idx in visible.indices {
            tableView.tableColumns[idx + 1].width = widths[idx]
        }

        let liveResizing = inLiveResize || scrollView.inLiveResize || (window?.inLiveResize ?? false)
        if liveResizing {
            needsFullHeightInvalidationAfterLiveResize = true
            invalidateVisibleRowHeightsCoalesced()
        } else {
            liveResizeCoalesceWorkItem?.cancel()
            liveResizeCoalesceWorkItem = nil
            needsFullHeightInvalidationAfterLiveResize = false
            invalidateAllRowHeightsImmediately()
        }
    }

    @objc private func handleViewportResized() {
        syncColumnWidthsToViewport()
    }

    // MARK: - Cached Row Height Measurement

    private func activeColumnWidths() -> [CGFloat] {
        let visibleCount = table.visibleColumns.count
        if tableView.tableColumns.count == visibleCount + 1 {
            return (1...visibleCount).map { tableView.tableColumns[$0].width }
        }
        return columnWidths(for: currentContentWidth())
    }

    private func measureHeight(forRow rowIndex: Int) -> CGFloat {
        guard table.rows.indices.contains(rowIndex) else { return Self.minRowHeight }
        let row = table.rows[rowIndex]
        if row.cells.isEmpty { return Self.minRowHeight }

        let visible = table.visibleColumns
        let widths = activeColumnWidths()
        var maxTextHeight: CGFloat = 18

        for (idx, col) in visible.enumerated() {
            let text = row.text(for: col.id)
            guard !text.isEmpty else { continue }
            let colW = idx < widths.count ? widths[idx] : 180
            let drawWidth = max(40, colW - AVPaddedTextFieldCell.horizontalInset * 2 - 2)
            let sample = text.hasSuffix("\n") ? text + " " : text
            let rect = (sample as NSString).boundingRect(
                with: NSSize(width: drawWidth, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: Self.measureAttributes
            )
            maxTextHeight = max(maxTextHeight, ceil(rect.height))
        }
        return max(Self.minRowHeight, maxTextHeight + AVPaddedTextFieldCell.verticalInset * 2 + 2)
    }

    private func refreshVisibleRowNumbers(from startRow: Int) {
        guard tableView.numberOfRows > 0 else { return }
        let visibleRange = tableView.rows(in: tableView.visibleRect)
        guard visibleRange.location != NSNotFound && visibleRange.length > 0 else { return }
        let first = max(startRow, visibleRange.location)
        let end = min(tableView.numberOfRows, visibleRange.location + visibleRange.length)
        guard first < end else { return }
        for r in first..<end {
            if let cell = tableView.view(atColumn: 0, row: r, makeIfNecessary: false) as? AVRowNumberCellView {
                cell.numberLabel.stringValue = "\(r + 1)"
            }
        }
    }

    // MARK: - Cell Navigation & Live Editing

    private func activeRowIndex() -> Int {
        if let rowID = activeEditingCell?.rowID,
           let idx = table.rows.firstIndex(where: { $0.id == rowID }) {
            return idx
        }
        return tableView.selectedRow
    }

    private func clearFocusedCellHighlight() {
        focusedCellView?.setFocused(false, accentColor: palette.accent)
        focusedCellView = nil
    }

    private func highlightFocusedCell(_ cellView: AVEditableCellView?) {
        if focusedCellView !== cellView {
            focusedCellView?.setFocused(false, accentColor: palette.accent)
            focusedCellView = cellView
            cellView?.setFocused(true, accentColor: palette.accent)
        }
    }

    private func configureActiveFieldEditor(for field: AVCellTextField, moveCaretToEnd: Bool) {
        guard let editor = field.currentEditor() as? NSTextView else { return }
        editor.drawsBackground = false
        editor.backgroundColor = .clear
        editor.insertionPointColor = StudioBrand.paperAccent(warmPaper: warmPaper)
        editor.isAutomaticQuoteSubstitutionEnabled = false
        editor.isAutomaticDashSubstitutionEnabled = false
        editor.isAutomaticTextReplacementEnabled = false
        editor.isAutomaticSpellingCorrectionEnabled = false
        if moveCaretToEnd {
            let end = (editor.string as NSString).length
            editor.setSelectedRange(NSRange(location: end, length: 0))
        }
    }

    private func focusCell(row: Int, columnID: String) {
        guard table.rows.indices.contains(row),
              let colIdx = table.visibleColumns.firstIndex(where: { $0.id == columnID }) else { return }
        let tableColIndex = colIdx + 1
        tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        tableView.scrollRowToVisible(row)
        DispatchQueue.main.async { [weak self] in
            guard let self,
                  row < self.tableView.numberOfRows,
                  tableColIndex < self.tableView.numberOfColumns,
                  let cell = self.tableView.view(atColumn: tableColIndex, row: row, makeIfNecessary: true) as? AVEditableCellView else {
                return
            }
            self.window?.makeFirstResponder(cell.editableField)
            self.configureActiveFieldEditor(for: cell.editableField, moveCaretToEnd: true)
        }
    }

    private func handleTab(from row: Int, columnID: String, forward: Bool) {
        commitActiveEditing()
        let visible = table.visibleColumns.map(\.id)
        guard let colPos = visible.firstIndex(of: columnID), !visible.isEmpty else { return }

        if forward {
            if colPos + 1 < visible.count {
                focusCell(row: row, columnID: visible[colPos + 1])
            } else if row + 1 < table.rows.count {
                focusCell(row: row + 1, columnID: visible[0])
            } else {
                addRow(after: row, focusNewRow: true)
            }
        } else {
            if colPos > 0 {
                focusCell(row: row, columnID: visible[colPos - 1])
            } else if row > 0 {
                focusCell(row: row - 1, columnID: visible[visible.count - 1])
            }
        }
    }

    private func updateToolbarState() {
        let countText = AppStrings.avRowCount(table.rows.count, lang)
        if rowCountLabel.stringValue != countText {
            rowCountLabel.stringValue = countText
        }
        deleteRowButton.isEnabled = table.canDeleteRow
        addColumnButton.isEnabled = table.canAddColumn
        deleteColumnButton.isEnabled = table.canDeleteColumn
    }

    // MARK: - NSTableViewDataSource & Delegate

    func numberOfRows(in tableView: NSTableView) -> Int {
        table.rows.count
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        guard table.rows.indices.contains(row) else { return Self.minRowHeight }
        let rowID = table.rows[row].id
        if let cached = cachedRowHeights[rowID] {
            return cached
        }
        let measured = measureHeight(forRow: row)
        cachedRowHeights[rowID] = measured
        return measured
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        AVGridRowView()
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let tableColumn, table.rows.indices.contains(row) else { return nil }

        if tableColumn.identifier == Self.numberColumnID {
            let cell = (tableView.makeView(withIdentifier: Self.numberColumnID, owner: self) as? AVRowNumberCellView)
                ?? AVRowNumberCellView(frame: .zero)
            cell.identifier = Self.numberColumnID
            cell.numberLabel.stringValue = "\(row + 1)"
            cell.numberLabel.textColor = palette.secondaryText
            return cell
        }

        let colID = tableColumn.identifier.rawValue
        let cell = (tableView.makeView(withIdentifier: Self.editableCellID, owner: self) as? AVEditableCellView)
            ?? AVEditableCellView(frame: .zero)
        cell.identifier = Self.editableCellID

        let field = cell.editableField
        field.columnID = colID
        field.font = Self.cellFont
        field.textColor = StudioBrand.paperInk(warmPaper: warmPaper)
        field.delegate = self

        let rowModel = table.rows[row]
        let text = rowModel.text(for: colID)
        if field.stringValue != text {
            field.stringValue = text
        }

        let isFocused = (activeEditingCell?.rowID == rowModel.id && activeEditingCell?.columnID == colID)
        cell.setFocused(isFocused, accentColor: palette.accent)
        if isFocused {
            focusedCellView = cell
        }

        field.onBecomeActive = { [weak self, weak cell] activeField in
            guard let self else { return }
            let liveRow = self.tableView.row(for: activeField)
            guard self.table.rows.indices.contains(liveRow) else { return }
            let liveRowID = self.table.rows[liveRow].id
            self.activeEditingCell = (liveRowID, activeField.columnID)
            self.selectedColumnID = activeField.columnID
            if self.editingBaselineTable == nil {
                self.editingBaselineTable = self.table
                self.hasRecordedUndoForActiveCell = false
            }
            self.tableView.selectRowIndexes(IndexSet(integer: liveRow), byExtendingSelection: false)
            self.highlightFocusedCell(cell)
            self.syncHeaderActiveColumn()
            let clickedByMouse = NSApp.currentEvent?.type == .leftMouseDown
            self.configureActiveFieldEditor(for: activeField, moveCaretToEnd: !clickedByMouse)
            self.updateToolbarState()
        }

        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        updateToolbarState()
    }

    func tableViewColumnDidResize(_ notification: Notification) {
        let isDraggingColumn = tableHeaderView.resizedColumn >= 0
        let liveResizing = isDraggingColumn || inLiveResize || scrollView.inLiveResize || (window?.inLiveResize ?? false)
        if liveResizing {
            needsFullHeightInvalidationAfterLiveResize = true
            invalidateVisibleRowHeightsCoalesced()
            if isDraggingColumn {
                columnResizeFinalizeWorkItem?.cancel()
                let finalize = DispatchWorkItem { [weak self] in
                    guard let self, self.tableHeaderView.resizedColumn < 0 else { return }
                    self.finalizeLiveResizeIfNeeded()
                }
                columnResizeFinalizeWorkItem = finalize
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: finalize)
            }
        } else {
            needsFullHeightInvalidationAfterLiveResize = false
            invalidateAllRowHeightsImmediately()
        }
    }

    // MARK: - NSTextFieldDelegate (Live Editing & Field Editor Commands)

    func controlTextDidBeginEditing(_ obj: Notification) {
        guard !isApplyingUndo, let field = obj.object as? AVCellTextField else { return }
        let row = tableView.row(for: field)
        guard table.rows.indices.contains(row) else { return }
        if editingBaselineTable == nil {
            editingBaselineTable = table
            hasRecordedUndoForActiveCell = false
        }
    }

    func controlTextDidChange(_ obj: Notification) {
        guard !isApplyingUndo, let field = obj.object as? AVCellTextField else { return }
        let row = tableView.row(for: field)
        guard table.rows.indices.contains(row) else { return }

        let baseline: AVScriptTable
        if let existing = editingBaselineTable {
            baseline = existing
        } else {
            baseline = table
            editingBaselineTable = baseline
            hasRecordedUndoForActiveCell = false
        }

        let liveText = (field.currentEditor() as? NSTextView)?.string ?? field.stringValue
        table.rows[row].setText(liveText, for: field.columnID)

        // Register the coalesced cell undo immediately on first mutation so Undo/Redo state stays
        // 100% unified with the document UndoManager and invalidates any stale redo stack at once.
        if !hasRecordedUndoForActiveCell && table != baseline {
            registerUndo(restoring: baseline)
            hasRecordedUndoForActiveCell = true
        }

        let rowID = table.rows[row].id
        let prevHeight = cachedRowHeights[rowID] ?? Self.minRowHeight
        let nextHeight = measureHeight(forRow: row)
        cachedRowHeights[rowID] = nextHeight

        if abs(nextHeight - prevHeight) > 0.5 {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0
                tableView.noteHeightOfRows(withIndexesChanged: IndexSet(integer: row))
            }
        }
        onTableChange?(table)
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        guard !isApplyingUndo, let field = obj.object as? AVCellTextField else { return }
        let row = tableView.row(for: field)
        if table.rows.indices.contains(row) {
            let liveText = (field.currentEditor() as? NSTextView)?.string ?? field.stringValue
            table.rows[row].setText(liveText, for: field.columnID)
            let rowID = table.rows[row].id
            let prevHeight = cachedRowHeights[rowID] ?? Self.minRowHeight
            let nextHeight = measureHeight(forRow: row)
            cachedRowHeights[rowID] = nextHeight
            if abs(nextHeight - prevHeight) > 0.5 {
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0
                    tableView.noteHeightOfRows(withIndexesChanged: IndexSet(integer: row))
                }
            }
        }
        commitActiveEditing(endFieldEditor: false)
        if activeEditingCell?.columnID == field.columnID {
            activeEditingCell = nil
        }
        clearFocusedCellHighlight()
        updateToolbarState()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        guard let field = control as? AVCellTextField else { return false }
        let row = tableView.row(for: field)
        guard table.rows.indices.contains(row) else { return false }

        if commandSelector == #selector(NSResponder.insertTab(_:)) {
            handleTab(from: row, columnID: field.columnID, forward: true)
            return true
        }
        if commandSelector == #selector(NSResponder.insertBacktab(_:)) {
            handleTab(from: row, columnID: field.columnID, forward: false)
            return true
        }
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            let mods = NSApp.currentEvent?.modifierFlags.intersection([.command, .option, .control, .shift]) ?? []
            if mods == .command {
                addRow(after: row, focusNewRow: true)
                return true
            }
            textView.insertNewlineIgnoringFieldEditor(nil)
            return true
        }
        return false
    }

    // MARK: - Drag & Drop Row Reordering

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> (any NSPasteboardWriting)? {
        let item = NSPasteboardItem()
        item.setString("\(row)", forType: Self.rowDragType)
        return item
    }

    func tableView(
        _ tableView: NSTableView,
        validateDrop info: any NSDraggingInfo,
        proposedRow row: Int,
        proposedDropOperation dropOperation: NSTableView.DropOperation
    ) -> NSDragOperation {
        guard dropOperation == .above,
              info.draggingSource as AnyObject? === tableView else {
            return []
        }
        return .move
    }

    func tableView(_ tableView: NSTableView, acceptDrop info: any NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
        guard let raw = info.draggingPasteboard.string(forType: Self.rowDragType),
              let sourceRow = Int(raw),
              table.rows.indices.contains(sourceRow) else {
            return false
        }
        let destination = sourceRow < row ? row - 1 : row
        let clampedDest = max(0, min(table.rows.count - 1, destination))
        guard clampedDest != sourceRow else { return false }

        mutateTable { t in
            let moved = t.rows.remove(at: sourceRow)
            t.rows.insert(moved, at: clampedDest)
        }
        tableView.selectRowIndexes(IndexSet(integer: clampedDest), byExtendingSelection: false)
        updateToolbarState()
        return true
    }
}
