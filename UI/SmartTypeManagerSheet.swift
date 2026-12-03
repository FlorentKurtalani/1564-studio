import AppKit

@MainActor
private final class SmartTypeSheetPanel: NSPanel {
    var onCancel: (() -> Void)?

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }
}

@MainActor
private final class SmartTypeTableView: NSTableView {
    var onDeleteSelection: (() -> Void)?
    var onEditSelection: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 51, 117: // Delete / Forward Delete
            if selectedRow >= 0 {
                onDeleteSelection?()
                return
            }
        case 36, 76: // Return / Enter
            if selectedRow >= 0 {
                onEditSelection?()
                return
            }
        default:
            break
        }
        super.keyDown(with: event)
    }
}

@MainActor
private final class SmartTypeEntryCellView: NSTableCellView {
    let valueField = NSTextField()
    let badgeLabel = NSTextField(labelWithString: "")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        valueField.isBordered = false
        valueField.drawsBackground = false
        valueField.isEditable = false
        valueField.isSelectable = false
        valueField.focusRingType = .none
        valueField.font = .monospacedSystemFont(ofSize: 12.5, weight: .medium)
        valueField.lineBreakMode = .byTruncatingTail
        valueField.translatesAutoresizingMaskIntoConstraints = false

        badgeLabel.font = .systemFont(ofSize: 10, weight: .medium)
        badgeLabel.alignment = .right
        badgeLabel.setContentHuggingPriority(.required, for: .horizontal)
        badgeLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        badgeLabel.translatesAutoresizingMaskIntoConstraints = false

        addSubview(valueField)
        addSubview(badgeLabel)
        self.textField = valueField

        NSLayoutConstraint.activate([
            valueField.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            valueField.centerYAnchor.constraint(equalTo: centerYAnchor),
            badgeLabel.leadingAnchor.constraint(greaterThanOrEqualTo: valueField.trailingAnchor, constant: 10),
            badgeLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            badgeLabel.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError() }
}

@MainActor
final class SmartTypeManagerSheet: NSObject, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    private static let cellID = NSUserInterfaceItemIdentifier("SmartTypeEntryCell")

    private var panel: SmartTypeSheetPanel?
    private weak var parentWindow: NSWindow?
    private var lang: AppLanguage = .current
    private var warmPaper = false
    private var palette: StudioSheetPalette = .current

    private var titleLabelRef: NSTextField?
    private var subtitleLabelRef: NSTextField?
    private var cardViewRef: NSView?
    private var cardDividerRef: NSView?
    private var listBottomDividerRef: NSView?
    private var footerDividerRef: NSView?
    private var footerButtons: [StudioPillButton] = []

    private var config: SmartTypeConfig = .default
    private var baseItemsByCategory: [SmartTypeCategory: [String]] = [:]
    private var activeCategory: SmartTypeCategory = .characters
    private var visibleEntries: [String] = []
    private var editingOriginalValue: String?

    private var applyHandler: ((SmartTypeConfig) -> Void)?
    private var dismissHandler: (() -> Void)?

    private let categoryControl = NSSegmentedControl(labels: ["", "", "", "", "", ""], trackingMode: .selectOne, target: nil, action: nil)
    private let categoryTitleLabel = NSTextField(labelWithString: "")
    private let countLabel = NSTextField(labelWithString: "")
    private let hintLabel = NSTextField(labelWithString: "")
    private let emptyLabel = NSTextField(labelWithString: "")
    private let tableView = SmartTypeTableView()
    private let addField = StudioTextField(palette: .current, fontSize: 12, horizontalInset: 9, monospaced: true)
    private var addButton: StudioPillButton?
    private var editButton: StudioPillButton?
    private var removeButton: StudioPillButton?

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    func show(
        from parent: NSWindow,
        document: StudioDocument,
        warmPaper: Bool = false,
        onDismiss: (() -> Void)? = nil,
        onApply: @escaping (SmartTypeConfig) -> Void
    ) {
        self.parentWindow = parent
        self.lang = AppLanguage.current
        self.warmPaper = warmPaper
        self.palette = .current
        self.config = document.smartTypeConfig
        self.activeCategory = .characters
        self.editingOriginalValue = nil
        self.dismissHandler = onDismiss
        self.applyHandler = onApply
        self.footerButtons = []

        var baseMap: [SmartTypeCategory: [String]] = [:]
        let cache = SmartTypeCache()
        cache.ensureBuilt(document)
        for category in SmartTypeCategory.allCases {
            baseMap[category] = SmartTypeEngine.documentBaseItems(in: document, category: category, cache: cache)
        }
        self.baseItemsByCategory = baseMap

        let sheetWidth: CGFloat = 720
        let sheetHeight: CGFloat = 486
        let window = SmartTypeSheetPanel(
            contentRect: NSRect(x: 0, y: 0, width: sheetWidth, height: sheetHeight),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = AppStrings.smartTypeTitle(lang)
        window.appearance = AppThemeMode.current.nsAppearance
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.onCancel = { [weak self] in self?.cancelAction() }
        self.panel = window

        let root = NSView(frame: NSRect(x: 0, y: 0, width: sheetWidth, height: sheetHeight))
        root.wantsLayer = true
        root.layer?.backgroundColor = palette.windowBg.cgColor
        window.contentView = root

        // Header
        let titleLabel = NSTextField(labelWithString: AppStrings.smartTypeTitle(lang))
        titleLabel.font = .systemFont(ofSize: 16, weight: .semibold)
        titleLabel.textColor = palette.primaryText
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        self.titleLabelRef = titleLabel

        let subtitleLabel = NSTextField(labelWithString: AppStrings.smartTypeSubtitle(lang))
        subtitleLabel.font = .systemFont(ofSize: 11.5, weight: .regular)
        subtitleLabel.textColor = palette.secondaryText
        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false
        self.subtitleLabelRef = subtitleLabel

        // 6 Category Tabs
        for (idx, category) in SmartTypeCategory.allCases.enumerated() {
            categoryControl.setLabel(AppStrings.smartTypeCategoryName(category, lang), forSegment: idx)
        }
        categoryControl.segmentDistribution = .fillProportionally
        categoryControl.selectedSegment = 0
        categoryControl.target = self
        categoryControl.action = #selector(categoryChanged)
        categoryControl.translatesAutoresizingMaskIntoConstraints = false

        // Card container
        let card = NSView()
        card.wantsLayer = true
        card.layer?.backgroundColor = palette.surfaceBg.cgColor
        card.layer?.cornerRadius = 10
        card.layer?.borderWidth = 1
        card.layer?.borderColor = palette.borderColor.cgColor
        card.translatesAutoresizingMaskIntoConstraints = false
        self.cardViewRef = card

        categoryTitleLabel.font = .systemFont(ofSize: 12.5, weight: .semibold)
        categoryTitleLabel.textColor = palette.primaryText
        categoryTitleLabel.translatesAutoresizingMaskIntoConstraints = false

        countLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        countLabel.textColor = palette.secondaryText
        countLabel.translatesAutoresizingMaskIntoConstraints = false

        hintLabel.stringValue = AppStrings.smartTypeDoubleClickHint(lang)
        hintLabel.font = .systemFont(ofSize: 11, weight: .regular)
        hintLabel.textColor = palette.secondaryText
        hintLabel.translatesAutoresizingMaskIntoConstraints = false

        let cardDivider = NSView()
        cardDivider.wantsLayer = true
        cardDivider.layer?.backgroundColor = palette.borderColor.cgColor
        cardDivider.translatesAutoresizingMaskIntoConstraints = false
        self.cardDividerRef = cardDivider

        // TableView
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("ValueColumn"))
        column.resizingMask = .autoresizingMask
        tableView.addTableColumn(column)
        tableView.headerView = nil
        tableView.backgroundColor = .clear
        tableView.focusRingType = .none
        tableView.rowHeight = 28
        tableView.intercellSpacing = NSSize(width: 0, height: 1)
        tableView.usesAlternatingRowBackgroundColors = false
        tableView.selectionHighlightStyle = .regular
        tableView.allowsEmptySelection = true
        tableView.allowsMultipleSelection = false
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.doubleAction = #selector(beginEditingSelectedRow)
        tableView.onDeleteSelection = { [weak self] in self?.removeSelectedAction() }
        tableView.onEditSelection = { [weak self] in self?.beginEditingSelectedRow() }

        let scrollView = NSScrollView()
        scrollView.documentView = tableView
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.focusRingType = .none
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        emptyLabel.stringValue = AppStrings.smartTypeEmptyState(lang)
        emptyLabel.font = .systemFont(ofSize: 12, weight: .regular)
        emptyLabel.textColor = palette.mutedText
        emptyLabel.alignment = .center
        emptyLabel.isHidden = true
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false

        let listBottomDivider = StudioBrand.makeDivider(color: palette.borderColor)
        self.listBottomDividerRef = listBottomDivider

        // Inline Add / Edit / Remove toolbar inside the card footer
        addField.palette = palette
        addField.delegate = self
        addField.target = self
        addField.action = #selector(addEntryAction)

        let addBtn = StudioPillButton(
            title: "+",
            style: .accent,
            palette: palette,
            height: 28,
            horizontalPadding: 10,
            cornerRadius: StudioBrand.radiusCompact,
            fontSize: 14,
            centered: true
        )
        addBtn.toolTip = AppStrings.smartTypeAddTooltip(lang)
        addBtn.onClick = { [weak self] in self?.addEntryAction() }
        self.addButton = addBtn

        let editBtn = StudioPillButton(
            title: AppStrings.smartTypeEditButton(lang),
            style: .neutral,
            palette: palette,
            height: 28,
            horizontalPadding: 12,
            cornerRadius: StudioBrand.radiusCompact,
            fontSize: 12,
            centered: true
        )
        editBtn.onClick = { [weak self] in self?.beginEditingSelectedRow() }
        self.editButton = editBtn

        let removeBtn = StudioPillButton(
            title: "−",
            style: .neutral,
            palette: palette,
            height: 28,
            horizontalPadding: 10,
            cornerRadius: StudioBrand.radiusCompact,
            fontSize: 14,
            centered: true
        )
        removeBtn.toolTip = AppStrings.smartTypeRemoveTooltip(lang)
        removeBtn.onClick = { [weak self] in self?.removeSelectedAction() }
        self.removeButton = removeBtn

        for v in [categoryTitleLabel, countLabel, hintLabel, cardDivider, scrollView, emptyLabel, listBottomDivider, addField, addBtn, editBtn, removeBtn] {
            card.addSubview(v)
        }

        // Sheet Footer
        let footerDivider = StudioBrand.makeDivider(color: palette.borderColor)
        self.footerDividerRef = footerDivider

        let resetButton = StudioPillButton(
            title: AppStrings.smartTypeResetDefaults(lang),
            style: .subtle,
            palette: palette,
            height: 30,
            horizontalPadding: 14,
            centered: true
        )
        resetButton.onClick = { [weak self] in self?.resetDefaultsAction() }

        let cancelButton = StudioPillButton(
            title: AppStrings.cancelButton(lang),
            style: .subtle,
            palette: palette,
            height: 30,
            horizontalPadding: 14,
            centered: true
        )
        cancelButton.onClick = { [weak self] in self?.cancelAction() }

        let saveButton = StudioPillButton(
            title: AppStrings.saveButton(lang),
            style: .primary,
            palette: palette,
            height: 30,
            horizontalPadding: 16,
            centered: true
        )
        saveButton.onClick = { [weak self] in self?.applyAction() }
        self.footerButtons = [resetButton, cancelButton, saveButton]

        for v in [titleLabel, subtitleLabel, categoryControl, card, footerDivider, resetButton, cancelButton, saveButton] {
            root.addSubview(v)
        }

        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: root.topAnchor, constant: 18),
            titleLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),

            subtitleLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 3),
            subtitleLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            subtitleLabel.trailingAnchor.constraint(lessThanOrEqualTo: root.trailingAnchor, constant: -20),

            categoryControl.topAnchor.constraint(equalTo: subtitleLabel.bottomAnchor, constant: 14),
            categoryControl.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            categoryControl.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),

            card.topAnchor.constraint(equalTo: categoryControl.bottomAnchor, constant: 14),
            card.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            card.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),
            card.bottomAnchor.constraint(equalTo: footerDivider.topAnchor, constant: -16),

            categoryTitleLabel.topAnchor.constraint(equalTo: card.topAnchor, constant: 10),
            categoryTitleLabel.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),

            countLabel.centerYAnchor.constraint(equalTo: categoryTitleLabel.centerYAnchor),
            countLabel.leadingAnchor.constraint(equalTo: categoryTitleLabel.trailingAnchor, constant: 8),

            hintLabel.centerYAnchor.constraint(equalTo: categoryTitleLabel.centerYAnchor),
            hintLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),

            cardDivider.topAnchor.constraint(equalTo: categoryTitleLabel.bottomAnchor, constant: 10),
            cardDivider.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            cardDivider.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            cardDivider.heightAnchor.constraint(equalToConstant: 1),

            scrollView.topAnchor.constraint(equalTo: cardDivider.bottomAnchor, constant: 4),
            scrollView.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 4),
            scrollView.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -4),
            scrollView.bottomAnchor.constraint(equalTo: listBottomDivider.topAnchor, constant: -4),

            emptyLabel.centerXAnchor.constraint(equalTo: scrollView.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: scrollView.centerYAnchor),

            listBottomDivider.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            listBottomDivider.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            listBottomDivider.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -48),

            addField.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 12),
            addField.centerYAnchor.constraint(equalTo: card.bottomAnchor, constant: -24),
            addField.heightAnchor.constraint(equalToConstant: 28),

            addBtn.leadingAnchor.constraint(equalTo: addField.trailingAnchor, constant: 8),
            addBtn.centerYAnchor.constraint(equalTo: addField.centerYAnchor),
            addBtn.widthAnchor.constraint(equalToConstant: 32),

            editBtn.leadingAnchor.constraint(equalTo: addBtn.trailingAnchor, constant: 6),
            editBtn.centerYAnchor.constraint(equalTo: addField.centerYAnchor),

            removeBtn.leadingAnchor.constraint(equalTo: editBtn.trailingAnchor, constant: 6),
            removeBtn.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -12),
            removeBtn.centerYAnchor.constraint(equalTo: addField.centerYAnchor),
            removeBtn.widthAnchor.constraint(equalToConstant: 32),

            footerDivider.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            footerDivider.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            footerDivider.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -54),

            resetButton.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            resetButton.centerYAnchor.constraint(equalTo: root.bottomAnchor, constant: -27),

            saveButton.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),
            saveButton.centerYAnchor.constraint(equalTo: root.bottomAnchor, constant: -27),

            cancelButton.trailingAnchor.constraint(equalTo: saveButton.leadingAnchor, constant: -10),
            cancelButton.centerYAnchor.constraint(equalTo: root.bottomAnchor, constant: -27)
        ])

        NotificationCenter.default.addObserver(self, selector: #selector(handleThemeChanged), name: .studioThemeDidChange, object: nil)
        reloadCategory(selectValue: nil)
        parent.beginSheet(window) { _ in }
    }

    @objc private func handleThemeChanged() {
        guard let panel else { return }
        palette = .current
        panel.appearance = AppThemeMode.current.nsAppearance
        panel.contentView?.layer?.backgroundColor = palette.windowBg.cgColor
        titleLabelRef?.textColor = palette.primaryText
        subtitleLabelRef?.textColor = palette.secondaryText
        cardViewRef?.layer?.backgroundColor = palette.surfaceBg.cgColor
        cardViewRef?.layer?.borderColor = palette.borderColor.cgColor
        categoryTitleLabel.textColor = palette.primaryText
        countLabel.textColor = palette.secondaryText
        hintLabel.textColor = palette.secondaryText
        emptyLabel.textColor = palette.secondaryText
        cardDividerRef?.layer?.backgroundColor = palette.borderColor.cgColor
        listBottomDividerRef?.layer?.backgroundColor = palette.borderColor.cgColor
        footerDividerRef?.layer?.backgroundColor = palette.borderColor.cgColor
        addField.palette = palette
        addButton?.palette = palette
        editButton?.palette = palette
        removeButton?.palette = palette
        for btn in footerButtons { btn.palette = palette }
        tableView.reloadData()
    }

    private func reloadCategory(selectValue: String?) {
        editingOriginalValue = nil
        let base = baseItemsByCategory[activeCategory] ?? []
        visibleEntries = config.mergedItems(for: activeCategory, base: base)
        categoryTitleLabel.stringValue = AppStrings.smartTypeCategoryName(activeCategory, lang)
        countLabel.stringValue = "·  \(AppStrings.smartTypeEntryCount(visibleEntries.count, lang))"
        addField.placeholderString = AppStrings.smartTypePlaceholder(activeCategory, lang)
        emptyLabel.isHidden = !visibleEntries.isEmpty
        tableView.reloadData()

        if let target = selectValue,
           let row = visibleEntries.firstIndex(where: { Normalization.key($0) == Normalization.key(target) }) {
            tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            tableView.scrollRowToVisible(row)
        }
        updateSelectionButtons()
    }

    private func updateSelectionButtons() {
        let hasSelection = tableView.selectedRow >= 0 && tableView.selectedRow < visibleEntries.count
        editButton?.isEnabled = hasSelection
        removeButton?.isEnabled = hasSelection
    }

    @objc private func categoryChanged() {
        let idx = categoryControl.selectedSegment
        let all = SmartTypeCategory.allCases
        guard all.indices.contains(idx) else { return }
        finishActiveInlineEditIfNeeded()
        activeCategory = all[idx]
        addField.stringValue = ""
        reloadCategory(selectValue: nil)
    }

    @objc private func addEntryAction() {
        let raw = addField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else {
            panel?.makeFirstResponder(addField)
            return
        }
        let base = baseItemsByCategory[activeCategory] ?? []
        if let added = config.add(raw, to: activeCategory, base: base) {
            addField.stringValue = ""
            reloadCategory(selectValue: added)
        }
    }

    @objc private func beginEditingSelectedRow() {
        let row = tableView.selectedRow
        guard row >= 0, row < visibleEntries.count else { return }
        guard let cell = tableView.view(atColumn: 0, row: row, makeIfNecessary: true) as? SmartTypeEntryCellView else { return }
        editingOriginalValue = visibleEntries[row]
        cell.valueField.isEditable = true
        cell.valueField.isSelectable = true
        cell.valueField.delegate = self
        panel?.makeFirstResponder(cell.valueField)
        cell.valueField.currentEditor()?.selectAll(nil)
    }

    private func finishActiveInlineEditIfNeeded() {
        if let editor = panel?.firstResponder as? NSTextView,
           let field = editor.delegate as? NSTextField,
           field !== addField {
            panel?.makeFirstResponder(tableView)
        }
    }

    @objc private func removeSelectedAction() {
        let row = tableView.selectedRow
        guard row >= 0, row < visibleEntries.count else { return }
        let value = visibleEntries[row]
        let base = baseItemsByCategory[activeCategory] ?? []
        config.remove(value, from: activeCategory, base: base)
        reloadCategory(selectValue: nil)
        if !visibleEntries.isEmpty {
            let nextRow = min(row, visibleEntries.count - 1)
            tableView.selectRowIndexes(IndexSet(integer: nextRow), byExtendingSelection: false)
            updateSelectionButtons()
        }
    }

    @objc private func resetDefaultsAction() {
        finishActiveInlineEditIfNeeded()
        config.resetAll()
        addField.stringValue = ""
        reloadCategory(selectValue: nil)
    }

    // MARK: - NSTableViewDataSource & Delegate

    func numberOfRows(in tableView: NSTableView) -> Int {
        visibleEntries.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard visibleEntries.indices.contains(row) else { return nil }
        let value = visibleEntries[row]
        let cell = (tableView.makeView(withIdentifier: Self.cellID, owner: self) as? SmartTypeEntryCellView)
            ?? SmartTypeEntryCellView(frame: .zero)
        cell.identifier = Self.cellID
        cell.valueField.stringValue = value
        cell.valueField.textColor = palette.primaryText
        cell.valueField.isEditable = false
        cell.valueField.isSelectable = false
        cell.valueField.tag = row

        if config.isCustomAdded(value, in: activeCategory) {
            cell.badgeLabel.stringValue = AppStrings.smartTypeBadgeCustom(lang)
            cell.badgeLabel.textColor = palette.accent
        } else if activeCategory.isDocumentBacked {
            cell.badgeLabel.stringValue = AppStrings.smartTypeBadgeDocument(lang)
            cell.badgeLabel.textColor = palette.secondaryText
        } else {
            cell.badgeLabel.stringValue = AppStrings.smartTypeBadgeDefault(lang)
            cell.badgeLabel.textColor = palette.secondaryText
        }
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        updateSelectionButtons()
    }

    // MARK: - NSTextFieldDelegate (Inline Rename & Add Field)

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if control === addField {
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                addEntryAction()
                return true
            }
            return false
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            if let field = control as? NSTextField, let original = editingOriginalValue {
                field.stringValue = original
                field.isEditable = false
                field.isSelectable = false
                editingOriginalValue = nil
                panel?.makeFirstResponder(tableView)
                return true
            }
        }
        return false
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        guard let field = obj.object as? NSTextField, field !== addField else { return }
        field.isEditable = false
        field.isSelectable = false
        guard let original = editingOriginalValue else { return }
        editingOriginalValue = nil
        let proposed = field.stringValue
        let base = baseItemsByCategory[activeCategory] ?? []
        if let renamed = config.rename(original, to: proposed, in: activeCategory, base: base) {
            reloadCategory(selectValue: renamed)
        } else {
            reloadCategory(selectValue: original)
        }
    }

    // MARK: - Sheet Lifecycle

    private func dismiss(apply: Bool) {
        NotificationCenter.default.removeObserver(self)
        finishActiveInlineEditIfNeeded()
        guard let panel else { return }
        self.panel = nil
        panel.delegate = nil
        parentWindow?.endSheet(panel)
        let onApply = applyHandler
        let onDismiss = dismissHandler
        applyHandler = nil
        dismissHandler = nil
        if apply {
            onApply?(config)
        }
        onDismiss?()
    }

    func windowWillClose(_ notification: Notification) {
        dismiss(apply: false)
    }

    @objc private func cancelAction() {
        dismiss(apply: false)
    }

    @objc private func applyAction() {
        dismiss(apply: true)
    }
}
