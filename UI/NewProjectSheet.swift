import AppKit

public enum ProjectKind: Equatable {
    case singleScript
    case series
}

public enum StudioTemplatePreferences {
    public static let lastTemplateIDKey = "studio.1564.lastTemplateID"
    public static let includeStarterGuideKey = "studio.1564.includeStarterGuide"

    public static func loadLastTemplateID(from defaults: UserDefaults = .standard) -> String? {
        defaults.string(forKey: lastTemplateIDKey)
    }

    public static func saveLastTemplateID(_ id: String, to defaults: UserDefaults = .standard) {
        defaults.set(id, forKey: lastTemplateIDKey)
    }

    public static func loadIncludeStarterGuide(from defaults: UserDefaults = .standard) -> Bool {
        guard defaults.object(forKey: includeStarterGuideKey) != nil else { return false }
        return defaults.bool(forKey: includeStarterGuideKey)
    }

    public static func saveIncludeStarterGuide(_ enabled: Bool, to defaults: UserDefaults = .standard) {
        defaults.set(enabled, forKey: includeStarterGuideKey)
    }

    public static var includeStarterGuide: Bool {
        get { loadIncludeStarterGuide() }
        set {
            let previous = loadIncludeStarterGuide()
            saveIncludeStarterGuide(newValue)
            if previous != newValue {
                NotificationCenter.default.post(name: .studioStarterGuideDidChange, object: nil)
            }
        }
    }
}

@MainActor
private final class FlippedContentView: NSView {
    override var isFlipped: Bool { true }
}

@MainActor
final class TemplateOptionCard: NSControl {
    let template: DocumentTemplate
    var onSelect: (() -> Void)?
    var onDoubleClick: (() -> Void)?
    var onDelete: (() -> Void)?

    var isSelected = false {
        didSet { updateStyle() }
    }

    private var hovered = false
    private var keyboardFocused = false
    private var tracking: NSTrackingArea?
    private let iconView = NSImageView()
    let titleLabel = NSTextField(labelWithString: "")
    let subtitleLabel = NSTextField(wrappingLabelWithString: "")
    private let lang: AppLanguage

    override var acceptsFirstResponder: Bool { true }

    init(template: DocumentTemplate, lang: AppLanguage) {
        self.template = template
        self.lang = lang
        super.init(frame: .zero)
        wantsLayer = true
        focusRingType = .none
        layer?.cornerRadius = 10
        layer?.borderWidth = 1.5

        let title = template.localizedName(lang)
        let subtitle = template.localizedSubtitle(lang)

        let config = NSImage.SymbolConfiguration(pointSize: 17, weight: .regular)
        iconView.image = NSImage(systemSymbolName: template.symbolName, accessibilityDescription: title)?.withSymbolConfiguration(config)
        iconView.translatesAutoresizingMaskIntoConstraints = false

        titleLabel.stringValue = title
        titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.isEditable = false
        titleLabel.isSelectable = false
        titleLabel.allowsEditingTextAttributes = false
        titleLabel.refusesFirstResponder = true
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        subtitleLabel.stringValue = subtitle
        subtitleLabel.font = .systemFont(ofSize: 11, weight: .regular)
        subtitleLabel.maximumNumberOfLines = 2
        subtitleLabel.isEditable = false
        subtitleLabel.isSelectable = false
        subtitleLabel.allowsEditingTextAttributes = false
        subtitleLabel.refusesFirstResponder = true
        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false

        addSubview(iconView)
        addSubview(titleLabel)
        addSubview(subtitleLabel)

        NSLayoutConstraint.activate([
            iconView.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            iconView.widthAnchor.constraint(equalToConstant: 21),
            iconView.heightAnchor.constraint(equalToConstant: 21),

            titleLabel.centerYAnchor.constraint(equalTo: iconView.centerYAnchor),
            titleLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 9),
            titleLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),

            subtitleLabel.topAnchor.constraint(equalTo: iconView.bottomAnchor, constant: 6),
            subtitleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            subtitleLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            subtitleLabel.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -10)
        ])

        setAccessibilityRole(.button)
        setAccessibilityLabel(title)
        setAccessibilityHelp(subtitle)
        updateStyle()
    }

    required init?(coder: NSCoder) { fatalError() }

    override func isAccessibilityElement() -> Bool { true }

    override func becomeFirstResponder() -> Bool {
        guard super.becomeFirstResponder() else { return false }
        keyboardFocused = true
        updateStyle()
        return true
    }

    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        if ok {
            keyboardFocused = false
            updateStyle()
        }
        return ok
    }

    override func keyDown(with event: NSEvent) {
        let mods = event.modifierFlags.intersection([.command, .option, .control])
        if mods.isEmpty {
            if event.keyCode == 49 { // Space
                performClick(self)
                return
            }
            if event.keyCode == 36 || event.keyCode == 76 { // Return / Enter
                onSelect?()
                onDoubleClick?()
                return
            }
        }
        super.keyDown(with: event)
    }

    override func performClick(_ sender: Any?) {
        onSelect?()
    }

    override func accessibilityPerformPress() -> Bool {
        performClick(self)
        return true
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, alphaValue > 0.01 else { return nil }
        if superview != nil {
            let local = convert(point, from: superview)
            return bounds.contains(local) ? self : nil
        }
        return frame.contains(point) ? self : nil
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        hovered = true
        updateStyle()
    }

    override func mouseExited(with event: NSEvent) {
        hovered = false
        updateStyle()
    }

    override func mouseDown(with event: NSEvent) {
        onSelect?()
        if event.clickCount == 2 {
            onDoubleClick?()
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard !template.isBuiltIn else { return nil }
        let menu = NSMenu()
        let deleteItem = NSMenuItem(title: AppStrings.contextDelete(lang), action: #selector(triggerDelete), keyEquivalent: "")
        deleteItem.target = self
        menu.addItem(deleteItem)
        return menu
    }

    @objc private func triggerDelete() {
        onDelete?()
    }

    func refreshTheme() {
        updateStyle()
    }

    private func updateStyle() {
        let palette = StudioSheetPalette.current
        titleLabel.textColor = palette.primaryText
        subtitleLabel.textColor = palette.secondaryText
        if isSelected {
            layer?.backgroundColor = palette.cardHoverBg.cgColor
            layer?.borderColor = palette.accent.cgColor
            iconView.contentTintColor = palette.accent
        } else if hovered {
            layer?.backgroundColor = palette.cardHoverBg.cgColor
            layer?.borderColor = (palette.isLight
                ? NSColor(rgb: 0x181715).withAlphaComponent(0.22)
                : NSColor(rgb: 0xF2EFE9).withAlphaComponent(0.22)).cgColor
            iconView.contentTintColor = palette.primaryText
        } else {
            layer?.backgroundColor = palette.cardBg.cgColor
            layer?.borderColor = palette.borderColor.cgColor
            iconView.contentTintColor = palette.secondaryText
        }
        if keyboardFocused {
            layer?.borderWidth = 2.0
            layer?.borderColor = palette.accent.cgColor
            layer?.shadowColor = palette.accent.cgColor
            layer?.shadowOpacity = 0.38
            layer?.shadowRadius = 3
            layer?.shadowOffset = .zero
        } else {
            layer?.borderWidth = 1.5
            layer?.shadowOpacity = 0
        }
    }
}

@MainActor
final class RecentProjectRow: NSControl {
    let url: URL
    var onOpen: ((URL) -> Void)?

    private var hovered = false
    private var keyboardFocused = false
    private var tracking: NSTrackingArea?
    private let iconView = NSImageView()
    private let nameLabel = NSTextField(labelWithString: "")
    private let pathLabel = NSTextField(labelWithString: "")

    override var acceptsFirstResponder: Bool { true }

    init(url: URL) {
        self.url = url
        super.init(frame: .zero)
        wantsLayer = true
        focusRingType = .none
        layer?.cornerRadius = 7
        layer?.borderWidth = 1

        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
        iconView.image = NSImage(systemSymbolName: "doc.text", accessibilityDescription: nil)?.withSymbolConfiguration(config)
        iconView.translatesAutoresizingMaskIntoConstraints = false

        let baseName = url.deletingPathExtension().lastPathComponent
        let parentDir = url.deletingLastPathComponent().lastPathComponent

        nameLabel.stringValue = baseName
        nameLabel.font = .systemFont(ofSize: 12.5, weight: .medium)
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.isEditable = false
        nameLabel.isSelectable = false
        nameLabel.refusesFirstResponder = true
        nameLabel.translatesAutoresizingMaskIntoConstraints = false

        pathLabel.stringValue = parentDir
        pathLabel.font = .systemFont(ofSize: 10.5, weight: .regular)
        pathLabel.lineBreakMode = .byTruncatingMiddle
        pathLabel.isEditable = false
        pathLabel.isSelectable = false
        pathLabel.refusesFirstResponder = true
        pathLabel.translatesAutoresizingMaskIntoConstraints = false

        addSubview(iconView)
        addSubview(nameLabel)
        addSubview(pathLabel)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 42),
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 16),
            iconView.heightAnchor.constraint(equalToConstant: 16),

            nameLabel.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            nameLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 8),
            nameLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),

            pathLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 1),
            pathLabel.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            pathLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10)
        ])

        toolTip = url.path
        setAccessibilityRole(.button)
        setAccessibilityLabel(parentDir.isEmpty ? baseName : "\(baseName), \(parentDir)")
        updateStyle()
    }

    required init?(coder: NSCoder) { fatalError() }

    override func isAccessibilityElement() -> Bool { true }

    override func becomeFirstResponder() -> Bool {
        guard super.becomeFirstResponder() else { return false }
        keyboardFocused = true
        updateStyle()
        return true
    }

    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        if ok {
            keyboardFocused = false
            updateStyle()
        }
        return ok
    }

    override func keyDown(with event: NSEvent) {
        let mods = event.modifierFlags.intersection([.command, .option, .control])
        if mods.isEmpty && (event.keyCode == 49 || event.keyCode == 36 || event.keyCode == 76) {
            performClick(self)
            return
        }
        super.keyDown(with: event)
    }

    override func performClick(_ sender: Any?) {
        onOpen?(url)
    }

    override func accessibilityPerformPress() -> Bool {
        performClick(self)
        return true
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, alphaValue > 0.01 else { return nil }
        if superview != nil {
            let local = convert(point, from: superview)
            return bounds.contains(local) ? self : nil
        }
        return frame.contains(point) ? self : nil
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        hovered = true
        updateStyle()
    }

    override func mouseExited(with event: NSEvent) {
        hovered = false
        updateStyle()
    }

    override func mouseDown(with event: NSEvent) {
        performClick(self)
    }

    func refreshTheme() {
        updateStyle()
    }

    private func updateStyle() {
        let palette = StudioSheetPalette.current
        nameLabel.textColor = palette.primaryText
        pathLabel.textColor = palette.secondaryText
        if hovered || keyboardFocused {
            layer?.backgroundColor = palette.subtleHover.cgColor
            iconView.contentTintColor = palette.accent
        } else {
            layer?.backgroundColor = NSColor.clear.cgColor
            iconView.contentTintColor = palette.secondaryText
        }
        layer?.borderColor = (keyboardFocused ? palette.accent : NSColor.clear).cgColor
    }
}

@MainActor
private final class HubPanel: NSPanel {
    var onArrowKey: ((UInt16) -> Bool)?
    var onConfirmKey: (() -> Bool)?
    var onCancelKey: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func cancelOperation(_ sender: Any?) {
        onCancelKey?()
    }

    override func keyDown(with event: NSEvent) {
        let mods = event.modifierFlags.intersection([.command, .option, .control])
        if mods.isEmpty {
            switch event.keyCode {
            case 123, 124, 125, 126:
                if onArrowKey?(event.keyCode) == true { return }
            case 36, 76:
                if onConfirmKey?() == true { return }
            case 53:
                onCancelKey?()
                return
            default:
                break
            }
        }
        super.keyDown(with: event)
    }
}

@MainActor
private final class CustomTemplateBuilderSheet {
    enum Result {
        case saved(DocumentTemplate)
        case savedAndStart(DocumentTemplate)
    }

    private var panel: HubPanel?
    private weak var parentWindow: NSWindow?
    private let templateStore: TemplateStore
    private let lang: AppLanguage
    private var completion: ((Result?) -> Void)?

    private let nameField = StudioTextField(palette: .current, fontSize: 13)
    private let baseLayoutControl = NSSegmentedControl(labels: ["", "", "", ""], trackingMode: .selectOne, target: nil, action: nil)
    private let fontPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let structureControl = NSSegmentedControl(labels: ["", ""], trackingMode: .selectOne, target: nil, action: nil)
    private let starterGuideSwitch = NSSwitch()
    private var headerLabelRef: NSTextField?
    private var fieldLabels: [NSTextField] = []
    private var footerDividerRef: NSView?
    private var actionButtons: [StudioPillButton] = []

    private let layoutModes: [LayoutMode] = [.screenplayA4, .stagePlayModernA4, .proseA4, .poetryA4]

    init(templateStore: TemplateStore, lang: AppLanguage) {
        self.templateStore = templateStore
        self.lang = lang
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    func show(from parent: NSWindow, completion: @escaping (Result?) -> Void) {
        self.parentWindow = parent
        self.completion = completion

        let width: CGFloat = 476
        let height: CGFloat = 352
        let window = HubPanel(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = AppStrings.customBuilderTitle(lang)
        window.appearance = AppThemeMode.current.nsAppearance
        window.isReleasedWhenClosed = false
        window.onCancelKey = { [weak self] in self?.cancel() }
        window.onConfirmKey = { [weak self] in
            self?.saveAndStart()
            return true
        }
        self.panel = window

        let palette = StudioSheetPalette.current
        let root = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        root.wantsLayer = true
        root.layer?.backgroundColor = palette.windowBg.cgColor
        window.contentView = root

        let header = NSTextField(labelWithString: AppStrings.customBuilderTitle(lang))
        header.font = .systemFont(ofSize: 15, weight: .semibold)
        header.textColor = palette.primaryText
        header.translatesAutoresizingMaskIntoConstraints = false
        headerLabelRef = header

        let nameLabel = makeFieldLabel(AppStrings.customBuilderNameLabel(lang))
        nameField.palette = palette
        nameField.placeholderString = AppStrings.customBuilderNamePlaceholder(lang)
        nameField.target = self
        nameField.action = #selector(saveAndStart)

        let layoutLabel = makeFieldLabel(AppStrings.customBuilderBaseLayoutLabel(lang))
        baseLayoutControl.setLabel(AppStrings.customBuilderLayoutScreenplay(lang), forSegment: 0)
        baseLayoutControl.setLabel(AppStrings.customBuilderLayoutStage(lang), forSegment: 1)
        baseLayoutControl.setLabel(AppStrings.customBuilderLayoutProse(lang), forSegment: 2)
        baseLayoutControl.setLabel(AppStrings.customBuilderLayoutPoetry(lang), forSegment: 3)
        baseLayoutControl.segmentDistribution = .fillEqually
        baseLayoutControl.selectedSegment = 0
        baseLayoutControl.target = self
        baseLayoutControl.action = #selector(baseLayoutChanged)
        baseLayoutControl.translatesAutoresizingMaskIntoConstraints = false

        let fontLabel = makeFieldLabel(AppStrings.customBuilderFontLabel(lang))
        populateFonts()
        fontPopup.translatesAutoresizingMaskIntoConstraints = false

        let structureLabel = makeFieldLabel(AppStrings.customBuilderStructureLabel(lang))
        structureControl.setLabel(AppStrings.customBuilderSingle(lang), forSegment: 0)
        structureControl.setLabel(AppStrings.customBuilderMultiEpisode(lang), forSegment: 1)
        structureControl.segmentDistribution = .fillEqually
        structureControl.selectedSegment = 0
        structureControl.translatesAutoresizingMaskIntoConstraints = false

        let starterGuideLabel = makeFieldLabel(AppStrings.starterGuideLabel(lang))
        starterGuideSwitch.controlSize = .small
        starterGuideSwitch.state = StudioTemplatePreferences.includeStarterGuide ? .on : .off
        starterGuideSwitch.toolTip = AppStrings.starterGuideTooltip(lang)
        starterGuideSwitch.target = self
        starterGuideSwitch.action = #selector(starterGuideToggled)
        starterGuideSwitch.translatesAutoresizingMaskIntoConstraints = false

        fieldLabels = [nameLabel, layoutLabel, fontLabel, structureLabel, starterGuideLabel]

        let footerDivider = StudioBrand.makeDivider(color: palette.borderColor)
        footerDividerRef = footerDivider

        let cancelButton = StudioPillButton(
            title: AppStrings.cancelButton(lang),
            style: .subtle,
            palette: palette,
            height: 30,
            horizontalPadding: 14,
            centered: true
        )
        cancelButton.onClick = { [weak self] in self?.cancel() }

        let saveOnlyButton = StudioPillButton(
            title: AppStrings.customBuilderSaveOnly(lang),
            style: .neutral,
            palette: palette,
            height: 30,
            horizontalPadding: 14,
            centered: true
        )
        saveOnlyButton.onClick = { [weak self] in self?.saveOnly() }

        let saveAndStartButton = StudioPillButton(
            title: AppStrings.customBuilderSaveAndStart(lang),
            style: .primary,
            palette: palette,
            height: 30,
            horizontalPadding: 14,
            centered: true
        )
        saveAndStartButton.onClick = { [weak self] in self?.saveAndStart() }
        actionButtons = [cancelButton, saveOnlyButton, saveAndStartButton]

        for v in [header, nameLabel, nameField, layoutLabel, baseLayoutControl, fontLabel, fontPopup,
                  structureLabel, structureControl, starterGuideLabel, starterGuideSwitch, footerDivider,
                  cancelButton, saveOnlyButton, saveAndStartButton] {
            root.addSubview(v)
        }

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: root.topAnchor, constant: 18),
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),

            nameLabel.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 20),
            nameLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            nameLabel.widthAnchor.constraint(equalToConstant: 110),

            nameField.centerYAnchor.constraint(equalTo: nameLabel.centerYAnchor),
            nameField.leadingAnchor.constraint(equalTo: nameLabel.trailingAnchor, constant: 10),
            nameField.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),
            nameField.heightAnchor.constraint(equalToConstant: 28),

            layoutLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 20),
            layoutLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            layoutLabel.widthAnchor.constraint(equalToConstant: 110),

            baseLayoutControl.centerYAnchor.constraint(equalTo: layoutLabel.centerYAnchor),
            baseLayoutControl.leadingAnchor.constraint(equalTo: layoutLabel.trailingAnchor, constant: 10),
            baseLayoutControl.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),

            fontLabel.topAnchor.constraint(equalTo: layoutLabel.bottomAnchor, constant: 20),
            fontLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            fontLabel.widthAnchor.constraint(equalToConstant: 110),

            fontPopup.centerYAnchor.constraint(equalTo: fontLabel.centerYAnchor),
            fontPopup.leadingAnchor.constraint(equalTo: fontLabel.trailingAnchor, constant: 10),
            fontPopup.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),

            structureLabel.topAnchor.constraint(equalTo: fontLabel.bottomAnchor, constant: 20),
            structureLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            structureLabel.widthAnchor.constraint(equalToConstant: 110),

            structureControl.centerYAnchor.constraint(equalTo: structureLabel.centerYAnchor),
            structureControl.leadingAnchor.constraint(equalTo: structureLabel.trailingAnchor, constant: 10),
            structureControl.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),

            starterGuideLabel.topAnchor.constraint(equalTo: structureLabel.bottomAnchor, constant: 20),
            starterGuideLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            starterGuideLabel.widthAnchor.constraint(equalToConstant: 110),

            starterGuideSwitch.centerYAnchor.constraint(equalTo: starterGuideLabel.centerYAnchor),
            starterGuideSwitch.leadingAnchor.constraint(equalTo: starterGuideLabel.trailingAnchor, constant: 10),

            footerDivider.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            footerDivider.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            footerDivider.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -56),

            cancelButton.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            cancelButton.centerYAnchor.constraint(equalTo: root.bottomAnchor, constant: -28),

            saveAndStartButton.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),
            saveAndStartButton.centerYAnchor.constraint(equalTo: root.bottomAnchor, constant: -28),

            saveOnlyButton.trailingAnchor.constraint(equalTo: saveAndStartButton.leadingAnchor, constant: -10),
            saveOnlyButton.centerYAnchor.constraint(equalTo: root.bottomAnchor, constant: -28)
        ])

        NotificationCenter.default.addObserver(self, selector: #selector(handleStarterGuideChanged), name: .studioStarterGuideDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(handleThemeChanged), name: .studioThemeDidChange, object: nil)
        syncControlsForLayout()
        parent.beginSheet(window) { _ in }
        window.makeFirstResponder(nameField)
    }

    @objc private func handleThemeChanged() {
        guard let panel else { return }
        let palette = StudioSheetPalette.current
        panel.appearance = AppThemeMode.current.nsAppearance
        panel.contentView?.layer?.backgroundColor = palette.windowBg.cgColor
        headerLabelRef?.textColor = palette.primaryText
        for label in fieldLabels { label.textColor = palette.secondaryText }
        footerDividerRef?.layer?.backgroundColor = palette.borderColor.cgColor
        nameField.palette = palette
        for btn in actionButtons { btn.palette = palette }
    }

    @objc private func starterGuideToggled() {
        StudioTemplatePreferences.includeStarterGuide = (starterGuideSwitch.state == .on)
    }

    @objc private func handleStarterGuideChanged() {
        starterGuideSwitch.state = StudioTemplatePreferences.includeStarterGuide ? .on : .off
    }

    private func makeFieldLabel(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 12, weight: .medium)
        label.textColor = StudioBrand.textMuted
        label.alignment = .right
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }

    private func populateFonts() {
        fontPopup.removeAllItems()
        let entries = TypographyFontCatalog.availableCuratedEntries()
        var lastCategory: TypographyFontCategory?
        for entry in entries {
            if entry.category != lastCategory {
                if lastCategory != nil {
                    fontPopup.menu?.addItem(.separator())
                }
                let header = NSMenuItem(title: AppStrings.fontCategoryTitle(entry.category, lang), action: nil, keyEquivalent: "")
                header.isEnabled = false
                fontPopup.menu?.addItem(header)
                lastCategory = entry.category
            }
            let item = NSMenuItem(title: entry.name, action: nil, keyEquivalent: "")
            item.representedObject = entry.name
            fontPopup.menu?.addItem(item)
        }
    }

    private var selectedLayout: LayoutMode {
        let idx = max(0, min(layoutModes.count - 1, baseLayoutControl.selectedSegment))
        return layoutModes[idx]
    }

    @objc private func baseLayoutChanged() {
        syncControlsForLayout()
    }

    private func syncControlsForLayout() {
        let layout = selectedLayout
        let defaultFont = layout.defaultTypography.general.fontFamily
        if let item = fontPopup.menu?.items.first(where: { ($0.representedObject as? String) == defaultFont }) {
            fontPopup.select(item)
        }
        let multiTitle = layout.usesChapterLabels
            ? AppStrings.customBuilderMultiChapter(lang)
            : AppStrings.customBuilderMultiEpisode(lang)
        structureControl.setLabel(multiTitle, forSegment: 1)
    }

    private func buildAndSaveTemplate() -> DocumentTemplate? {
        let rawName = nameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = rawName.isEmpty ? AppStrings.customBuilderNamePlaceholder(lang) : rawName
        let font = (fontPopup.selectedItem?.representedObject as? String) ?? selectedLayout.defaultTypography.general.fontFamily
        let isMulti = structureControl.selectedSegment == 1
        let template = DocumentTemplate.makeCustom(
            name: name,
            baseLayout: selectedLayout,
            fontFamily: font,
            isMultiUnit: isMulti
        )
        do {
            try templateStore.save(template)
            return template
        } catch {
            NSApp.presentError(error)
            return nil
        }
    }

    private func dismiss(result: Result?) {
        NotificationCenter.default.removeObserver(self)
        guard let panel else { return }
        self.panel = nil
        parentWindow?.endSheet(panel)
        let cb = completion
        completion = nil
        cb?(result)
    }

    @objc private func cancel() {
        dismiss(result: nil)
    }

    @objc private func saveOnly() {
        guard let template = buildAndSaveTemplate() else { return }
        dismiss(result: .saved(template))
    }

    @objc private func saveAndStart() {
        guard let template = buildAndSaveTemplate() else { return }
        dismiss(result: .savedAndStart(template))
    }
}

@MainActor
final class NewProjectSheet: NSObject, NSWindowDelegate {
    enum Action {
        case chooseLocation(template: DocumentTemplate, name: String, useTabularAVMode: Bool)
        case startImmediately(template: DocumentTemplate, name: String, useTabularAVMode: Bool)
        case openRecent(URL)
        case openFilePanel
    }

    private let templateStore: TemplateStore
    private let recentStore: RecentDocumentsStore?
    private var isWelcomeHub = false
    private var selectedCategory: TemplateCategory = .filmTVStage
    private var selectedTemplate: DocumentTemplate = .screenplay
    private var useTabularAVMode = false
    private var panel: HubPanel?
    private weak var parentWindow: NSWindow?
    private var nameField: NSTextField?
    private var categoryControl: NSSegmentedControl?
    private var categoryGridContainer: NSStackView?
    private var customSectionHeader: NSTextField?
    private var customGridContainer: NSStackView?
    private var recentListStack: NSStackView?
    private var recentEmptyLabel: NSTextField?
    private var starterGuideSwitch: NSSwitch?
    private var avFormatContainer: NSView?
    private var avFormatHeightConstraint: NSLayoutConstraint?
    private var avNarrativeButton: StudioPillButton?
    private var avTabularButton: StudioPillButton?
    private var cards: [TemplateOptionCard] = []
    private var activeBuilder: CustomTemplateBuilderSheet?
    private var didReloadFromTemplateNotification = false
    private var lang: AppLanguage = .current
    private var completion: ((Action) -> Void)?
    private var onCloseHub: (() -> Void)?

    var isVisible: Bool { panel?.isVisible == true }
    var window: NSWindow? { panel }

    init(templateStore: TemplateStore = .shared, recentStore: RecentDocumentsStore? = nil) {
        self.templateStore = templateStore
        self.recentStore = recentStore
        super.init()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    private func restoreLastUsedTemplate() {
        let customs = templateStore.loadAll()
        if let savedID = StudioTemplatePreferences.loadLastTemplateID(),
           let found = (DocumentTemplate.builtIn + customs).first(where: { $0.id == savedID }) {
            selectedTemplate = found
            selectedCategory = found.category
        } else {
            selectedTemplate = .screenplay
            selectedCategory = .filmTVStage
        }
    }

    func showWelcomeHub(onClose: (() -> Void)? = nil, completion: @escaping (Action) -> Void) {
        self.isWelcomeHub = true
        self.parentWindow = nil
        self.onCloseHub = onClose
        self.completion = completion
        self.lang = AppLanguage.current
        restoreLastUsedTemplate()
        presentWindow()
    }

    func show(from parent: NSWindow?, completion: @escaping (Action) -> Void) {
        self.isWelcomeHub = false
        self.parentWindow = parent
        self.onCloseHub = nil
        self.completion = completion
        self.lang = AppLanguage.current
        restoreLastUsedTemplate()
        presentWindow()
    }

    func focus() {
        panel?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func close() {
        NotificationCenter.default.removeObserver(self)
        guard let panel else { return }
        self.panel = nil
        panel.delegate = nil
        if let parentWindow {
            parentWindow.endSheet(panel)
        } else {
            panel.close()
        }
        completion = nil
        onCloseHub = nil
    }

    private func presentWindow() {
        NotificationCenter.default.removeObserver(self)
        let width: CGFloat = isWelcomeHub ? 840 : 604
        let height: CGFloat = isWelcomeHub ? 556 : 518
        let styleMask: NSWindow.StyleMask = isWelcomeHub ? [.titled, .closable, .miniaturizable] : [.titled, .closable]

        let window = HubPanel(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
            styleMask: styleMask,
            backing: .buffered,
            defer: false
        )
        window.title = isWelcomeHub ? AppStrings.welcomeHubTitle(lang) : AppStrings.newProjectTitle(lang)
        window.appearance = AppThemeMode.current.nsAppearance
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.onArrowKey = { [weak self] keyCode in self?.handleArrowKey(keyCode) ?? false }
        window.onConfirmKey = { [weak self] in
            guard let self else { return false }
            self.startImmediately()
            return true
        }
        window.onCancelKey = { [weak self] in self?.cancel() }
        self.panel = window

        buildContentView(in: window, width: width, height: height)

        NotificationCenter.default.addObserver(self, selector: #selector(handleTemplatesChanged), name: .studioTemplatesDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(handleRecentChanged), name: .studioRecentDocumentsDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(handleLanguageChanged), name: .studioLanguageDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(handleThemeChanged), name: .studioThemeDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(handleStarterGuideChanged), name: .studioStarterGuideDidChange, object: nil)

        if let parent = parentWindow {
            parent.beginSheet(window) { _ in }
        } else {
            window.center()
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
        window.makeFirstResponder(window)
    }

    private func buildContentView(in window: HubPanel, width: CGFloat, height: CGFloat) {
        let palette = StudioSheetPalette.current
        window.appearance = AppThemeMode.current.nsAppearance
        let root = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        root.wantsLayer = true
        root.layer?.backgroundColor = palette.windowBg.cgColor
        window.contentView = root

        let mainArea = NSView()
        mainArea.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(mainArea)

        if isWelcomeHub {
            let sidebar = buildSidebar()
            let divider = NSView()
            divider.wantsLayer = true
            divider.layer?.backgroundColor = StudioBrand.borderSubtle.cgColor
            divider.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(sidebar)
            root.addSubview(divider)

            NSLayoutConstraint.activate([
                sidebar.topAnchor.constraint(equalTo: root.topAnchor),
                sidebar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
                sidebar.bottomAnchor.constraint(equalTo: root.bottomAnchor),
                sidebar.widthAnchor.constraint(equalToConstant: 240),

                divider.topAnchor.constraint(equalTo: root.topAnchor),
                divider.leadingAnchor.constraint(equalTo: sidebar.trailingAnchor),
                divider.bottomAnchor.constraint(equalTo: root.bottomAnchor),
                divider.widthAnchor.constraint(equalToConstant: 1),

                mainArea.topAnchor.constraint(equalTo: root.topAnchor),
                mainArea.leadingAnchor.constraint(equalTo: divider.trailingAnchor),
                mainArea.trailingAnchor.constraint(equalTo: root.trailingAnchor),
                mainArea.bottomAnchor.constraint(equalTo: root.bottomAnchor)
            ])
        } else {
            NSLayoutConstraint.activate([
                mainArea.topAnchor.constraint(equalTo: root.topAnchor),
                mainArea.leadingAnchor.constraint(equalTo: root.leadingAnchor),
                mainArea.trailingAnchor.constraint(equalTo: root.trailingAnchor),
                mainArea.bottomAnchor.constraint(equalTo: root.bottomAnchor)
            ])
        }

        buildTemplatePicker(in: mainArea)
        rebuildCategoryGrid()
        rebuildCustomSection(with: templateStore.loadAll())
        select(selectedTemplate)
    }

    private static func shortVersionLabel() -> String {
        if Bundle.main.bundleIdentifier?.hasPrefix("studio.1564") == true,
           let raw = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String, !raw.isEmpty {
            let parts = raw.split(separator: ".")
            if parts.count >= 2 { return "v\(parts[0]).\(parts[1])" }
            return "v\(raw)"
        }
        return "v3.1"
    }

    private func buildSidebar() -> NSView {
        let sidebar = NSView()
        sidebar.wantsLayer = true
        sidebar.layer?.backgroundColor = StudioBrand.bgSidebar.cgColor
        sidebar.translatesAutoresizingMaskIntoConstraints = false

        let logoBadge = StudioLogoBadgeView(size: 34)

        let brandTitle = NSTextField(labelWithString: "1564 Studio")
        brandTitle.font = .systemFont(ofSize: 15, weight: .semibold)
        brandTitle.textColor = StudioBrand.textPrimary
        brandTitle.isEditable = false
        brandTitle.isSelectable = false
        brandTitle.translatesAutoresizingMaskIntoConstraints = false

        let brandSubtitle = NSTextField(labelWithString: Self.shortVersionLabel())
        brandSubtitle.font = .systemFont(ofSize: 11, weight: .regular)
        brandSubtitle.textColor = StudioBrand.textMuted
        brandSubtitle.isEditable = false
        brandSubtitle.isSelectable = false
        brandSubtitle.translatesAutoresizingMaskIntoConstraints = false

        let recentHeader = makeSectionHeader(AppStrings.welcomeRecentHeader(lang))

        let recentScroll = NSScrollView()
        recentScroll.drawsBackground = false
        recentScroll.hasVerticalScroller = true
        recentScroll.autohidesScrollers = true
        recentScroll.borderType = .noBorder
        recentScroll.focusRingType = .none
        recentScroll.translatesAutoresizingMaskIntoConstraints = false

        let recentDoc = FlippedContentView()
        recentDoc.translatesAutoresizingMaskIntoConstraints = false
        recentScroll.documentView = recentDoc

        let recentStack = NSStackView()
        recentStack.orientation = .vertical
        recentStack.alignment = .leading
        recentStack.spacing = 4
        recentStack.translatesAutoresizingMaskIntoConstraints = false
        recentDoc.addSubview(recentStack)
        self.recentListStack = recentStack

        let emptyLabel = NSTextField(labelWithString: AppStrings.welcomeNoRecent(lang))
        emptyLabel.font = .systemFont(ofSize: 12, weight: .regular)
        emptyLabel.textColor = StudioBrand.textSubtle
        emptyLabel.isEditable = false
        emptyLabel.isSelectable = false
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        self.recentEmptyLabel = emptyLabel
        recentDoc.addSubview(emptyLabel)

        let openButton = StudioPillButton(
            title: AppStrings.welcomeOpenFileButton(lang),
            symbolName: "folder",
            shortcut: "⌘O",
            style: .neutral,
            palette: .current,
            height: 34,
            horizontalPadding: 14,
            iconGap: 8,
            cornerRadius: StudioBrand.radiusControl,
            fontSize: 12.5,
            symbolPointSize: 12.5,
            expandsContent: true
        )
        openButton.onClick = { [weak self] in self?.openExistingFile() }

        for v in [logoBadge, brandTitle, brandSubtitle, recentHeader, recentScroll, openButton] {
            sidebar.addSubview(v)
        }

        NSLayoutConstraint.activate([
            logoBadge.topAnchor.constraint(equalTo: sidebar.topAnchor, constant: 18),
            logoBadge.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor, constant: 16),

            brandTitle.topAnchor.constraint(equalTo: logoBadge.topAnchor, constant: 1),
            brandTitle.leadingAnchor.constraint(equalTo: logoBadge.trailingAnchor, constant: 10),
            brandTitle.trailingAnchor.constraint(lessThanOrEqualTo: sidebar.trailingAnchor, constant: -14),

            brandSubtitle.topAnchor.constraint(equalTo: brandTitle.bottomAnchor, constant: 1),
            brandSubtitle.leadingAnchor.constraint(equalTo: brandTitle.leadingAnchor),

            recentHeader.topAnchor.constraint(equalTo: logoBadge.bottomAnchor, constant: 20),
            recentHeader.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor, constant: 16),

            recentScroll.topAnchor.constraint(equalTo: recentHeader.bottomAnchor, constant: 8),
            recentScroll.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor, constant: 10),
            recentScroll.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor, constant: -10),
            recentScroll.bottomAnchor.constraint(equalTo: openButton.topAnchor, constant: -12),

            recentDoc.leadingAnchor.constraint(equalTo: recentScroll.contentView.leadingAnchor),
            recentDoc.trailingAnchor.constraint(equalTo: recentScroll.contentView.trailingAnchor),
            recentDoc.topAnchor.constraint(equalTo: recentScroll.contentView.topAnchor),

            recentStack.topAnchor.constraint(equalTo: recentDoc.topAnchor),
            recentStack.leadingAnchor.constraint(equalTo: recentDoc.leadingAnchor),
            recentStack.trailingAnchor.constraint(equalTo: recentDoc.trailingAnchor),
            recentStack.bottomAnchor.constraint(equalTo: recentDoc.bottomAnchor),

            emptyLabel.topAnchor.constraint(equalTo: recentDoc.topAnchor, constant: 8),
            emptyLabel.leadingAnchor.constraint(equalTo: recentDoc.leadingAnchor, constant: 6),

            openButton.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor, constant: 14),
            openButton.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor, constant: -14),
            openButton.bottomAnchor.constraint(equalTo: sidebar.bottomAnchor, constant: -16)
        ])

        rebuildRecentList()
        return sidebar
    }

    private func buildTemplatePicker(in container: NSView) {
        let tabs = NSSegmentedControl(
            labels: [AppStrings.templateCategoryFilmTVStage(lang), AppStrings.templateCategoryLiterary(lang)],
            trackingMode: .selectOne,
            target: self,
            action: #selector(categoryChanged)
        )
        tabs.selectedSegment = selectedCategory == .filmTVStage ? 0 : 1
        tabs.segmentDistribution = .fit
        tabs.translatesAutoresizingMaskIntoConstraints = false
        self.categoryControl = tabs

        let customBtn = StudioPillButton(
            title: AppStrings.customizeYourOwnButton(lang),
            symbolName: "slider.horizontal.3",
            style: .accent,
            palette: .current,
            height: 32,
            horizontalPadding: 14,
            iconGap: 8,
            cornerRadius: StudioBrand.radiusControl,
            fontSize: 12.5,
            symbolPointSize: 12.5
        )
        customBtn.onClick = { [weak self] in self?.openCustomBuilder() }

        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.focusRingType = .none
        scroll.translatesAutoresizingMaskIntoConstraints = false

        let docView = FlippedContentView()
        docView.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = docView

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        docView.addSubview(stack)

        let categoryGrid = NSStackView()
        categoryGrid.orientation = .vertical
        categoryGrid.alignment = .leading
        categoryGrid.spacing = 10
        categoryGrid.translatesAutoresizingMaskIntoConstraints = false
        self.categoryGridContainer = categoryGrid
        stack.addArrangedSubview(categoryGrid)

        let customHeader = makeSectionHeader(AppStrings.templateCustomHeader(lang))
        self.customSectionHeader = customHeader
        let customGrid = NSStackView()
        customGrid.orientation = .vertical
        customGrid.alignment = .leading
        customGrid.spacing = 10
        customGrid.translatesAutoresizingMaskIntoConstraints = false
        self.customGridContainer = customGrid

        stack.addArrangedSubview(customHeader)
        stack.addArrangedSubview(customGrid)
        stack.setCustomSpacing(16, after: categoryGrid)

        let nameLabel = NSTextField(labelWithString: AppStrings.newProjectNameLabel(lang))
        nameLabel.font = .systemFont(ofSize: 11.5, weight: .medium)
        nameLabel.textColor = StudioBrand.textMuted
        nameLabel.isEditable = false
        nameLabel.isSelectable = false
        nameLabel.translatesAutoresizingMaskIntoConstraints = false

        let field = StudioTextField(palette: .current, fontSize: 13)
        field.placeholderString = AppStrings.newProjectNamePlaceholder(lang)
        field.target = self
        field.action = #selector(startImmediately)
        self.nameField = field

        let startButton = StudioPillButton(
            title: AppStrings.newProjectStartNow(lang),
            style: .primary,
            palette: .current,
            height: 32,
            horizontalPadding: 16,
            cornerRadius: StudioBrand.radiusControl,
            fontSize: 12.5,
            centered: true
        )
        startButton.onClick = { [weak self] in self?.startImmediately() }

        let chooseLocButton = StudioPillButton(
            title: AppStrings.newProjectChooseLocation(lang),
            style: .neutral,
            palette: .current,
            height: 32,
            horizontalPadding: 14,
            cornerRadius: StudioBrand.radiusControl,
            fontSize: 12.5,
            centered: true
        )
        chooseLocButton.onClick = { [weak self] in self?.chooseLocation() }

        let guideToggle = NSSwitch()
        guideToggle.controlSize = .small
        guideToggle.state = StudioTemplatePreferences.includeStarterGuide ? .on : .off
        guideToggle.toolTip = AppStrings.starterGuideTooltip(lang)
        guideToggle.target = self
        guideToggle.action = #selector(starterGuideToggled)
        guideToggle.translatesAutoresizingMaskIntoConstraints = false
        self.starterGuideSwitch = guideToggle

        let guideLabel = NSTextField(labelWithString: AppStrings.starterGuideLabel(lang))
        guideLabel.font = .systemFont(ofSize: 12, weight: .medium)
        guideLabel.textColor = StudioBrand.textMuted
        guideLabel.isEditable = false
        guideLabel.isSelectable = false
        guideLabel.refusesFirstResponder = true
        guideLabel.toolTip = AppStrings.starterGuideTooltip(lang)
        guideLabel.translatesAutoresizingMaskIntoConstraints = false

        let guideRow = NSStackView(views: [guideToggle, guideLabel])
        guideRow.orientation = .horizontal
        guideRow.alignment = .centerY
        guideRow.spacing = 7
        guideRow.translatesAutoresizingMaskIntoConstraints = false

        let avContainer = NSView()
        avContainer.wantsLayer = true
        avContainer.layer?.backgroundColor = StudioBrand.bgSurface.cgColor
        avContainer.layer?.cornerRadius = StudioBrand.radiusControl
        avContainer.layer?.borderWidth = 1
        avContainer.layer?.borderColor = StudioBrand.borderSubtle.cgColor
        avContainer.translatesAutoresizingMaskIntoConstraints = false
        self.avFormatContainer = avContainer

        let avFormatLabel = NSTextField(labelWithString: AppStrings.avFormatModeLabel(lang))
        avFormatLabel.font = .systemFont(ofSize: 11.5, weight: .medium)
        avFormatLabel.textColor = StudioBrand.textMuted
        avFormatLabel.isEditable = false
        avFormatLabel.isSelectable = false
        avFormatLabel.translatesAutoresizingMaskIntoConstraints = false

        let narrativeBtn = StudioPillButton(
            title: AppStrings.avFormatNarrative(lang),
            symbolName: "doc.plaintext",
            style: .accent,
            palette: .current,
            height: 26,
            horizontalPadding: 11,
            iconGap: 6,
            cornerRadius: 6,
            fontSize: 11.5,
            symbolPointSize: 11,
            centered: true
        )
        narrativeBtn.onClick = { [weak self] in self?.setTabularAVMode(false) }
        self.avNarrativeButton = narrativeBtn

        let tabularBtn = StudioPillButton(
            title: AppStrings.avFormatTabular(lang),
            symbolName: "tablecells",
            style: .subtle,
            palette: .current,
            height: 26,
            horizontalPadding: 11,
            iconGap: 6,
            cornerRadius: 6,
            fontSize: 11.5,
            symbolPointSize: 11,
            centered: true
        )
        tabularBtn.onClick = { [weak self] in self?.setTabularAVMode(true) }
        self.avTabularButton = tabularBtn

        narrativeBtn.setContentHuggingPriority(.defaultLow, for: .horizontal)
        tabularBtn.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let avButtonsStack = NSStackView(views: [narrativeBtn, tabularBtn])
        avButtonsStack.orientation = .horizontal
        avButtonsStack.distribution = .fillEqually
        avButtonsStack.alignment = .centerY
        avButtonsStack.spacing = 6
        avButtonsStack.translatesAutoresizingMaskIntoConstraints = false

        avFormatLabel.setContentHuggingPriority(.required, for: .horizontal)
        avFormatLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

        avContainer.addSubview(avFormatLabel)
        avContainer.addSubview(avButtonsStack)
        NSLayoutConstraint.activate([
            avFormatLabel.leadingAnchor.constraint(equalTo: avContainer.leadingAnchor, constant: 12),
            avFormatLabel.centerYAnchor.constraint(equalTo: avContainer.centerYAnchor),
            avButtonsStack.leadingAnchor.constraint(equalTo: avFormatLabel.trailingAnchor, constant: 12),
            avButtonsStack.trailingAnchor.constraint(equalTo: avContainer.trailingAnchor, constant: -8),
            avButtonsStack.centerYAnchor.constraint(equalTo: avContainer.centerYAnchor),
            narrativeBtn.widthAnchor.constraint(equalTo: tabularBtn.widthAnchor)
        ])

        let avHeight = avContainer.heightAnchor.constraint(equalToConstant: 0)
        self.avFormatHeightConstraint = avHeight

        for view in [tabs, customBtn, scroll, avContainer, nameLabel, field, guideRow, chooseLocButton, startButton] {
            container.addSubview(view)
        }

        var constraints: [NSLayoutConstraint] = [
            tabs.topAnchor.constraint(equalTo: container.topAnchor, constant: 18),
            tabs.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 22),

            customBtn.centerYAnchor.constraint(equalTo: tabs.centerYAnchor),
            customBtn.leadingAnchor.constraint(greaterThanOrEqualTo: tabs.trailingAnchor, constant: 12),
            customBtn.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -22),

            scroll.topAnchor.constraint(equalTo: tabs.bottomAnchor, constant: 14),
            scroll.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 22),
            scroll.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -22),
            scroll.bottomAnchor.constraint(equalTo: avContainer.topAnchor, constant: -10),

            avContainer.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 22),
            avContainer.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -22),
            avHeight,
            avContainer.bottomAnchor.constraint(equalTo: nameLabel.topAnchor, constant: -10),

            docView.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            docView.trailingAnchor.constraint(equalTo: scroll.contentView.trailingAnchor),
            docView.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),

            stack.topAnchor.constraint(equalTo: docView.topAnchor),
            stack.leadingAnchor.constraint(equalTo: docView.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: docView.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: docView.bottomAnchor, constant: -6),

            categoryGrid.widthAnchor.constraint(equalTo: stack.widthAnchor),
            customGrid.widthAnchor.constraint(equalTo: stack.widthAnchor),

            nameLabel.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 22),
            nameLabel.bottomAnchor.constraint(equalTo: field.topAnchor, constant: -6),

            field.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 22),
            field.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -22),
            field.heightAnchor.constraint(equalToConstant: 30),
            field.bottomAnchor.constraint(equalTo: startButton.topAnchor, constant: -16),

            startButton.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -22),
            startButton.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -16),

            chooseLocButton.trailingAnchor.constraint(equalTo: startButton.leadingAnchor, constant: -10),
            chooseLocButton.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -16),

            guideRow.centerYAnchor.constraint(equalTo: startButton.centerYAnchor),
            guideRow.trailingAnchor.constraint(lessThanOrEqualTo: chooseLocButton.leadingAnchor, constant: -12)
        ]

        if isWelcomeHub {
            constraints.append(guideRow.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 22))
        } else {
            let cancelButton = StudioPillButton(
                title: AppStrings.cancelButton(lang),
                style: .subtle,
                palette: .current,
                height: 32,
                horizontalPadding: 14,
                cornerRadius: StudioBrand.radiusControl,
                fontSize: 12.5,
                centered: true
            )
            cancelButton.onClick = { [weak self] in self?.cancel() }
            container.addSubview(cancelButton)
            constraints.append(contentsOf: [
                cancelButton.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 22),
                cancelButton.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -16),
                guideRow.leadingAnchor.constraint(equalTo: cancelButton.trailingAnchor, constant: 14)
            ])
        }

        NSLayoutConstraint.activate(constraints)
    }

    private func makeSectionHeader(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 10.5, weight: .semibold)
        label.textColor = StudioBrand.textSecondary
        label.isEditable = false
        label.isSelectable = false
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }

    private func populateGrid(_ grid: NSStackView, with templates: [DocumentTemplate]) {
        for index in stride(from: 0, to: templates.count, by: 2) {
            let row = NSStackView()
            row.orientation = .horizontal
            row.distribution = .fillEqually
            row.spacing = 10
            row.translatesAutoresizingMaskIntoConstraints = false

            let leftCard = makeCard(for: templates[index])
            row.addArrangedSubview(leftCard)
            if index + 1 < templates.count {
                let rightCard = makeCard(for: templates[index + 1])
                row.addArrangedSubview(rightCard)
            } else {
                let spacer = NSView()
                spacer.translatesAutoresizingMaskIntoConstraints = false
                row.addArrangedSubview(spacer)
            }

            grid.addArrangedSubview(row)
            NSLayoutConstraint.activate([
                row.widthAnchor.constraint(equalTo: grid.widthAnchor),
                leftCard.heightAnchor.constraint(equalToConstant: 78)
            ])
        }
    }

    private func makeCard(for template: DocumentTemplate) -> TemplateOptionCard {
        let card = TemplateOptionCard(template: template, lang: lang)
        card.translatesAutoresizingMaskIntoConstraints = false
        card.onSelect = { [weak self, weak card] in
            self?.select(template)
            if let panel = self?.panel, panel.firstResponder !== card {
                panel.makeFirstResponder(panel)
            }
        }
        card.onDoubleClick = { [weak self] in
            self?.select(template)
            self?.startImmediately()
        }
        if !template.isBuiltIn {
            card.onDelete = { [weak self] in self?.deleteCustomTemplate(template) }
        }
        cards.append(card)
        return card
    }

    private func rebuildCategoryGrid() {
        guard let grid = categoryGridContainer else { return }
        cards.removeAll { $0.template.isBuiltIn }
        for view in grid.arrangedSubviews {
            grid.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        let templates = DocumentTemplate.builtIn(in: selectedCategory)
        populateGrid(grid, with: templates)
        // Reorder cards array so built-in cards precede custom cards for keyboard navigation.
        let builtIns = cards.filter { $0.template.isBuiltIn }
        let customs = cards.filter { !$0.template.isBuiltIn }
        cards = builtIns + customs
    }

    private func rebuildCustomSection(with templates: [DocumentTemplate]) {
        guard let customHeader = customSectionHeader,
              let customGrid = customGridContainer else { return }
        cards.removeAll { !$0.template.isBuiltIn }
        for view in customGrid.arrangedSubviews {
            customGrid.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        let hasCustom = !templates.isEmpty
        customHeader.isHidden = !hasCustom
        customGrid.isHidden = !hasCustom
        if hasCustom {
            populateGrid(customGrid, with: templates)
        }
    }

    private func rebuildRecentList() {
        guard let stack = recentListStack, let emptyLabel = recentEmptyLabel else { return }
        for view in stack.arrangedSubviews {
            stack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        let urls = (recentStore?.recentURLs() ?? []).filter { FileManager.default.fileExists(atPath: $0.path) }
        emptyLabel.isHidden = !urls.isEmpty
        for url in urls {
            let row = RecentProjectRow(url: url)
            row.translatesAutoresizingMaskIntoConstraints = false
            row.onOpen = { [weak self] targetURL in
                self?.dismiss(action: .openRecent(targetURL))
            }
            stack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
    }

    private func deleteCustomTemplate(_ template: DocumentTemplate) {
        do {
            didReloadFromTemplateNotification = false
            try templateStore.delete(id: template.id)
            if !didReloadFromTemplateNotification {
                rebuildCustomSection(with: templateStore.loadAll())
            }
            if selectedTemplate.id == template.id {
                select(DocumentTemplate.builtIn(in: selectedCategory).first ?? .screenplay)
            } else {
                select(selectedTemplate)
            }
        } catch {
            NSApp.presentError(error)
        }
    }

    private func select(_ template: DocumentTemplate) {
        selectedTemplate = template
        for card in cards {
            let selected = (card.template.id == template.id)
            card.isSelected = selected
            if selected {
                card.scrollToVisible(card.bounds)
            }
        }
        updateAVFormatPickerVisibility()
    }

    private func setTabularAVMode(_ tabular: Bool) {
        useTabularAVMode = tabular
        updateAVFormatPickerVisibility()
    }

    private func updateAVFormatPickerVisibility() {
        let supported = selectedTemplate.supportsTabularAVMode
        if !supported {
            useTabularAVMode = false
        }
        avFormatContainer?.isHidden = !supported
        avFormatHeightConstraint?.constant = supported ? 38 : 0
        avNarrativeButton?.style = useTabularAVMode ? .subtle : .accent
        avTabularButton?.style = useTabularAVMode ? .accent : .subtle
    }

    private func handleArrowKey(_ keyCode: UInt16) -> Bool {
        guard !cards.isEmpty else { return false }
        let isEditingText = panel?.firstResponder is NSTextView
        // Let Left/Right move cursor inside the Project Name field when editing text.
        if isEditingText && (keyCode == 123 || keyCode == 124) {
            return false
        }
        let currentIndex = cards.firstIndex(where: { $0.template.id == selectedTemplate.id }) ?? 0
        let nextIndex: Int
        switch keyCode {
        case 123: // Left
            nextIndex = max(0, currentIndex - 1)
        case 124: // Right
            nextIndex = min(cards.count - 1, currentIndex + 1)
        case 125: // Down
            nextIndex = min(cards.count - 1, currentIndex + 2)
        case 126: // Up
            nextIndex = max(0, currentIndex - 2)
        default:
            return false
        }
        select(cards[nextIndex].template)
        return true
    }

    @objc private func categoryChanged() {
        let seg = categoryControl?.selectedSegment ?? 0
        selectedCategory = (seg == 1) ? .literaryWorks : .filmTVStage
        rebuildCategoryGrid()
        if let first = DocumentTemplate.builtIn(in: selectedCategory).first {
            select(first)
        }
    }

    @objc private func starterGuideToggled() {
        guard let toggle = starterGuideSwitch else { return }
        StudioTemplatePreferences.includeStarterGuide = (toggle.state == .on)
    }

    @objc private func handleStarterGuideChanged() {
        starterGuideSwitch?.state = StudioTemplatePreferences.includeStarterGuide ? .on : .off
    }

    @objc private func handleLanguageChanged() {
        guard let panel else { return }
        let savedName = nameField?.stringValue ?? ""
        lang = AppLanguage.current
        panel.title = isWelcomeHub ? AppStrings.welcomeHubTitle(lang) : AppStrings.newProjectTitle(lang)
        cards.removeAll()
        let contentSize = panel.contentRect(forFrameRect: panel.frame).size
        buildContentView(in: panel, width: contentSize.width, height: contentSize.height)
        nameField?.stringValue = savedName
    }

    @objc private func handleThemeChanged() {
        guard let panel else { return }
        let savedName = nameField?.stringValue ?? ""
        cards.removeAll()
        let contentSize = panel.contentRect(forFrameRect: panel.frame).size
        buildContentView(in: panel, width: contentSize.width, height: contentSize.height)
        nameField?.stringValue = savedName
    }

    @objc private func handleTemplatesChanged() {
        didReloadFromTemplateNotification = true
        rebuildCustomSection(with: templateStore.loadAll())
        select(selectedTemplate)
    }

    @objc private func handleRecentChanged() {
        rebuildRecentList()
    }

    @objc private func openCustomBuilder() {
        guard let panel else { return }
        didReloadFromTemplateNotification = false
        let builder = CustomTemplateBuilderSheet(templateStore: templateStore, lang: lang)
        activeBuilder = builder
        builder.show(from: panel) { [weak self] result in
            guard let self else { return }
            self.activeBuilder = nil
            guard let result else { return }
            if !self.didReloadFromTemplateNotification {
                self.rebuildCustomSection(with: self.templateStore.loadAll())
            }
            switch result {
            case .saved(let template):
                self.select(template)
            case .savedAndStart(let template):
                StudioTemplatePreferences.saveLastTemplateID(template.id)
                self.select(template)
                let name = self.nameField?.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                self.dismiss(action: .startImmediately(template: template, name: name, useTabularAVMode: false))
            }
        }
    }

    @objc private func openExistingFile() {
        completion?(.openFilePanel)
    }

    private func dismiss(action: Action?) {
        NotificationCenter.default.removeObserver(self)
        guard let panel else { return }
        self.panel = nil
        panel.delegate = nil
        if let parentWindow {
            parentWindow.endSheet(panel)
        } else {
            panel.close()
        }
        let cb = completion
        let closeCb = onCloseHub
        completion = nil
        onCloseHub = nil
        if let action {
            cb?(action)
        } else {
            closeCb?()
        }
    }

    func windowWillClose(_ notification: Notification) {
        NotificationCenter.default.removeObserver(self)
        panel?.delegate = nil
        panel = nil
        let closeCb = onCloseHub
        completion = nil
        onCloseHub = nil
        closeCb?()
    }

    @objc private func cancel() {
        dismiss(action: nil)
    }

    @objc private func startImmediately() {
        StudioTemplatePreferences.saveLastTemplateID(selectedTemplate.id)
        let name = nameField?.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let tabular = selectedTemplate.supportsTabularAVMode && useTabularAVMode
        dismiss(action: .startImmediately(template: selectedTemplate, name: name, useTabularAVMode: tabular))
    }

    @objc private func chooseLocation() {
        StudioTemplatePreferences.saveLastTemplateID(selectedTemplate.id)
        let name = nameField?.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let tabular = selectedTemplate.supportsTabularAVMode && useTabularAVMode
        dismiss(action: .chooseLocation(template: selectedTemplate, name: name, useTabularAVMode: tabular))
    }
}
