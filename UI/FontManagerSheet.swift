import AppKit

@MainActor
final class TargetRowButton: NSControl {
    let typographyTarget: TypographyTarget
    var onSelect: ((TypographyTarget) -> Void)?
    var isSelected = false { didSet { updateStyle() } }
    var hasOverride = false { didSet { dotView.isHidden = !hasOverride } }

    var palette: StudioSheetPalette {
        didSet { updateStyle() }
    }
    private let titleLabel = NSTextField(labelWithString: "")
    private let dotView = NSView()
    private var hovered = false
    private var keyboardFocused = false
    private var tracking: NSTrackingArea?

    override var acceptsFirstResponder: Bool { true }

    init(target: TypographyTarget, title: String, palette: StudioSheetPalette) {
        self.typographyTarget = target
        self.palette = palette
        super.init(frame: .zero)
        wantsLayer = true
        focusRingType = .none
        layer?.cornerRadius = StudioBrand.radiusCompact
        layer?.borderWidth = 1
        translatesAutoresizingMaskIntoConstraints = false

        titleLabel.stringValue = title
        titleLabel.font = .systemFont(ofSize: 12.5, weight: .regular)
        titleLabel.textColor = palette.secondaryText
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.isEditable = false
        titleLabel.isSelectable = false
        titleLabel.refusesFirstResponder = true
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        dotView.wantsLayer = true
        dotView.layer?.cornerRadius = 3
        dotView.layer?.backgroundColor = palette.accent.cgColor
        dotView.isHidden = true
        dotView.translatesAutoresizingMaskIntoConstraints = false

        addSubview(titleLabel)
        addSubview(dotView)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 26),
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            dotView.leadingAnchor.constraint(greaterThanOrEqualTo: titleLabel.trailingAnchor, constant: 6),
            dotView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            dotView.centerYAnchor.constraint(equalTo: centerYAnchor),
            dotView.widthAnchor.constraint(equalToConstant: 6),
            dotView.heightAnchor.constraint(equalToConstant: 6)
        ])
        setAccessibilityRole(.button)
        setAccessibilityLabel(title)
        updateStyle()
    }

    required init?(coder: NSCoder) { fatalError() }

    override func isAccessibilityElement() -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, alphaValue > 0.01 else { return nil }
        if superview != nil {
            let local = convert(point, from: superview)
            return bounds.contains(local) ? self : nil
        }
        return frame.contains(point) ? self : nil
    }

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
        onSelect?(typographyTarget)
    }

    override func accessibilityPerformPress() -> Bool {
        performClick(self)
        return true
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

    private func updateStyle() {
        dotView.layer?.backgroundColor = palette.accent.cgColor
        if isSelected {
            layer?.backgroundColor = palette.accent.withAlphaComponent(palette.isLight ? 0.16 : 0.22).cgColor
            titleLabel.textColor = palette.primaryText
            titleLabel.font = .systemFont(ofSize: 12.5, weight: .semibold)
        } else if hovered || keyboardFocused {
            layer?.backgroundColor = palette.subtleHover.cgColor
            titleLabel.textColor = palette.primaryText
            titleLabel.font = .systemFont(ofSize: 12.5, weight: .regular)
        } else {
            layer?.backgroundColor = NSColor.clear.cgColor
            titleLabel.textColor = palette.secondaryText
            titleLabel.font = .systemFont(ofSize: 12.5, weight: .regular)
        }
        layer?.borderColor = (keyboardFocused ? palette.accent : NSColor.clear).cgColor
    }
}

@MainActor
private final class FontManagerPanel: NSPanel {
    var onCancel: (() -> Void)?
    var onConfirm: (() -> Void)?

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }

    override func keyDown(with event: NSEvent) {
        if event.modifierFlags.intersection([.command, .option, .control]).isEmpty,
           event.keyCode == 36 || event.keyCode == 76 {
            onConfirm?()
            return
        }
        super.keyDown(with: event)
    }
}

@MainActor
final class FontManagerSheet: NSObject, NSWindowDelegate {
    private var panel: FontManagerPanel?
    private weak var parentWindow: NSWindow?
    private var profile: TypographyProfile = .a4Standard
    private var defaultProfile: TypographyProfile = .a4Standard
    private var layoutMode: LayoutMode = .screenplayA4
    private var warmPaper = false
    private var palette: StudioSheetPalette = .current
    private var selectedTarget: TypographyTarget = .general
    private var completion: ((TypographyProfile) -> Void)?
    private var dismissHandler: (() -> Void)?
    private var lang: AppLanguage = .current

    private var sidebarView: NSView?
    private var sectionHeaders: [NSTextField] = []
    private var fieldLabels: [NSTextField] = []
    private var previewCardView: NSView?
    private var previewCaptionLabel: NSTextField?
    private var footerDividerView: NSView?
    private var footerButtons: [StudioPillButton] = []

    private var rowButtons: [TypographyTarget: TargetRowButton] = [:]
    private let targetTitleLabel = NSTextField(labelWithString: "")
    private let targetHintLabel = NSTextField(wrappingLabelWithString: "")
    private let fontPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let sizePopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let boldCheck = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let italicCheck = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let underlineCheck = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let capsControl = NSSegmentedControl(labels: ["", ""], trackingMode: .selectOne, target: nil, action: nil)
    private let previewTextField = NSTextField(wrappingLabelWithString: "")
    private var isSyncingControls = false

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    func show(
        from parent: NSWindow,
        profile initial: TypographyProfile,
        layoutMode: LayoutMode = .screenplayA4,
        defaultProfile: TypographyProfile? = nil,
        warmPaper: Bool = false,
        onDismiss: (() -> Void)? = nil,
        onApply: @escaping (TypographyProfile) -> Void
    ) {
        self.parentWindow = parent
        self.profile = initial
        self.layoutMode = layoutMode
        self.defaultProfile = defaultProfile ?? layoutMode.defaultTypography
        self.warmPaper = warmPaper
        self.palette = .current
        self.dismissHandler = onDismiss
        self.completion = onApply
        self.lang = AppLanguage.current
        self.selectedTarget = .general
        self.rowButtons = [:]
        self.sectionHeaders = []
        self.fieldLabels = []
        self.footerButtons = []

        let sheetWidth: CGFloat = 668
        let sheetHeight: CGFloat = 474
        let window = FontManagerPanel(
            contentRect: NSRect(x: 0, y: 0, width: sheetWidth, height: sheetHeight),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = AppStrings.fontManagerTitle(lang)
        window.appearance = AppThemeMode.current.nsAppearance
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.onCancel = { [weak self] in self?.cancelAction() }
        window.onConfirm = { [weak self] in self?.applyAction() }
        self.panel = window

        let root = NSView(frame: NSRect(x: 0, y: 0, width: sheetWidth, height: sheetHeight))
        root.wantsLayer = true
        root.layer?.backgroundColor = palette.windowBg.cgColor
        window.contentView = root

        // Left Sidebar
        let sidebar = NSView()
        sidebar.wantsLayer = true
        sidebar.layer?.backgroundColor = palette.surfaceBg.cgColor
        sidebar.layer?.cornerRadius = StudioBrand.radiusCard
        sidebar.layer?.borderWidth = 1
        sidebar.layer?.borderColor = palette.borderColor.cgColor
        sidebar.translatesAutoresizingMaskIntoConstraints = false
        self.sidebarView = sidebar

        let sidebarStack = NSStackView()
        sidebarStack.orientation = .vertical
        sidebarStack.alignment = .leading
        sidebarStack.spacing = 2
        sidebarStack.translatesAutoresizingMaskIntoConstraints = false
        sidebar.addSubview(sidebarStack)

        let featuresHeader = makeSectionHeader(AppStrings.fontManagerFeaturesHeader(lang))
        sectionHeaders.append(featuresHeader)
        sidebarStack.addArrangedSubview(featuresHeader)
        for target in TypographyTarget.featureTargets {
            let row = TargetRowButton(target: target, title: AppStrings.fontManagerTargetName(target, lang, layoutMode: layoutMode), palette: palette)
            row.onSelect = { [weak self] t in self?.selectTarget(t) }
            rowButtons[target] = row
            sidebarStack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: sidebarStack.widthAnchor).isActive = true
        }

        let spacer = NSView()
        spacer.translatesAutoresizingMaskIntoConstraints = false
        spacer.heightAnchor.constraint(equalToConstant: 8).isActive = true
        sidebarStack.addArrangedSubview(spacer)

        let elementsHeader = makeSectionHeader(AppStrings.fontManagerElementsHeader(lang))
        sectionHeaders.append(elementsHeader)
        sidebarStack.addArrangedSubview(elementsHeader)
        for target in TypographyTarget.elementTargets {
            let row = TargetRowButton(target: target, title: AppStrings.fontManagerTargetName(target, lang, layoutMode: layoutMode), palette: palette)
            row.onSelect = { [weak self] t in self?.selectTarget(t) }
            rowButtons[target] = row
            sidebarStack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: sidebarStack.widthAnchor).isActive = true
        }

        // Right Control Area
        let detailArea = NSView()
        detailArea.translatesAutoresizingMaskIntoConstraints = false

        targetTitleLabel.font = .systemFont(ofSize: 16, weight: .semibold)
        targetTitleLabel.textColor = palette.primaryText
        targetTitleLabel.translatesAutoresizingMaskIntoConstraints = false

        targetHintLabel.font = .systemFont(ofSize: 11.5, weight: .regular)
        targetHintLabel.textColor = palette.secondaryText
        targetHintLabel.maximumNumberOfLines = 2
        targetHintLabel.translatesAutoresizingMaskIntoConstraints = false

        let fontLabel = makeFieldLabel(AppStrings.fontLabel(lang))
        populateFontPopup()
        fontPopup.target = self
        fontPopup.action = #selector(controlChanged)
        fontPopup.translatesAutoresizingMaskIntoConstraints = false

        let sizeLabel = makeFieldLabel(AppStrings.fontSizeLabel(lang))
        populateSizePopup()
        sizePopup.target = self
        sizePopup.action = #selector(controlChanged)
        sizePopup.translatesAutoresizingMaskIntoConstraints = false

        let styleLabel = makeFieldLabel(AppStrings.fontStyleLabel(lang))
        boldCheck.title = AppStrings.styleBold(lang)
        italicCheck.title = AppStrings.styleItalic(lang)
        underlineCheck.title = AppStrings.styleUnderline(lang)
        for check in [boldCheck, italicCheck, underlineCheck] {
            check.target = self
            check.action = #selector(controlChanged)
            check.font = .systemFont(ofSize: 12.5)
            check.translatesAutoresizingMaskIntoConstraints = false
        }
        let styleRow = NSStackView(views: [boldCheck, italicCheck, underlineCheck])
        styleRow.orientation = .horizontal
        styleRow.spacing = 16
        styleRow.translatesAutoresizingMaskIntoConstraints = false

        let capsLabel = makeFieldLabel(AppStrings.capitalizationLabel(lang))
        capsControl.setLabel(AppStrings.capNormal(lang), forSegment: 0)
        capsControl.setLabel(AppStrings.capAllCaps(lang), forSegment: 1)
        capsControl.segmentDistribution = .fillEqually
        capsControl.target = self
        capsControl.action = #selector(controlChanged)
        capsControl.translatesAutoresizingMaskIntoConstraints = false

        fieldLabels = [fontLabel, sizeLabel, styleLabel, capsLabel]

        // Bottom Live Preview Box (matches active independent Paper theme for crisp contrast)
        let previewCard = NSView()
        previewCard.wantsLayer = true
        previewCard.layer?.backgroundColor = StudioBrand.paperBackground(warmPaper: warmPaper).cgColor
        previewCard.layer?.cornerRadius = StudioBrand.radiusCard
        previewCard.layer?.borderWidth = 1
        previewCard.layer?.borderColor = palette.borderColor.cgColor
        previewCard.translatesAutoresizingMaskIntoConstraints = false
        self.previewCardView = previewCard

        let previewCaption = NSTextField(labelWithString: AppStrings.previewLabel(lang))
        previewCaption.font = .systemFont(ofSize: 10, weight: .semibold)
        previewCaption.textColor = StudioSheetPalette.forPaper(warm: warmPaper).secondaryText
        previewCaption.translatesAutoresizingMaskIntoConstraints = false
        self.previewCaptionLabel = previewCaption

        previewTextField.textColor = StudioBrand.paperInk(warmPaper: warmPaper)
        previewTextField.maximumNumberOfLines = 3
        previewTextField.lineBreakMode = .byWordWrapping
        previewTextField.translatesAutoresizingMaskIntoConstraints = false

        previewCard.addSubview(previewCaption)
        previewCard.addSubview(previewTextField)

        for v in [targetTitleLabel, targetHintLabel, fontLabel, fontPopup, sizeLabel, sizePopup,
                  styleLabel, styleRow, capsLabel, capsControl, previewCard] {
            detailArea.addSubview(v)
        }

        // Footer Bar
        let footerDivider = StudioBrand.makeDivider(color: palette.borderColor)
        self.footerDividerView = footerDivider

        let resetButton = StudioPillButton(
            title: AppStrings.resetToA4Standard(lang),
            style: .subtle,
            palette: palette,
            height: 30,
            horizontalPadding: 14,
            centered: true
        )
        resetButton.onClick = { [weak self] in self?.resetToStandard() }

        let cancelButton = StudioPillButton(
            title: AppStrings.cancelButton(lang),
            style: .subtle,
            palette: palette,
            height: 30,
            horizontalPadding: 14,
            centered: true
        )
        cancelButton.onClick = { [weak self] in self?.cancelAction() }

        let applyButton = StudioPillButton(
            title: AppStrings.applyButton(lang),
            style: .primary,
            palette: palette,
            height: 30,
            horizontalPadding: 16,
            centered: true
        )
        applyButton.onClick = { [weak self] in self?.applyAction() }
        footerButtons = [resetButton, cancelButton, applyButton]

        for v in [sidebar, detailArea, footerDivider, resetButton, cancelButton, applyButton] {
            root.addSubview(v)
        }

        NSLayoutConstraint.activate([
            sidebar.topAnchor.constraint(equalTo: root.topAnchor, constant: 18),
            sidebar.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 18),
            sidebar.widthAnchor.constraint(equalToConstant: 206),
            sidebar.bottomAnchor.constraint(equalTo: footerDivider.topAnchor, constant: -16),

            sidebarStack.topAnchor.constraint(equalTo: sidebar.topAnchor, constant: 10),
            sidebarStack.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor, constant: 8),
            sidebarStack.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor, constant: -8),

            detailArea.topAnchor.constraint(equalTo: root.topAnchor, constant: 18),
            detailArea.leadingAnchor.constraint(equalTo: sidebar.trailingAnchor, constant: 20),
            detailArea.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),
            detailArea.bottomAnchor.constraint(equalTo: footerDivider.topAnchor, constant: -16),

            targetTitleLabel.topAnchor.constraint(equalTo: detailArea.topAnchor, constant: 2),
            targetTitleLabel.leadingAnchor.constraint(equalTo: detailArea.leadingAnchor),
            targetTitleLabel.trailingAnchor.constraint(equalTo: detailArea.trailingAnchor),

            targetHintLabel.topAnchor.constraint(equalTo: targetTitleLabel.bottomAnchor, constant: 4),
            targetHintLabel.leadingAnchor.constraint(equalTo: detailArea.leadingAnchor),
            targetHintLabel.trailingAnchor.constraint(equalTo: detailArea.trailingAnchor),

            fontLabel.topAnchor.constraint(equalTo: targetHintLabel.bottomAnchor, constant: 18),
            fontLabel.leadingAnchor.constraint(equalTo: detailArea.leadingAnchor),
            fontLabel.widthAnchor.constraint(equalToConstant: 96),

            fontPopup.centerYAnchor.constraint(equalTo: fontLabel.centerYAnchor),
            fontPopup.leadingAnchor.constraint(equalTo: fontLabel.trailingAnchor, constant: 10),
            fontPopup.trailingAnchor.constraint(equalTo: detailArea.trailingAnchor),

            sizeLabel.topAnchor.constraint(equalTo: fontLabel.bottomAnchor, constant: 18),
            sizeLabel.leadingAnchor.constraint(equalTo: detailArea.leadingAnchor),
            sizeLabel.widthAnchor.constraint(equalToConstant: 96),

            sizePopup.centerYAnchor.constraint(equalTo: sizeLabel.centerYAnchor),
            sizePopup.leadingAnchor.constraint(equalTo: sizeLabel.trailingAnchor, constant: 10),
            sizePopup.widthAnchor.constraint(equalToConstant: 112),

            styleLabel.topAnchor.constraint(equalTo: sizeLabel.bottomAnchor, constant: 18),
            styleLabel.leadingAnchor.constraint(equalTo: detailArea.leadingAnchor),
            styleLabel.widthAnchor.constraint(equalToConstant: 96),

            styleRow.centerYAnchor.constraint(equalTo: styleLabel.centerYAnchor),
            styleRow.leadingAnchor.constraint(equalTo: styleLabel.trailingAnchor, constant: 10),

            capsLabel.topAnchor.constraint(equalTo: styleLabel.bottomAnchor, constant: 18),
            capsLabel.leadingAnchor.constraint(equalTo: detailArea.leadingAnchor),
            capsLabel.widthAnchor.constraint(equalToConstant: 96),

            capsControl.centerYAnchor.constraint(equalTo: capsLabel.centerYAnchor),
            capsControl.leadingAnchor.constraint(equalTo: capsLabel.trailingAnchor, constant: 10),
            capsControl.widthAnchor.constraint(equalToConstant: 210),

            previewCard.leadingAnchor.constraint(equalTo: detailArea.leadingAnchor),
            previewCard.trailingAnchor.constraint(equalTo: detailArea.trailingAnchor),
            previewCard.bottomAnchor.constraint(equalTo: detailArea.bottomAnchor),
            previewCard.heightAnchor.constraint(equalToConstant: 112),

            previewCaption.topAnchor.constraint(equalTo: previewCard.topAnchor, constant: 10),
            previewCaption.leadingAnchor.constraint(equalTo: previewCard.leadingAnchor, constant: 14),

            previewTextField.topAnchor.constraint(equalTo: previewCaption.bottomAnchor, constant: 10),
            previewTextField.leadingAnchor.constraint(equalTo: previewCard.leadingAnchor, constant: 14),
            previewTextField.trailingAnchor.constraint(equalTo: previewCard.trailingAnchor, constant: -14),
            previewTextField.bottomAnchor.constraint(lessThanOrEqualTo: previewCard.bottomAnchor, constant: -10),

            footerDivider.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            footerDivider.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            footerDivider.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -54),

            resetButton.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 18),
            resetButton.centerYAnchor.constraint(equalTo: root.bottomAnchor, constant: -27),

            applyButton.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -18),
            applyButton.centerYAnchor.constraint(equalTo: root.bottomAnchor, constant: -27),

            cancelButton.trailingAnchor.constraint(equalTo: applyButton.leadingAnchor, constant: -10),
            cancelButton.centerYAnchor.constraint(equalTo: root.bottomAnchor, constant: -27)
        ])

        NotificationCenter.default.addObserver(self, selector: #selector(handleThemeChanged), name: .studioThemeDidChange, object: nil)
        selectTarget(.general)
        parent.beginSheet(window) { _ in }
    }

    @objc private func handleThemeChanged() {
        applyAppTheme()
    }

    func applyAppTheme() {
        guard let panel else { return }
        palette = .current
        panel.appearance = AppThemeMode.current.nsAppearance
        panel.contentView?.layer?.backgroundColor = palette.windowBg.cgColor
        sidebarView?.layer?.backgroundColor = palette.surfaceBg.cgColor
        sidebarView?.layer?.borderColor = palette.borderColor.cgColor
        for header in sectionHeaders { header.textColor = palette.secondaryText }
        for label in fieldLabels { label.textColor = palette.secondaryText }
        targetTitleLabel.textColor = palette.primaryText
        targetHintLabel.textColor = palette.secondaryText
        for row in rowButtons.values { row.palette = palette }
        previewCardView?.layer?.borderColor = palette.borderColor.cgColor
        footerDividerView?.layer?.backgroundColor = palette.borderColor.cgColor
        for btn in footerButtons { btn.palette = palette }
    }

    func applyPaperMode(warm: Bool) {
        self.warmPaper = warm
        previewCardView?.layer?.backgroundColor = StudioBrand.paperBackground(warmPaper: warm).cgColor
        previewCaptionLabel?.textColor = StudioSheetPalette.forPaper(warm: warm).secondaryText
        updatePreview(profile.resolved(for: selectedTarget))
    }

    private func makeSectionHeader(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 10, weight: .semibold)
        label.textColor = palette.mutedText
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }

    private func makeFieldLabel(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 12, weight: .medium)
        label.textColor = palette.secondaryText
        label.alignment = .right
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }

    private func populateFontPopup() {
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

    private func populateSizePopup() {
        sizePopup.removeAllItems()
        let sizes: [CGFloat] = [9, 10, 10.5, 11, 11.5, 12, 12.5, 13, 14, 15, 16, 17, 18]
        for pt in sizes {
            let label = abs(pt - pt.rounded()) < 0.05 ? "\(Int(pt.rounded())) pt" : String(format: "%.1f pt", Double(pt))
            let item = NSMenuItem(title: label, action: nil, keyEquivalent: "")
            item.tag = Int((pt * 10).rounded())
            sizePopup.menu?.addItem(item)
        }
    }

    private func selectTarget(_ target: TypographyTarget) {
        selectedTarget = target
        for (key, row) in rowButtons {
            row.isSelected = (key == target)
            row.hasOverride = profile.hasCustomOverride(for: key)
        }
        targetTitleLabel.stringValue = AppStrings.fontManagerTargetName(target, lang, layoutMode: layoutMode)
        targetHintLabel.stringValue = AppStrings.fontManagerTargetHint(target, lang)
        syncControlsFromProfile()
    }

    private func syncControlsFromProfile() {
        isSyncingControls = true
        defer { isSyncingControls = false }

        let style = profile.resolved(for: selectedTarget)
        if let item = fontPopup.menu?.items.first(where: { ($0.representedObject as? String) == style.fontFamily }) {
            fontPopup.select(item)
        } else if let firstEnabled = fontPopup.menu?.items.first(where: { $0.isEnabled && !$0.isSeparatorItem }) {
            fontPopup.select(firstEnabled)
        }

        let sizeTag = Int((TypographyProfile.clampSize(style.fontSize) * 10).rounded())
        if !sizePopup.selectItem(withTag: sizeTag) {
            sizePopup.selectItem(withTag: Int((style.fontSize.rounded()) * 10))
        }

        boldCheck.state = style.isBold ? .on : .off
        italicCheck.state = style.isItalic ? .on : .off
        underlineCheck.state = style.isUnderline ? .on : .off
        capsControl.selectedSegment = style.capitalization == .allCaps ? 1 : 0

        updatePreview(style)
        for (key, row) in rowButtons {
            row.hasOverride = profile.hasCustomOverride(for: key)
        }
    }

    private func updatePreview(_ style: ResolvedTypographyStyle) {
        let raw = AppStrings.fontPreviewSample(for: selectedTarget, lang, layoutMode: layoutMode)
        let formatted = style.formatText(raw)
        var attrs: [NSAttributedString.Key: Any] = [
            .font: style.nsFont,
            .foregroundColor: StudioBrand.paperInk(warmPaper: warmPaper)
        ]
        if style.isUnderline {
            attrs[.underlineStyle] = NSUnderlineStyle.single.rawValue
        }
        previewTextField.attributedStringValue = NSAttributedString(string: formatted, attributes: attrs)
    }

    @objc private func controlChanged() {
        guard !isSyncingControls else { return }
        let family = (fontPopup.selectedItem?.representedObject as? String) ?? TypographyFontCatalog.defaultFontFamily
        let size = sizePopup.selectedTag() > 0 ? CGFloat(sizePopup.selectedTag()) / 10.0 : 12.0
        let cap: TypographyCapitalization = capsControl.selectedSegment == 1 ? .allCaps : .normal
        let updated = ResolvedTypographyStyle(
            fontFamily: family,
            fontSize: size,
            isBold: boldCheck.state == .on,
            isItalic: italicCheck.state == .on,
            isUnderline: underlineCheck.state == .on,
            capitalization: cap
        )
        profile.update(selectedTarget, style: updated)
        syncControlsFromProfile()
    }

    @objc private func resetToStandard() {
        profile = defaultProfile
        syncControlsFromProfile()
    }

    private func dismiss(apply: Bool) {
        NotificationCenter.default.removeObserver(self)
        guard let panel else { return }
        self.panel = nil
        panel.delegate = nil
        parentWindow?.endSheet(panel)
        let applyCallback = completion
        let onDismiss = dismissHandler
        completion = nil
        dismissHandler = nil
        if apply {
            applyCallback?(profile)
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
