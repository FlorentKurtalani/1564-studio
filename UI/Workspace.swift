import AppKit
import PDFKit
import UniformTypeIdentifiers

extension NSColor {
    convenience init(rgb value: Int) {
        self.init(srgbRed: CGFloat(value >> 16) / 255,
                  green: CGFloat(value >> 8 & 255) / 255,
                  blue: CGFloat(value & 255) / 255, alpha: 1)
    }
}

@MainActor
private final class DeskView: NSView {
    override var isFlipped: Bool { true }
    let editor: ScreenplayTextView
    private let paperBackdrop = NSView()

    init(_ editor: ScreenplayTextView) {
        self.editor = editor
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay

        paperBackdrop.wantsLayer = true
        paperBackdrop.layerContentsRedrawPolicy = .onSetNeedsDisplay
        paperBackdrop.layer?.cornerRadius = 2
        paperBackdrop.layer?.borderWidth = 1
        addSubview(paperBackdrop)
        addSubview(editor)
    }
    required init?(coder: NSCoder) { fatalError() }

    func applyTheme(appMode: AppThemeMode, warmPaper: Bool) {
        let palette = StudioSheetPalette.forTheme(appMode)
        let backdropStyle = StudioBrand.paperBackdropStyle(appMode: appMode, warmPaper: warmPaper)
        layer?.backgroundColor = palette.windowBg.cgColor
        paperBackdrop.layer?.backgroundColor = StudioBrand.paperBackground(warmPaper: warmPaper).cgColor
        paperBackdrop.layer?.borderColor = backdropStyle.borderColor.cgColor
        paperBackdrop.layer?.shadowColor = backdropStyle.shadowColor.cgColor
        paperBackdrop.layer?.shadowOpacity = backdropStyle.shadowOpacity
        paperBackdrop.layer?.shadowRadius = backdropStyle.shadowRadius
        paperBackdrop.layer?.shadowOffset = backdropStyle.shadowOffset
        updateBackdropShadowPath()
    }

    private func updateBackdropShadowPath() {
        let bounds = paperBackdrop.bounds
        guard bounds.width > 0 && bounds.height > 0 else { return }
        paperBackdrop.layer?.shadowPath = CGPath(roundedRect: bounds, cornerWidth: 2, cornerHeight: 2, transform: nil)
    }

    func fit(in viewport: NSSize) {
        let height = max(A4Geometry.height, editor.frame.height)
        let width = max(A4Geometry.width + 32, viewport.width)
        let newSize = NSSize(width: width, height: max(viewport.height, height + 48))
        if frame.size != newSize { setFrameSize(newSize) }
        let newOrigin = NSPoint(x: (width - A4Geometry.width) / 2, y: 24)
        if editor.frame.origin != newOrigin { editor.setFrameOrigin(newOrigin) }
        if paperBackdrop.frame != editor.frame {
            paperBackdrop.frame = editor.frame
            updateBackdropShadowPath()
        }
    }
}

@MainActor
private final class TopBarIconButton: NSButton {
    private var hovered = false
    private var keyboardFocused = false
    private var tracking: NSTrackingArea?

    var isActive = false {
        didSet {
            if isActive != oldValue { updateAppearance() }
        }
    }

    init(symbolName: String, target: AnyObject?, action: Selector?) {
        super.init(frame: NSRect(x: 0, y: 0, width: 28, height: 28))
        self.target = target
        self.action = action
        title = ""
        isBordered = false
        bezelStyle = .regularSquare
        imagePosition = .imageOnly
        focusRingType = .none
        setButtonType(.momentaryChange)
        setSymbol(symbolName)
        wantsLayer = true
        layer?.cornerRadius = 6
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.clear.cgColor
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 28),
            heightAnchor.constraint(equalToConstant: 28)
        ])
        updateAppearance()
    }

    required init?(coder: NSCoder) { fatalError() }

    func setSymbol(_ symbolName: String) {
        let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
        image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?.withSymbolConfiguration(config)
    }

    func refreshTheme() {
        updateAppearance()
    }

    override func becomeFirstResponder() -> Bool {
        guard isEnabled, super.becomeFirstResponder() else { return false }
        keyboardFocused = true
        updateAppearance()
        return true
    }

    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        if ok {
            keyboardFocused = false
            updateAppearance()
        }
        return ok
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        hovered = true
        updateAppearance()
    }

    override func mouseExited(with event: NSEvent) {
        hovered = false
        updateAppearance()
    }

    private func updateAppearance() {
        let palette = StudioSheetPalette.current
        let highlighted = hovered || isActive || keyboardFocused
        contentTintColor = highlighted ? palette.primaryText : palette.secondaryText
        if hovered {
            layer?.backgroundColor = palette.subtleHover.cgColor
        } else if isActive {
            layer?.backgroundColor = palette.subtleHover.withAlphaComponent(palette.isLight ? 0.045 : 0.06).cgColor
        } else {
            layer?.backgroundColor = NSColor.clear.cgColor
        }
        layer?.borderColor = (keyboardFocused && isEnabled ? palette.accent : NSColor.clear).cgColor
    }
}

@MainActor
final class DocumentTitleButton: NSControl {
    static let menuPopUpAnchor = NSPoint(x: 0, y: -4)

    var menuBuilder: (() -> NSMenu)?
    var title: String = "" {
        didSet {
            if title != oldValue {
                label.stringValue = title
                setAccessibilityLabel(title)
            }
        }
    }

    override var acceptsFirstResponder: Bool { true }

    private let label = NSTextField(labelWithString: "")
    private let chevron = NSImageView()
    private var hovered = false
    private var keyboardFocused = false
    private var tracking: NSTrackingArea?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        focusRingType = .none
        layer?.cornerRadius = 6
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.clear.cgColor
        translatesAutoresizingMaskIntoConstraints = false

        label.font = .systemFont(ofSize: 13.5, weight: .medium)
        label.lineBreakMode = .byTruncatingTail
        label.isEditable = false
        label.isSelectable = false
        label.refusesFirstResponder = true
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        label.translatesAutoresizingMaskIntoConstraints = false

        let chevronConfig = NSImage.SymbolConfiguration(pointSize: 9, weight: .semibold)
        chevron.image = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: nil)?.withSymbolConfiguration(chevronConfig)
        chevron.translatesAutoresizingMaskIntoConstraints = false

        addSubview(label)
        addSubview(chevron)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 28),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            chevron.leadingAnchor.constraint(equalTo: label.trailingAnchor, constant: 5),
            chevron.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            chevron.centerYAnchor.constraint(equalTo: centerYAnchor, constant: 0.5),
            chevron.widthAnchor.constraint(equalToConstant: 10),
            chevron.heightAnchor.constraint(equalToConstant: 10)
        ])

        setAccessibilityRole(.button)
        setAccessibilityLabel(title)
        updateAppearance()
    }

    required init?(coder: NSCoder) { fatalError() }

    func refreshTheme() {
        updateAppearance()
    }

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
        updateAppearance()
        return true
    }

    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        if ok {
            keyboardFocused = false
            updateAppearance()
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
        guard let menu = menuBuilder?() else { return }
        menu.popUp(positioning: nil, at: Self.menuPopUpAnchor, in: self)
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
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        hovered = true
        updateAppearance()
    }

    override func mouseExited(with event: NSEvent) {
        hovered = false
        updateAppearance()
    }

    override func mouseDown(with event: NSEvent) {
        performClick(self)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        menuBuilder?()
    }

    private func updateAppearance() {
        let palette = StudioSheetPalette.current
        label.textColor = palette.primaryText
        layer?.backgroundColor = (hovered || keyboardFocused) ? palette.subtleHover.cgColor : NSColor.clear.cgColor
        chevron.contentTintColor = (hovered || keyboardFocused) ? palette.primaryText : palette.secondaryText
        layer?.borderColor = (keyboardFocused ? palette.accent : NSColor.clear).cgColor
    }
}

@MainActor
private final class ActiveElementPopUp: NSPopUpButton {
    private var hovered = false
    private var tracking: NSTrackingArea?

    override init(frame buttonFrame: NSRect, pullsDown flag: Bool) {
        super.init(frame: buttonFrame, pullsDown: flag)
        isBordered = false
        font = .systemFont(ofSize: 12, weight: .medium)
        wantsLayer = true
        layer?.cornerRadius = 6
        layer?.borderWidth = 1
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 26)
        ])
        updateAppearance()
    }

    required init?(coder: NSCoder) { fatalError() }

    func refreshTheme() {
        updateAppearance()
    }

    override var intrinsicContentSize: NSSize {
        var size = super.intrinsicContentSize
        size.width += 14
        return size
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        hovered = true
        updateAppearance()
    }

    override func mouseExited(with event: NSEvent) {
        hovered = false
        updateAppearance()
    }

    private func updateAppearance() {
        let palette = StudioSheetPalette.current
        layer?.backgroundColor = hovered
            ? palette.cardHoverBg.cgColor
            : palette.pillSecondaryBg.cgColor
        layer?.borderColor = palette.borderColor.cgColor
        contentTintColor = hovered ? palette.primaryText : palette.pillSecondaryText
    }
}

@MainActor
private final class CustomizePopoverController: NSViewController, NSTextFieldDelegate {
    var onLanguageChange: ((AppLanguage) -> Void)?
    var onThemeChange: ((AppThemeMode) -> Void)?
    var onPaperChange: ((Bool) -> Void)?
    var onZoomChange: ((CGFloat) -> Void)?
    var onResetZoom: (() -> Void)?
    var onSceneNumberingChange: ((SceneNumberingConfig) -> Void)?
    var onRollingBackupToggle: ((Bool) -> Void)?
    var onOpenFontManager: (() -> Void)?
    var onOpenSmartTypeManager: (() -> Void)?

    private var sceneNumbering: SceneNumberingConfig = .default
    private var dividers: [NSView] = []

    private let languageTitle = NSTextField(labelWithString: "")
    private let languageControl = NSSegmentedControl(labels: ["SQ", "EN"], trackingMode: .selectOne, target: nil, action: nil)
    private let themeTitle = NSTextField(labelWithString: "")
    private let themeControl = NSSegmentedControl(labels: ["", ""], trackingMode: .selectOne, target: nil, action: nil)
    private let paperTitle = NSTextField(labelWithString: "")
    private let paperControl = NSSegmentedControl(labels: ["", ""], trackingMode: .selectOne, target: nil, action: nil)
    private let zoomTitle = NSTextField(labelWithString: "")
    private let zoomField = StudioTextField(palette: .current, fontSize: 11.5, horizontalInset: 6, monospaced: true, alignment: .right)
    private lazy var resetButton = StudioPillButton(
        title: "100%", style: .subtle, palette: .current, height: 22,
        horizontalPadding: 7, cornerRadius: 5, fontSize: 10.5, centered: true
    )
    private let zoomSlider = NSSlider(value: 100, minValue: 10, maxValue: 200, target: nil, action: nil)

    private let sceneNumbersTitle = NSTextField(labelWithString: "")
    private let sceneNumbersControl = NSSegmentedControl(labels: ["", "", ""], trackingMode: .selectOne, target: nil, action: nil)
    private let sceneStartLabel = NSTextField(labelWithString: "")
    private let sceneStartField = StudioTextField(palette: .current, fontSize: 11.5, horizontalInset: 6, monospaced: true, alignment: .right)

    private let backupTitle = NSTextField(labelWithString: "")
    private let backupSubtitle = NSTextField(labelWithString: "")
    private let backupSwitch = NSSwitch()

    private lazy var fontsButton = StudioPillButton(
        title: "", symbolName: "textformat", style: .subtle, palette: .current,
        height: 30, horizontalPadding: 12, iconGap: 8, cornerRadius: 7,
        fontSize: 12, symbolPointSize: 11.5, expandsContent: true
    )
    private lazy var smartTypeButton = StudioPillButton(
        title: "", symbolName: "sparkles", style: .subtle, palette: .current,
        height: 30, horizontalPadding: 12, iconGap: 8, cornerRadius: 7,
        fontSize: 12, symbolPointSize: 11.5, expandsContent: true
    )

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 272, height: 520))
        root.wantsLayer = true
        dividers = []

        for label in [languageTitle, themeTitle, paperTitle, zoomTitle, sceneNumbersTitle] {
            label.font = .systemFont(ofSize: 11, weight: .medium)
        }

        languageControl.target = self
        languageControl.action = #selector(languageChanged)
        languageControl.segmentDistribution = .fillEqually

        let iconConfig = NSImage.SymbolConfiguration(pointSize: 11, weight: .medium)
        themeControl.setImage(NSImage(systemSymbolName: "moon.fill", accessibilityDescription: nil)?.withSymbolConfiguration(iconConfig), forSegment: 0)
        themeControl.setImage(NSImage(systemSymbolName: "sun.max.fill", accessibilityDescription: nil)?.withSymbolConfiguration(iconConfig), forSegment: 1)
        themeControl.target = self
        themeControl.action = #selector(themeChanged)
        themeControl.segmentDistribution = .fillEqually

        paperControl.setImage(NSImage(systemSymbolName: "doc.fill", accessibilityDescription: nil)?.withSymbolConfiguration(iconConfig), forSegment: 0)
        paperControl.setImage(NSImage(systemSymbolName: "doc", accessibilityDescription: nil)?.withSymbolConfiguration(iconConfig), forSegment: 1)
        paperControl.target = self
        paperControl.action = #selector(paperChanged)
        paperControl.segmentDistribution = .fillEqually

        zoomField.delegate = self
        zoomField.target = self
        zoomField.action = #selector(zoomFieldCommitted)
        zoomField.stringValue = "100%"

        resetButton.onClick = { [weak self] in self?.resetClicked() }

        zoomSlider.target = self
        zoomSlider.action = #selector(sliderChanged)
        zoomSlider.isContinuous = true

        sceneNumbersControl.target = self
        sceneNumbersControl.action = #selector(sceneNumbersModeChanged)
        sceneNumbersControl.segmentDistribution = .fillEqually

        sceneStartLabel.font = .systemFont(ofSize: 11, weight: .regular)
        sceneStartField.delegate = self
        sceneStartField.target = self
        sceneStartField.action = #selector(sceneStartCommitted)
        sceneStartField.stringValue = "1"

        let sceneStartRow = NSStackView(views: [sceneStartLabel, NSView(), sceneStartField])
        sceneStartRow.orientation = .horizontal
        sceneStartRow.alignment = .centerY
        sceneStartRow.spacing = 6

        let sceneNumbersSection = NSStackView(views: [sceneNumbersTitle, sceneNumbersControl, sceneStartRow])
        sceneNumbersSection.orientation = .vertical
        sceneNumbersSection.alignment = .leading
        sceneNumbersSection.spacing = 6

        backupTitle.font = .systemFont(ofSize: 11.5, weight: .medium)
        backupSubtitle.font = .systemFont(ofSize: 10, weight: .regular)
        backupSubtitle.lineBreakMode = .byWordWrapping
        backupSubtitle.maximumNumberOfLines = 2
        backupSubtitle.preferredMaxLayoutWidth = 196
        backupSwitch.controlSize = .small
        backupSwitch.target = self
        backupSwitch.action = #selector(rollingBackupChanged)
        let backupTextStack = NSStackView(views: [backupTitle, backupSubtitle])
        backupTextStack.orientation = .vertical
        backupTextStack.alignment = .leading
        backupTextStack.spacing = 2
        let backupRow = NSStackView(views: [backupTextStack, NSView(), backupSwitch])
        backupRow.orientation = .horizontal
        backupRow.alignment = .centerY
        backupRow.spacing = 6

        fontsButton.onClick = { [weak self] in self?.fontsClicked() }
        smartTypeButton.onClick = { [weak self] in self?.smartTypeClicked() }

        let managerButtons = NSStackView(views: [fontsButton, smartTypeButton])
        managerButtons.orientation = .vertical
        managerButtons.alignment = .leading
        managerButtons.spacing = 6

        let zoomHeader = NSStackView(views: [zoomTitle, NSView(), zoomField, resetButton])
        zoomHeader.orientation = .horizontal
        zoomHeader.alignment = .centerY
        zoomHeader.spacing = 6

        let stack = NSStackView(views: [
            makeSection(languageTitle, languageControl),
            makeDivider(),
            makeSection(themeTitle, themeControl),
            makeDivider(),
            makeSection(paperTitle, paperControl),
            makeDivider(),
            makeZoomSection(zoomHeader, zoomSlider),
            makeDivider(),
            sceneNumbersSection,
            makeDivider(),
            backupRow,
            makeDivider(),
            managerButtons
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: root.topAnchor, constant: 14),
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: root.bottomAnchor, constant: -14),
            languageControl.widthAnchor.constraint(equalTo: stack.widthAnchor),
            themeControl.widthAnchor.constraint(equalTo: stack.widthAnchor),
            paperControl.widthAnchor.constraint(equalTo: stack.widthAnchor),
            zoomHeader.widthAnchor.constraint(equalTo: stack.widthAnchor),
            zoomSlider.widthAnchor.constraint(equalTo: stack.widthAnchor),
            zoomField.widthAnchor.constraint(equalToConstant: 52),
            zoomField.heightAnchor.constraint(equalToConstant: 22),
            resetButton.widthAnchor.constraint(equalToConstant: 46),
            sceneNumbersControl.widthAnchor.constraint(equalTo: stack.widthAnchor),
            sceneStartRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
            sceneStartField.widthAnchor.constraint(equalToConstant: 52),
            sceneStartField.heightAnchor.constraint(equalToConstant: 22),
            backupRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
            managerButtons.widthAnchor.constraint(equalTo: stack.widthAnchor),
            fontsButton.widthAnchor.constraint(equalTo: stack.widthAnchor),
            smartTypeButton.widthAnchor.constraint(equalTo: stack.widthAnchor)
        ])

        view = root
        applyAppTheme()
        refreshLocalization()
    }

    private func makeSection(_ label: NSTextField, _ control: NSView) -> NSStackView {
        let s = NSStackView(views: [label, control])
        s.orientation = .vertical
        s.alignment = .leading
        s.spacing = 6
        return s
    }

    private func makeZoomSection(_ header: NSView, _ slider: NSSlider) -> NSStackView {
        let s = NSStackView(views: [header, slider])
        s.orientation = .vertical
        s.alignment = .leading
        s.spacing = 6
        return s
    }

    private func makeDivider() -> NSView {
        let line = StudioBrand.makeDivider()
        line.widthAnchor.constraint(equalToConstant: 244).isActive = true
        dividers.append(line)
        return line
    }

    func applyAppTheme() {
        guard isViewLoaded else { return }
        let palette = StudioSheetPalette.current
        view.layer?.backgroundColor = palette.surfaceBg.cgColor
        for label in [languageTitle, themeTitle, paperTitle, zoomTitle, sceneNumbersTitle, sceneStartLabel, backupSubtitle] {
            label.textColor = palette.secondaryText
        }
        backupTitle.textColor = palette.primaryText
        for line in dividers {
            line.layer?.backgroundColor = palette.borderColor.cgColor
        }
        zoomField.palette = palette
        sceneStartField.palette = palette
        resetButton.palette = palette
        fontsButton.palette = palette
        smartTypeButton.palette = palette
        themeControl.selectedSegment = AppThemeMode.current == .day ? 1 : 0
    }

    func sync(language: AppLanguage, themeMode: AppThemeMode, warmPaper: Bool, zoom: CGFloat, sceneNumbering: SceneNumberingConfig, rollingBackupEnabled: Bool) {
        _ = view
        languageControl.selectedSegment = language == .sq ? 0 : 1
        themeControl.selectedSegment = themeMode == .day ? 1 : 0
        paperControl.selectedSegment = warmPaper ? 1 : 0
        updateZoom(zoom)
        updateSceneNumbering(sceneNumbering)
        updateRollingBackup(enabled: rollingBackupEnabled)
        applyAppTheme()
        refreshLocalization(language)
    }

    func updateTheme(_ mode: AppThemeMode) {
        guard isViewLoaded else { return }
        themeControl.selectedSegment = mode == .day ? 1 : 0
        applyAppTheme()
    }

    func updateRollingBackup(enabled: Bool) {
        guard isViewLoaded else { return }
        backupSwitch.state = enabled ? .on : .off
    }

    func updatePaper(warm: Bool) {
        guard isViewLoaded else { return }
        paperControl.selectedSegment = warm ? 1 : 0
    }

    func updateZoom(_ level: CGFloat) {
        guard isViewLoaded else { return }
        let percent = Int((StudioZoom.clamp(level) * 100).rounded())
        zoomSlider.doubleValue = Double(percent)
        let isEditing = zoomField.currentEditor() != nil && view.window?.firstResponder === zoomField.currentEditor()
        if !isEditing {
            zoomField.stringValue = "\(percent)%"
        }
    }

    func updateSceneNumbering(_ config: SceneNumberingConfig) {
        sceneNumbering = config
        guard isViewLoaded else { return }
        switch config.mode {
        case .off: sceneNumbersControl.selectedSegment = 0
        case .left: sceneNumbersControl.selectedSegment = 1
        case .both: sceneNumbersControl.selectedSegment = 2
        }
        let isEditing = sceneStartField.currentEditor() != nil && view.window?.firstResponder === sceneStartField.currentEditor()
        if !isEditing {
            sceneStartField.stringValue = "\(config.startNumber)"
        }
        let enabled = config.mode != .off
        sceneStartField.isEnabled = enabled
        sceneStartLabel.alphaValue = enabled ? 1.0 : 0.45
        sceneStartField.alphaValue = enabled ? 1.0 : 0.45
    }

    func refreshLocalization(_ lang: AppLanguage = AppLanguage.current) {
        guard isViewLoaded else { return }
        languageControl.selectedSegment = lang == .sq ? 0 : 1
        languageTitle.stringValue = AppStrings.languageLabel(lang)
        themeTitle.stringValue = AppStrings.appearanceLabel(lang)
        themeControl.setLabel(" " + AppStrings.appearanceNightShort(lang), forSegment: 0)
        themeControl.setLabel(" " + AppStrings.appearanceDayShort(lang), forSegment: 1)
        paperTitle.stringValue = AppStrings.paperLabel(lang)
        paperControl.setLabel(" " + AppStrings.nightPaper(lang), forSegment: 0)
        paperControl.setLabel(" " + AppStrings.dayPaper(lang), forSegment: 1)
        zoomTitle.stringValue = AppStrings.zoomLabel(lang)
        resetButton.toolTip = AppStrings.resetZoomTooltip(lang)
        sceneNumbersTitle.stringValue = AppStrings.sceneNumbersLabel(lang)
        sceneNumbersControl.setLabel(AppStrings.sceneNumbersOff(lang), forSegment: 0)
        sceneNumbersControl.setLabel(AppStrings.sceneNumbersLeft(lang), forSegment: 1)
        sceneNumbersControl.setLabel(AppStrings.sceneNumbersBoth(lang), forSegment: 2)
        sceneStartLabel.stringValue = AppStrings.sceneNumbersStartLabel(lang)
        backupTitle.stringValue = AppStrings.rollingBackupLabel(lang)
        backupSubtitle.stringValue = AppStrings.rollingBackupSubtitle(lang)
        fontsButton.title = AppStrings.fontsAndElementsButton(lang)
        smartTypeButton.title = AppStrings.smartTypeManagerButton(lang)
    }

    @objc private func languageChanged() {
        let selected: AppLanguage = languageControl.selectedSegment == 0 ? .sq : .en
        onLanguageChange?(selected)
    }

    @objc private func themeChanged() {
        let mode: AppThemeMode = themeControl.selectedSegment == 1 ? .day : .night
        onThemeChange?(mode)
    }

    @objc private func paperChanged() {
        onPaperChange?(paperControl.selectedSegment == 1)
    }

    @objc private func sliderChanged() {
        let percent = zoomSlider.doubleValue.rounded()
        zoomField.stringValue = "\(Int(percent))%"
        onZoomChange?(CGFloat(percent / 100.0))
    }

    @objc private func zoomFieldCommitted() {
        let cleaned = zoomField.stringValue
            .replacingOccurrences(of: "%", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let value = Double(cleaned) {
            let clamped = StudioZoom.clamp(CGFloat(value / 100.0))
            let percent = Int((clamped * 100).rounded())
            zoomSlider.doubleValue = Double(percent)
            zoomField.stringValue = "\(percent)%"
            onZoomChange?(clamped)
        } else {
            let percent = Int(zoomSlider.doubleValue.rounded())
            zoomField.stringValue = "\(percent)%"
        }
        view.window?.makeFirstResponder(nil)
    }

    @objc private func resetClicked() {
        zoomSlider.doubleValue = 100
        zoomField.stringValue = "100%"
        onResetZoom?()
    }

    @objc private func sceneNumbersModeChanged() {
        let mode: SceneNumberingConfig.Mode
        switch sceneNumbersControl.selectedSegment {
        case 1: mode = .left
        case 2: mode = .both
        default: mode = .off
        }
        let next = SceneNumberingConfig(mode: mode, startNumber: sceneNumbering.startNumber)
        updateSceneNumbering(next)
        onSceneNumberingChange?(next)
    }

    @objc private func sceneStartCommitted() {
        let cleaned = sceneStartField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let parsed = Int(cleaned).map(SceneNumberingConfig.clampStartNumber) ?? sceneNumbering.startNumber
        let next = SceneNumberingConfig(mode: sceneNumbering.mode, startNumber: parsed)
        updateSceneNumbering(next)
        onSceneNumberingChange?(next)
        view.window?.makeFirstResponder(nil)
    }

    @objc private func rollingBackupChanged() {
        onRollingBackupToggle?(backupSwitch.state == .on)
    }

    @objc private func fontsClicked() {
        onOpenFontManager?()
    }

    @objc private func smartTypeClicked() {
        onOpenSmartTypeManager?()
    }
}

@MainActor
public final class Workspace: NSWindowController, NSWindowDelegate, NSMenuItemValidation {
    enum UnsavedChangesDecision {
        case save
        case dontSave
        case cancel
    }

    enum DirtyCloseOutcome: Equatable {
        case proceed
        case proceedDeferredDiscard
        case cancel
    }

    private enum StatusKind: Equatable {
        case saved, unsaved, saving, saveFailed, untitledRecoveryFailed, backupFailed, externalConflict, importing, imported, importedWithWarnings(Int), importFailed, exporting, exported, exportFailed, recoveryArchived(RecoveryVariantReason), templateSaved

        func text(in lang: AppLanguage) -> String {
            switch self {
            case .saved: return AppStrings.statusSaved(lang)
            case .unsaved: return AppStrings.statusUnsaved(lang)
            case .saving: return AppStrings.statusSaving(lang)
            case .saveFailed: return AppStrings.statusSaveFailed(lang)
            case .untitledRecoveryFailed: return AppStrings.statusUntitledRecoveryFailed(lang)
            case .backupFailed: return AppStrings.statusBackupFailed(lang)
            case .externalConflict: return AppStrings.statusExternalConflict(lang)
            case .importing: return AppStrings.statusImporting(lang)
            case .imported: return AppStrings.statusImported(lang)
            case .importedWithWarnings(let count): return AppStrings.statusImportedWithWarnings(count, lang)
            case .importFailed: return AppStrings.statusImportFailed(lang)
            case .exporting: return AppStrings.statusExporting(lang)
            case .exported: return AppStrings.statusExported(lang)
            case .exportFailed: return AppStrings.statusExportFailed(lang)
            case .recoveryArchived(let reason): return AppStrings.statusRecoveryVariantArchived(reason, lang)
            case .templateSaved: return AppStrings.statusTemplateSaved(lang)
            }
        }

        var color: NSColor {
            switch self {
            case .saved, .imported, .exported, .templateSaved: return StudioBrand.green
            case .unsaved: return StudioBrand.textMuted
            case .saving, .importing, .exporting: return StudioBrand.textMuted
            case .saveFailed, .untitledRecoveryFailed, .externalConflict, .importFailed, .exportFailed: return StudioBrand.pink
            case .backupFailed, .recoveryArchived, .importedWithWarnings: return StudioBrand.accent
            }
        }

        var isStickySaveErrorOrConflict: Bool {
            switch self {
            case .saveFailed, .untitledRecoveryFailed, .externalConflict:
                return true
            default:
                return false
            }
        }

        var isTransientNotification: Bool {
            switch self {
            case .importing, .imported, .importedWithWarnings, .importFailed, .exporting, .exported, .exportFailed, .templateSaved:
                return true
            default:
                return false
            }
        }
    }

    private enum ActiveNotice: Equatable {
        case recoveryVariant(url: URL, reason: RecoveryVariantReason)
        case untitledRecoveryFailed(detail: String)
        case backupFailed(RollingBackupFailure)
    }

    public private(set) var fileURL: URL?
    public private(set) var hasUnsavedChanges: Bool
    var onClose: ((Workspace) -> Void)?
    var onBecomeKey: ((Workspace) -> Void)?
    var onDuplicateRequest: ((StudioDocument, URL?) -> Void)?
    var onFileURLChange: ((Workspace, URL?, URL) -> Void)?
    var onCheckFileOwnership: ((Workspace, URL) -> Workspace?)?
    var onExternalConflict: ((Workspace, AutosaveError) -> Void)?
    var unsavedChangesPromptHandler: ((Workspace, @escaping (UnsavedChangesDecision) -> Void) -> Void)?
    var saveAsPromptHandler: ((Workspace, @escaping (URL?) -> Void) -> Void)?
    var errorPresenter: ((Error, NSWindow?) -> Void)?
    var onRevealRecoveryVariant: ((URL) -> Void)?
    private(set) var lastDestinationArchive: DestinationArchiveResult?
    private(set) var archivedRecoveryVariantURL: URL?
    private(set) var archivedRecoveryVariantReason: RecoveryVariantReason?
    private(set) var lastRollingBackupFailure: RollingBackupFailure?

    private var suggestedName: String?
    private let recentStore: RecentDocumentsStore?
    private let editor: ScreenplayTextView
    private let desk: DeskView
    private let scroll = NSScrollView()
    private var avTableEditor: AVTableEditorView?
    private let titleButton = DocumentTitleButton()
    private let elementSelector = ActiveElementPopUp(frame: .zero, pullsDown: false)
    private let status = NSTextField(labelWithString: "")
    private let pageLabel = NSTextField(labelWithString: "")
    private var pagination = PaginationCache()
    private var save: AutosaveCoordinator?
    private var rollingBackup: RollingBackupCoordinator?
    private lazy var drawer = Navigator(editor.adapter)
    private var drawerWidth: NSLayoutConstraint!
    private let findBar = FindReplaceBar()
    private var findBarHeight: NSLayoutConstraint!
    private let bar = NSView()
    private let barDivider = NSView()
    private let noticeBanner = NSView()
    private let noticeDivider = NSView()
    private let noticeIcon = NSImageView()
    private let noticeMessageLabel = NSTextField(labelWithString: "")
    private lazy var noticeActionButton = StudioPillButton(
        title: "", symbolName: nil, style: .subtle, palette: .current,
        height: 22, horizontalPadding: 10, iconGap: 0, cornerRadius: 5,
        fontSize: 11, symbolPointSize: 10, expandsContent: false
    )
    private lazy var noticeDismissButton = StudioHoverIconButton(
        symbolName: "xmark", pointSize: 10, weight: .semibold, palette: .current,
        cornerRadius: 4, target: self, action: #selector(dismissNoticeBanner)
    )
    private var noticeBannerHeight: NSLayoutConstraint!
    private var activeNotice: ActiveNotice?
    private let subbar = NSView()
    private var subbarHeight: NSLayoutConstraint!
    private let logoBadge = StudioLogoBadgeView(size: 26)
    private var navButton: TopBarIconButton!
    private var findButton: TopBarIconButton!
    private var coverButton: TopBarIconButton!
    private var importButton: TopBarIconButton!
    private var exportButton: TopBarIconButton!
    private var customizeButton: TopBarIconButton!
    private var customizePopover: NSPopover?
    private var customizeController: CustomizePopoverController?
    private var fontManagerSheet: FontManagerSheet?
    private var smartTypeManagerSheet: SmartTypeManagerSheet?
    private var formatAssistantSheet: FormatAssistantSheet?
    private var titlePageSheet: TitlePageSheet?
    private var warm = false
    private var isLiveMagnifying = false
    private var lastPage = -1
    private var lastTotalPages = -1
    private var lastElementType: ElementType?
    private var lastSceneNumbering: SceneNumberingConfig = .default
    private var statusKind: StatusKind = .saved
    private var lastTitle = ""
    private var repaginateWorkItem: DispatchWorkItem?
    private var scrollLabelWorkItem: DispatchWorkItem?

    public var isWarmPaper: Bool { warm }
    public var activeLayoutMode: LayoutMode { editor.adapter.document.layoutMode }
    var currentDocument: StudioDocument { editor.adapter.document }
    var textAdapter: TextSystemAdapter { editor.adapter }
    var textView: ScreenplayTextView { editor }
    var avTableView: AVTableEditorView? { avTableEditor }
    var isTabularAVMode: Bool { editor.adapter.document.isTabularAVMode }
    var isWorkspaceSubbarCounterHidden: Bool { subbar.isHidden && pageLabel.isHidden && pageLabel.stringValue.isEmpty }
    var findReplaceBar: FindReplaceBar { findBar }
    var formatAssistant: FormatAssistantSheet? { formatAssistantSheet }
    var recoveryJournalURL: URL? { save?.journal.url }
    public var latestRollingBackupURL: URL? { rollingBackup?.latestBackupURL() }
    var hasDirtyStateForTermination: Bool { hasUnsavedChanges || editor.hasMarkedText() }
    var navigatorView: Navigator { drawer }
    var statusTextForTesting: String { status.stringValue }
    var statusTooltipForTesting: String? { status.toolTip }
    var isNoticeBannerVisibleForTesting: Bool { !noticeBanner.isHidden }
    var noticeBannerMessageForTesting: String { noticeMessageLabel.stringValue }
    var noticeBannerActionTitleForTesting: String? { noticeActionButton.isHidden ? nil : noticeActionButton.title }

    public var displayTitle: String {
        if let fileURL {
            return fileURL.deletingPathExtension().lastPathComponent
        }
        let coverTitle = editor.adapter.document.titlePage.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !coverTitle.isEmpty {
            return coverTitle
        }
        if let suggestedName, !suggestedName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return suggestedName
        }
        return AppStrings.untitledDocument()
    }

    public convenience init(fileURL: URL, recentStore: RecentDocumentsStore? = nil) throws {
        let standardized = fileURL.standardizedFileURL
        let coordinator = AutosaveCoordinator(file: standardized)
        let document = try coordinator.reopen()
        self.init(
            document: document,
            fileURL: standardized,
            coordinator: coordinator,
            suggestedName: nil,
            hasUnsavedChanges: false,
            recentStore: recentStore
        )
    }

    convenience init(
        unsavedDocument: StudioDocument = StudioDocument(),
        suggestedName: String? = nil,
        hasUnsavedChanges: Bool = false,
        recentStore: RecentDocumentsStore? = nil,
        recoveryDirectory: URL = AutosaveCoordinator.defaultUntitledRecoveryDirectory
    ) {
        let coordinator = AutosaveCoordinator(
            untitledDocumentID: unsavedDocument.documentID,
            recoveryDirectory: recoveryDirectory
        )
        self.init(
            document: unsavedDocument,
            fileURL: nil,
            coordinator: coordinator,
            suggestedName: suggestedName,
            hasUnsavedChanges: hasUnsavedChanges,
            recentStore: recentStore
        )
    }

    private init(
        document: StudioDocument,
        fileURL: URL?,
        coordinator: AutosaveCoordinator?,
        suggestedName: String?,
        hasUnsavedChanges: Bool,
        recentStore: RecentDocumentsStore?
    ) {
        self.fileURL = fileURL
        self.save = coordinator
        self.suggestedName = suggestedName
        self.hasUnsavedChanges = hasUnsavedChanges
        self.recentStore = recentStore
        editor = ScreenplayTextView(document: document, renderImmediately: false)
        desk = DeskView(editor)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 760),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        super.init(window: window)
        window.delegate = self
        window.representedURL = fileURL
        window.minSize = NSSize(width: 780, height: 400)
        window.appearance = AppThemeMode.current.nsAppearance
        let root = window.contentView!
        bar.wantsLayer = true
        for view in [bar, scroll] { view.translatesAutoresizingMaskIntoConstraints = false; root.addSubview(view) }
        barDivider.translatesAutoresizingMaskIntoConstraints = false
        barDivider.wantsLayer = true
        bar.addSubview(barDivider)

        noticeBanner.translatesAutoresizingMaskIntoConstraints = false
        noticeBanner.wantsLayer = true
        noticeBanner.isHidden = true
        noticeDivider.translatesAutoresizingMaskIntoConstraints = false
        noticeDivider.wantsLayer = true
        noticeIcon.translatesAutoresizingMaskIntoConstraints = false
        let warningConfig = NSImage.SymbolConfiguration(pointSize: 12, weight: .semibold)
        noticeIcon.image = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(warningConfig)
        noticeMessageLabel.translatesAutoresizingMaskIntoConstraints = false
        noticeMessageLabel.font = .systemFont(ofSize: 11.5, weight: .regular)
        noticeMessageLabel.lineBreakMode = .byTruncatingTail
        noticeMessageLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        noticeActionButton.translatesAutoresizingMaskIntoConstraints = false
        noticeActionButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        noticeActionButton.onClick = { [weak self] in self?.performNoticeAction() }
        noticeDismissButton.translatesAutoresizingMaskIntoConstraints = false
        noticeBanner.addSubview(noticeIcon)
        noticeBanner.addSubview(noticeMessageLabel)
        noticeBanner.addSubview(noticeActionButton)
        noticeBanner.addSubview(noticeDismissButton)
        noticeBanner.addSubview(noticeDivider)
        root.addSubview(noticeBanner)
        noticeBannerHeight = noticeBanner.heightAnchor.constraint(equalToConstant: 0)

        subbar.translatesAutoresizingMaskIntoConstraints = false
        subbar.wantsLayer = true
        root.addSubview(subbar)
        pageLabel.translatesAutoresizingMaskIntoConstraints = false
        pageLabel.font = .monospacedDigitSystemFont(ofSize: 10, weight: .regular)
        subbar.addSubview(pageLabel)

        drawer.titleProvider = { [weak self] in self?.displayTitle ?? AppStrings.navigatorRoot() }
        drawer.hasFileURL = { [weak self] in self?.fileURL != nil }
        drawer.onShowInFinder = { [weak self] in self?.showInFinder() }
        drawer.onRenameDocument = { [weak self] in self?.renameDocument() }
        drawer.onDuplicateDocument = { [weak self] in self?.duplicateDocument() }
        drawer.onCopyPath = { [weak self] in self?.copyFilePath() }
        root.addSubview(drawer)
        drawer.translatesAutoresizingMaskIntoConstraints = false
        drawer.isHidden = true
        drawerWidth = drawer.widthAnchor.constraint(equalToConstant: 0)

        findBar.editor = editor
        findBar.translatesAutoresizingMaskIntoConstraints = false
        findBar.isHidden = true
        findBar.onClose = { [weak self] in self?.closeFindBar() }
        findBar.onHeightChange = { [weak self] height in self?.setFindBarHeight(height, animated: true) }
        root.addSubview(findBar)
        findBarHeight = findBar.heightAnchor.constraint(equalToConstant: 0)

        navButton = TopBarIconButton(symbolName: "sidebar.left", target: self, action: #selector(toggleDrawer))
        findButton = TopBarIconButton(symbolName: "magnifyingglass", target: self, action: #selector(showFind))
        coverButton = TopBarIconButton(symbolName: "doc.plaintext", target: self, action: #selector(editCover))
        importButton = TopBarIconButton(symbolName: "square.and.arrow.down", target: self, action: #selector(showImportMenu(_:)))
        exportButton = TopBarIconButton(symbolName: "square.and.arrow.up", target: self, action: #selector(showExportMenu(_:)))
        customizeButton = TopBarIconButton(symbolName: "slider.horizontal.3", target: self, action: #selector(showCustomizePopover(_:)))

        titleButton.menuBuilder = { [weak self] in self?.buildDocumentContextMenu() ?? NSMenu() }
        titleButton.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        elementSelector.target = self
        elementSelector.action = #selector(elementSelectorChanged(_:))
        elementSelector.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)

        let rightActions = NSStackView(views: [findButton, coverButton, importButton, exportButton, customizeButton])
        rightActions.orientation = .horizontal
        rightActions.alignment = .centerY
        rightActions.spacing = 4
        rightActions.setContentCompressionResistancePriority(.required, for: .horizontal)

        status.font = .systemFont(ofSize: 11.5, weight: .regular)
        status.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        if fileURL != nil, let coordinator {
            if let variant = coordinator.recoveryVariantNotice {
                archivedRecoveryVariantURL = variant.url
                archivedRecoveryVariantReason = variant.reason
                statusKind = .recoveryArchived(variant.reason)
                status.toolTip = AppStrings.recoveryVariantNoticeMessage(variant.reason, fileName: variant.url.lastPathComponent)
                activeNotice = .recoveryVariant(url: variant.url, reason: variant.reason)
            } else {
                statusKind = .saved
            }
        } else {
            statusKind = .unsaved
        }
        renderStatus()
        renderNoticeBanner()

        for view in [logoBadge, navButton!, titleButton, elementSelector, status, rightActions] {
            view.translatesAutoresizingMaskIntoConstraints = false
            bar.addSubview(view)
        }

        subbarHeight = subbar.heightAnchor.constraint(equalToConstant: 24)
        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: root.topAnchor), bar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: root.trailingAnchor), bar.heightAnchor.constraint(equalToConstant: 50),
            barDivider.leadingAnchor.constraint(equalTo: bar.leadingAnchor), barDivider.trailingAnchor.constraint(equalTo: bar.trailingAnchor),
            barDivider.bottomAnchor.constraint(equalTo: bar.bottomAnchor), barDivider.heightAnchor.constraint(equalToConstant: 1),
            noticeBanner.topAnchor.constraint(equalTo: bar.bottomAnchor), noticeBannerHeight,
            noticeBanner.leadingAnchor.constraint(equalTo: drawer.trailingAnchor), noticeBanner.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            noticeIcon.leadingAnchor.constraint(equalTo: noticeBanner.leadingAnchor, constant: 14),
            noticeIcon.centerYAnchor.constraint(equalTo: noticeBanner.centerYAnchor),
            noticeIcon.widthAnchor.constraint(equalToConstant: 14),
            noticeIcon.heightAnchor.constraint(equalToConstant: 14),
            noticeMessageLabel.leadingAnchor.constraint(equalTo: noticeIcon.trailingAnchor, constant: 8),
            noticeMessageLabel.centerYAnchor.constraint(equalTo: noticeBanner.centerYAnchor),
            noticeActionButton.leadingAnchor.constraint(greaterThanOrEqualTo: noticeMessageLabel.trailingAnchor, constant: 12),
            noticeActionButton.centerYAnchor.constraint(equalTo: noticeBanner.centerYAnchor),
            noticeDismissButton.leadingAnchor.constraint(equalTo: noticeActionButton.trailingAnchor, constant: 6),
            noticeDismissButton.trailingAnchor.constraint(equalTo: noticeBanner.trailingAnchor, constant: -12),
            noticeDismissButton.centerYAnchor.constraint(equalTo: noticeBanner.centerYAnchor),
            noticeDismissButton.widthAnchor.constraint(equalToConstant: 20),
            noticeDismissButton.heightAnchor.constraint(equalToConstant: 20),
            noticeDivider.leadingAnchor.constraint(equalTo: noticeBanner.leadingAnchor),
            noticeDivider.trailingAnchor.constraint(equalTo: noticeBanner.trailingAnchor),
            noticeDivider.bottomAnchor.constraint(equalTo: noticeBanner.bottomAnchor),
            noticeDivider.heightAnchor.constraint(equalToConstant: 1),
            subbar.topAnchor.constraint(equalTo: noticeBanner.bottomAnchor), subbarHeight,
            subbar.leadingAnchor.constraint(equalTo: drawer.trailingAnchor), subbar.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            pageLabel.trailingAnchor.constraint(equalTo: subbar.trailingAnchor, constant: -18),
            pageLabel.centerYAnchor.constraint(equalTo: subbar.centerYAnchor),
            findBar.topAnchor.constraint(equalTo: subbar.bottomAnchor),
            findBar.leadingAnchor.constraint(equalTo: drawer.trailingAnchor),
            findBar.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            findBarHeight,
            scroll.topAnchor.constraint(equalTo: findBar.bottomAnchor), scroll.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            drawerWidth, drawer.topAnchor.constraint(equalTo: bar.bottomAnchor), drawer.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            drawer.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scroll.leadingAnchor.constraint(equalTo: drawer.trailingAnchor), scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor),

            // Left cluster: Adaptive Shakespeare emblem · Navigator toggle · Document Title
            logoBadge.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 16),
            logoBadge.centerYAnchor.constraint(equalTo: bar.centerYAnchor),

            navButton.leadingAnchor.constraint(equalTo: logoBadge.trailingAnchor, constant: 10),
            navButton.centerYAnchor.constraint(equalTo: bar.centerYAnchor),

            titleButton.leadingAnchor.constraint(equalTo: navButton.trailingAnchor, constant: 6),
            titleButton.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            titleButton.trailingAnchor.constraint(lessThanOrEqualTo: elementSelector.leadingAnchor, constant: -12),

            // Center: Active Element Selector
            elementSelector.centerXAnchor.constraint(equalTo: bar.centerXAnchor),
            elementSelector.centerYAnchor.constraint(equalTo: bar.centerYAnchor),

            // Right cluster: Status · Title Page · Import · Export · Customize
            rightActions.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -16),
            rightActions.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            status.trailingAnchor.constraint(equalTo: rightActions.leadingAnchor, constant: -14),
            status.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            status.leadingAnchor.constraint(greaterThanOrEqualTo: elementSelector.trailingAnchor, constant: 12)
        ])

        scroll.wantsLayer = true
        scroll.contentView.wantsLayer = true
        scroll.focusRingType = .none
        scroll.backgroundColor = StudioBrand.bgDesk
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.allowsMagnification = true
        scroll.minMagnification = StudioZoom.min
        scroll.maxMagnification = StudioZoom.max
        scroll.documentView = desk

        if let avTable = document.avScriptTable, avTable.isTabularMode {
            let tableView = AVTableEditorView(table: avTable, undoManager: editor.adapter.history, warmPaper: warm)
            tableView.translatesAutoresizingMaskIntoConstraints = false
            tableView.onTableChange = { [weak self] updated in
                guard let self else { return }
                self.editor.adapter.setAVScriptTable(updated)
            }
            root.addSubview(tableView)
            NSLayoutConstraint.activate([
                tableView.topAnchor.constraint(equalTo: findBar.bottomAnchor),
                tableView.bottomAnchor.constraint(equalTo: root.bottomAnchor),
                tableView.leadingAnchor.constraint(equalTo: drawer.trailingAnchor),
                tableView.trailingAnchor.constraint(equalTo: root.trailingAnchor)
            ])
            self.avTableEditor = tableView
            scroll.isHidden = true
            elementSelector.isHidden = true
            findButton.isHidden = true
            subbarHeight.constant = 0
            subbar.isHidden = true
            pageLabel.isHidden = true
            pageLabel.stringValue = ""
        }

        editor.minSize = NSSize(width: A4Geometry.width, height: A4Geometry.height)
        editor.maxSize = NSSize(width: A4Geometry.width, height: CGFloat.greatestFiniteMagnitude)
        editor.isVerticallyResizable = true
        editor.isHorizontallyResizable = false
        editor.postsFrameChangedNotifications = true
        scroll.contentView.postsFrameChangedNotifications = true
        for source in [editor as NSView, scroll.contentView] {
            NotificationCenter.default.addObserver(self, selector: #selector(fitDesk), name: NSView.frameDidChangeNotification, object: source)
        }
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
        NotificationCenter.default.addObserver(self, selector: #selector(selectionDidChange), name: NSTextView.didChangeSelectionNotification, object: editor)
        NotificationCenter.default.addObserver(self, selector: #selector(willStartLiveMagnify), name: NSScrollView.willStartLiveMagnifyNotification, object: scroll)
        NotificationCenter.default.addObserver(self, selector: #selector(didEndLiveMagnify), name: NSScrollView.didEndLiveMagnifyNotification, object: scroll)
        NotificationCenter.default.addObserver(self, selector: #selector(languageDidChange), name: .studioLanguageDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(themeDidChange), name: .studioThemeDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(rollingBackupsEnabledDidChange), name: .studioRollingBackupsEnabledDidChange, object: nil)

        editor.adapter.onEpisodeChange = { [weak self] in
            guard let self else { return }
            self.findBar.episodeDidChange()
            self.formatAssistantSheet?.documentDidChange()
            self.repaginate()
            self.updateActiveElementIndicator(force: true)
        }
        editor.adapter.onChange = { [weak self] document in
            guard let self else { return }
            self.hasUnsavedChanges = true
            if self.fileURL != nil {
                if !self.statusKind.isStickySaveErrorOrConflict {
                    self.setStatus(.saving)
                }
            } else if self.statusKind != .untitledRecoveryFailed {
                self.setStatus(.unsaved)
            }
            self.save?.changed(document)
            self.rollingBackup?.updateSnapshot(document, projectName: self.displayTitle)
            self.updateTitleLabel()
            self.updateActiveElementIndicator()
            self.customizeController?.updateSceneNumbering(document.sceneNumbering)
            let layoutChanged = document.layoutMode != self.editor.pageDecoration.layoutMode
            if layoutChanged {
                self.rebuildElementSelectorItems(lang: AppLanguage.current)
                self.updateActiveElementIndicator(force: true)
                NotificationCenter.default.post(name: .studioLayoutModeDidChange, object: self)
            }
            if layoutChanged
                || document.sceneNumbering != self.lastSceneNumbering
                || document.sceneNumbering.mode != self.editor.pageDecoration.sceneNumberMode
                || document.typographyProfile != self.editor.pageDecoration.typographyProfile {
                self.repaginate()
            } else {
                self.scheduleRepaginate()
            }
            if !self.findBar.isHidden { self.findBar.documentDidChange() }
            if !self.drawer.isHidden { self.drawer.refresh() }
            self.formatAssistantSheet?.documentDidChange()
        }
        attachSaveStatusHandler()
        if fileURL == nil && hasUnsavedChanges {
            save?.changed(document)
        }
        applyLocalization()
        applyAppTheme()
        applyPaperTheme()
        scroll.magnification = StudioZoom.load()
        root.layoutSubtreeIfNeeded()
        fitDesk()
        if let avTableEditor {
            avTableEditor.focusFirstCell()
        } else {
            window.makeFirstResponder(editor)
            repaginate()
            updateActiveElementIndicator(force: true)
        }

        let backupCoordinator = RollingBackupCoordinator(
            projectName: displayTitle,
            initialDocument: document,
            enabled: RollingBackupPreferences.isEnabled
        )
        backupCoordinator.onBackupFailure = { [weak self] failure in
            self?.handleRollingBackupFailure(failure)
        }
        backupCoordinator.onBackupSuccess = { [weak self] _, _ in
            self?.handleRollingBackupSuccess()
        }
        self.rollingBackup = backupCoordinator
        backupCoordinator.start()
    }

    required init?(coder: NSCoder) { fatalError() }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    private func attachSaveStatusHandler() {
        save?.status = { [weak self] result in
            guard let self else { return }
            if self.fileURL != nil {
                switch result {
                case .success:
                    self.hasUnsavedChanges = false
                    self.setStatus(.saved)
                case .failure(let error):
                    self.hasUnsavedChanges = true
                    if let conflict = error as? AutosaveError {
                        self.setStatus(.externalConflict, tooltip: conflict.localizedDescription)
                        self.onExternalConflict?(self, conflict)
                    } else {
                        self.setStatus(.saveFailed, tooltip: error.localizedDescription)
                    }
                }
            } else {
                switch result {
                case .success:
                    if case .untitledRecoveryFailed = self.activeNotice {
                        self.clearNotice()
                    }
                    if self.statusKind == .untitledRecoveryFailed {
                        self.setStatus(.unsaved)
                    }
                case .failure(let error):
                    self.hasUnsavedChanges = true
                    let detail = error.localizedDescription
                    let noticeText = AppStrings.untitledRecoveryFailedNotice(detail)
                    self.setStatus(.untitledRecoveryFailed, tooltip: noticeText)
                    self.showNotice(.untitledRecoveryFailed(detail: detail))
                }
            }
        }
    }

    private func presentWorkspaceError(_ error: Error) {
        if let errorPresenter {
            errorPresenter(error, window)
        } else if let window {
            window.presentError(error)
        } else {
            NSApp.presentError(error)
        }
    }

    func commitMarkedTextIfNeeded() {
        if editor.hasMarkedText() {
            editor.unmarkText()
        }
        avTableEditor?.commitActiveEditing()
    }

    func discardUnsavedChanges() {
        hasUnsavedChanges = false
        save?.cancelPending()
        if fileURL == nil {
            try? save?.clearRecovery()
        }
    }

    /// Unified Close (⌘W) and Quit (⌘Q) dirty-document resolution flow.
    func resolveDirtyStateBeforeClosing(deferDiscard: Bool = false, completion: @escaping (DirtyCloseOutcome) -> Void) {
        commitMarkedTextIfNeeded()
        if fileURL != nil {
            do {
                try flush()
                setStatus(.saved)
                completion(.proceed)
            } catch {
                if let conflict = error as? AutosaveError {
                    setStatus(.externalConflict, tooltip: conflict.localizedDescription)
                    onExternalConflict?(self, conflict)
                } else {
                    setStatus(.saveFailed, tooltip: error.localizedDescription)
                }
                presentWorkspaceError(error)
                completion(.cancel)
            }
            return
        }
        guard hasUnsavedChanges else {
            if deferDiscard {
                completion(.proceedDeferredDiscard)
            } else {
                discardUnsavedChanges()
                completion(.proceed)
            }
            return
        }
        let handleChoice: (UnsavedChangesDecision) -> Void = { [weak self] choice in
            guard let self else { completion(.cancel); return }
            switch choice {
            case .save:
                self.presentSaveAsPanel { saved in
                    completion(saved ? .proceed : .cancel)
                }
            case .dontSave:
                if deferDiscard {
                    completion(.proceedDeferredDiscard)
                } else {
                    self.discardUnsavedChanges()
                    completion(.proceed)
                }
            case .cancel:
                completion(.cancel)
            }
        }
        if let unsavedChangesPromptHandler {
            unsavedChangesPromptHandler(self, handleChoice)
            return
        }
        guard let window else {
            completion(.cancel)
            return
        }
        window.makeKeyAndOrderFront(nil)
        let lang = AppLanguage.current
        let alert = NSAlert()
        alert.messageText = AppStrings.unsavedChangesTitle(lang)
        alert.informativeText = AppStrings.unsavedChangesMessage(lang)
        alert.addButton(withTitle: AppStrings.saveButton(lang))
        alert.addButton(withTitle: AppStrings.dontSaveButton(lang))
        alert.addButton(withTitle: AppStrings.cancelButton(lang))
        alert.beginSheetModal(for: window) { response in
            switch response {
            case .alertFirstButtonReturn:
                handleChoice(.save)
            case .alertSecondButtonReturn:
                handleChoice(.dontSave)
            default:
                handleChoice(.cancel)
            }
        }
    }

    // MARK: - Window Delegate

    public func windowWillReturnFieldEditor(_ sender: NSWindow, to client: Any?) -> Any? {
        avTableEditor?.fieldEditor(for: client)
    }

    public func windowDidBecomeKey(_ notification: Notification) {
        onBecomeKey?(self)
    }

    public func windowShouldClose(_ sender: NSWindow) -> Bool {
        commitMarkedTextIfNeeded()
        if fileURL != nil {
            do {
                try flush()
                return true
            } catch {
                if let conflict = error as? AutosaveError {
                    setStatus(.externalConflict, tooltip: conflict.localizedDescription)
                    onExternalConflict?(self, conflict)
                } else {
                    setStatus(.saveFailed, tooltip: error.localizedDescription)
                }
                presentWorkspaceError(error)
                return false
            }
        }
        guard hasUnsavedChanges else {
            discardUnsavedChanges()
            return true
        }
        resolveDirtyStateBeforeClosing(deferDiscard: false) { outcome in
            if outcome != .cancel {
                sender.close()
            }
        }
        return false
    }

    public func windowWillClose(_ notification: Notification) {
        if fileURL != nil {
            try? flush()
        } else {
            save?.cancelPending()
            try? save?.clearRecovery()
        }
        repaginateWorkItem?.cancel()
        repaginateWorkItem = nil
        scrollLabelWorkItem?.cancel()
        scrollLabelWorkItem = nil
        rollingBackup?.stop()
        rollingBackup = nil
        titlePageSheet = nil
        fontManagerSheet = nil
        smartTypeManagerSheet = nil
        formatAssistantSheet?.closePanel()
        formatAssistantSheet = nil
        customizePopover?.performClose(nil)
        findBar.clearHighlights()
        editor.smartType.dismiss()
        avTableEditor?.clearUndoState()
        editor.adapter.history.removeAllActions()
        onClose?(self)
    }

    // MARK: - Menu Validation

    public func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == StudioMenuActions.undo {
            if let avTableEditor { return avTableEditor.canPerformUndo }
            return editor.adapter.history.canUndo
        }
        if menuItem.action == StudioMenuActions.redo {
            if let avTableEditor { return avTableEditor.canPerformRedo }
            return editor.adapter.history.canRedo
        }
        if isTabularAVMode {
            let narrativeOnly: Set<Selector> = [
                #selector(showFind),
                #selector(showFindAndReplace),
                #selector(findNext),
                #selector(findPrevious),
                #selector(showFormatAssistant),
                #selector(exportFDX),
                #selector(exportFountain)
            ]
            if let action = menuItem.action, narrativeOnly.contains(action) {
                return false
            }
        }
        return true
    }

    // MARK: - Status, Notices, Title & Active Element

    private func setStatus(_ kind: StatusKind, tooltip: String? = nil) {
        if statusKind.isStickySaveErrorOrConflict && (kind.isTransientNotification || kind == .backupFailed) {
            return
        }
        statusKind = kind
        status.toolTip = tooltip
        renderStatus()
    }

    func markExportedStatus() {
        setStatus(.exported)
    }

    func handleRollingBackupFailure(_ failure: RollingBackupFailure) {
        lastRollingBackupFailure = failure
        let noticeText = AppStrings.rollingBackupFailedNotice(path: failure.destinationURL.path, detail: failure.message)
        if !statusKind.isStickySaveErrorOrConflict {
            setStatus(.backupFailed, tooltip: noticeText)
            showNotice(.backupFailed(failure))
        }
    }

    func handleRollingBackupSuccess() {
        lastRollingBackupFailure = nil
        if case .backupFailed = activeNotice {
            clearNotice()
        }
        if statusKind == .backupFailed {
            if fileURL != nil && !hasUnsavedChanges {
                setStatus(.saved)
            } else {
                setStatus(.unsaved)
            }
        }
    }

    private func showNotice(_ notice: ActiveNotice) {
        activeNotice = notice
        renderNoticeBanner()
    }

    private func clearNotice() {
        activeNotice = nil
        renderNoticeBanner()
    }

    @objc private func dismissNoticeBanner() {
        clearNotice()
    }

    @objc public func revealRecoveryVariantInFinder() {
        guard let url = archivedRecoveryVariantURL else { return }
        if let onRevealRecoveryVariant {
            onRevealRecoveryVariant(url)
        } else {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }

    private func performNoticeAction() {
        guard let activeNotice else { return }
        switch activeNotice {
        case .recoveryVariant:
            revealRecoveryVariantInFinder()
        case .untitledRecoveryFailed:
            saveAs()
        case .backupFailed(let failure):
            let dir = failure.destinationURL.hasDirectoryPath
                ? failure.destinationURL
                : failure.destinationURL.deletingLastPathComponent()
            if FileManager.default.fileExists(atPath: dir.path) {
                NSWorkspace.shared.open(dir)
            } else {
                NSWorkspace.shared.open(RollingBackupCoordinator.resolveWritableRootDirectory())
            }
        }
    }

    private func renderNoticeBanner() {
        let lang = AppLanguage.current
        let palette = StudioSheetPalette.current
        guard let activeNotice else {
            noticeBanner.isHidden = true
            noticeBannerHeight.constant = 0
            return
        }
        noticeBanner.isHidden = false
        noticeBannerHeight.constant = 32
        noticeBanner.layer?.backgroundColor = palette.surfaceBg.cgColor
        noticeDivider.layer?.backgroundColor = palette.borderColor.cgColor
        noticeMessageLabel.textColor = palette.primaryText
        noticeActionButton.palette = palette
        noticeDismissButton.refreshTheme(palette)

        switch activeNotice {
        case .recoveryVariant(let url, let reason):
            let msg = AppStrings.recoveryVariantNoticeMessage(reason, fileName: url.lastPathComponent, lang)
            noticeIcon.contentTintColor = StudioBrand.accent
            noticeMessageLabel.stringValue = msg
            noticeMessageLabel.toolTip = url.path
            noticeActionButton.title = AppStrings.revealVariantInFinderButton(lang)
            noticeActionButton.isHidden = false
        case .untitledRecoveryFailed(let detail):
            let msg = AppStrings.untitledRecoveryFailedNotice(detail, lang)
            noticeIcon.contentTintColor = StudioBrand.pink
            noticeMessageLabel.stringValue = msg
            noticeMessageLabel.toolTip = msg
            noticeActionButton.title = AppStrings.menuSaveAs(lang)
            noticeActionButton.isHidden = false
        case .backupFailed(let failure):
            let msg = AppStrings.rollingBackupFailedNotice(path: failure.destinationURL.path, detail: failure.message, lang)
            noticeIcon.contentTintColor = StudioBrand.accent
            noticeMessageLabel.stringValue = msg
            noticeMessageLabel.toolTip = msg
            noticeActionButton.title = AppStrings.menuOpenBackupsFolder(lang)
            noticeActionButton.isHidden = false
        }
    }

    func markImportReport(_ report: InterchangeReport) {
        if report.hasNotices {
            let details = report.summaryLines.prefix(6).joined(separator: "\n")
            setStatus(.importedWithWarnings(report.noticeCount), tooltip: details.isEmpty ? nil : details)
        } else {
            setStatus(.imported)
        }
    }

    private func renderStatus() {
        let text = statusKind.text(in: AppLanguage.current)
        if status.stringValue != text {
            status.stringValue = text
        }
        let color = statusKind.color
        if status.textColor != color {
            status.textColor = color
        }
    }

    private func updateTitleLabel() {
        let nextTitle = displayTitle
        if nextTitle != lastTitle {
            lastTitle = nextTitle
            titleButton.title = nextTitle
            window?.title = nextTitle
        }
    }

    private func rebuildElementSelectorItems(lang: AppLanguage) {
        let selectedIndex = max(0, elementSelector.indexOfSelectedItem)
        elementSelector.removeAllItems()
        for title in AppStrings.formatElements(lang, layoutMode: editor.adapter.document.layoutMode) {
            elementSelector.addItem(withTitle: title)
        }
        if selectedIndex < elementSelector.numberOfItems {
            elementSelector.selectItem(at: selectedIndex)
        }
        elementSelector.toolTip = AppStrings.activeElementTooltip(lang)
        elementSelector.setAccessibilityLabel(AppStrings.activeElementTooltip(lang))
    }

    private func updateActiveElementIndicator(force: Bool = false) {
        let rows = editor.adapter.projection.rows
        guard !rows.isEmpty else { return }
        let rowIndex = editor.adapter.projection.row(at: editor.selectedRange().location)
        let currentType = editor.adapter.document[rows[rowIndex]].type
        guard force || currentType != lastElementType else { return }
        lastElementType = currentType
        if let index = ElementType.allCases.firstIndex(of: currentType),
           index < elementSelector.numberOfItems {
            elementSelector.selectItem(at: index)
        }
    }

    @objc private func elementSelectorChanged(_ sender: NSPopUpButton) {
        let all = ElementType.allCases
        let index = sender.indexOfSelectedItem
        guard all.indices.contains(index) else { return }
        if editor.hasMarkedText() { editor.unmarkText() }
        editor.adapter.format(all[index], selection: editor.selectedRange())
        window?.makeFirstResponder(editor)
        updateActiveElementIndicator(force: true)
    }

    @objc private func languageDidChange() {
        applyLocalization()
    }

    @objc private func themeDidChange() {
        applyAppTheme()
    }

    @objc private func rollingBackupsEnabledDidChange() {
        let enabled = RollingBackupPreferences.isEnabled
        rollingBackup?.setEnabled(enabled)
        customizeController?.updateRollingBackup(enabled: enabled)
    }

    func applyLocalization() {
        let lang = AppLanguage.current
        navButton.toolTip = AppStrings.navigatorTooltip(lang)
        navButton.setAccessibilityLabel(AppStrings.navigatorTooltip(lang))
        findButton.toolTip = AppStrings.findTooltip(lang)
        findButton.setAccessibilityLabel(AppStrings.findTooltip(lang))
        coverButton.toolTip = AppStrings.titlePageTooltip(lang)
        coverButton.setAccessibilityLabel(AppStrings.titlePageTooltip(lang))
        importButton.toolTip = AppStrings.importTooltip(lang)
        importButton.setAccessibilityLabel(AppStrings.importTooltip(lang))
        exportButton.toolTip = AppStrings.exportTooltip(lang)
        exportButton.setAccessibilityLabel(AppStrings.exportTooltip(lang))
        customizeButton.toolTip = AppStrings.customizeTooltip(lang)
        customizeButton.setAccessibilityLabel(AppStrings.customizeTooltip(lang))
        rebuildElementSelectorItems(lang: lang)
        updateActiveElementIndicator(force: true)
        updateTitleLabel()
        renderStatus()
        renderNoticeBanner()
        if let avTableEditor {
            avTableEditor.applyLocalization(lang)
            pageLabel.stringValue = ""
            pageLabel.isHidden = true
            subbar.isHidden = true
            subbarHeight.constant = 0
        } else if lastPage > 0 && lastTotalPages > 0 {
            pageLabel.stringValue = AppStrings.pageCount(lastPage, of: lastTotalPages, lang)
        }
        customizeController?.refreshLocalization(lang)
        findBar.applyLocalization(lang)
        formatAssistantSheet?.applyLocalization(lang)
        drawer.applyLocalization()
    }

    // MARK: - Document Context Menu & File Operations

    private func buildDocumentContextMenu() -> NSMenu {
        let lang = AppLanguage.current
        let menu = NSMenu()
        menu.autoenablesItems = false
        let hasFile = fileURL != nil

        let showFinder = NSMenuItem(title: AppStrings.contextShowInFinder(lang), action: #selector(showInFinder), keyEquivalent: "")
        showFinder.target = self
        showFinder.isEnabled = hasFile
        menu.addItem(showFinder)

        let rename = NSMenuItem(title: AppStrings.contextRename(lang), action: #selector(renameDocument), keyEquivalent: "")
        rename.target = self
        menu.addItem(rename)

        let duplicate = NSMenuItem(title: AppStrings.contextDuplicate(lang), action: #selector(duplicateDocument), keyEquivalent: "")
        duplicate.target = self
        menu.addItem(duplicate)

        let copyPath = NSMenuItem(title: AppStrings.contextCopyPath(lang), action: #selector(copyFilePath), keyEquivalent: "")
        copyPath.target = self
        copyPath.isEnabled = hasFile
        menu.addItem(copyPath)

        return menu
    }

    @objc public func showInFinder() {
        guard let fileURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([fileURL])
    }

    @objc public func copyFilePath() {
        guard let fileURL else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(fileURL.path, forType: .string)
    }

    @objc public func duplicateDocument() {
        commitMarkedTextIfNeeded()
        if fileURL != nil {
            do { try flush() }
            catch { presentWorkspaceError(error); return }
        }
        onDuplicateRequest?(editor.adapter.document, fileURL)
    }

    @objc public func renameDocument() {
        guard let window else { return }
        let lang = AppLanguage.current
        let alert = NSAlert()
        alert.messageText = AppStrings.renameDocumentTitle(lang)
        alert.addButton(withTitle: AppStrings.renameButton(lang))
        alert.addButton(withTitle: AppStrings.cancelButton(lang))
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        field.stringValue = displayTitle
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .alertFirstButtonReturn else { return }
            let trimmed = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, trimmed != self.displayTitle else { return }
            if self.fileURL != nil {
                do {
                    try self.renameFileOnDisk(to: trimmed)
                } catch {
                    self.presentWorkspaceError(error)
                }
            } else {
                self.suggestedName = trimmed
                self.mutateDocumentPreservingIME { doc in
                    doc.titlePage.title = trimmed
                }
                self.updateTitleLabel()
                if !self.drawer.isHidden { self.drawer.refresh() }
            }
        }
    }

    public func renameFileOnDisk(to newBaseName: String) throws {
        guard let oldURL = fileURL else { return }
        let sanitized = newBaseName
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sanitized.isEmpty else { return }
        let targetURL = oldURL
            .deletingLastPathComponent()
            .appendingPathComponent(sanitized)
            .appendingPathExtension("1564")
            .standardizedFileURL
        guard targetURL != oldURL.standardizedFileURL else { return }
        if onCheckFileOwnership?(self, targetURL) != nil {
            throw StudioDocumentError.fileAlreadyOpenInAnotherWindow(targetURL)
        }
        try flush()
        let moveResult = try AtomicDocumentWriter.moveDestination(
            from: oldURL,
            to: targetURL,
            backupDirectory: nil,
            backupLabel: "pre-rename",
            existingTargetError: {
                NSError(
                    domain: "studio.1564.error",
                    code: 1,
                    userInfo: [NSLocalizedDescriptionKey: AppStrings.fileExistsError()]
                )
            }
        )
        self.lastDestinationArchive = DestinationArchiveResult(
            primaryBackupURL: moveResult.backupURL,
            recoveryBackupURL: moveResult.recoveryBackupURL
        )
        let coordinator = AutosaveCoordinator(file: targetURL, initialBaseRevision: moveResult.revision)
        self.save = coordinator
        self.fileURL = targetURL
        attachSaveStatusHandler()
        window?.representedURL = targetURL
        recentStore?.replace(oldURL: oldURL, with: targetURL)
        updateTitleLabel()
        rollingBackup?.updateSnapshot(editor.adapter.document, projectName: displayTitle)
        if !drawer.isHidden { drawer.refresh() }
        onFileURLChange?(self, oldURL, targetURL)
    }

    @objc public func saveNow() {
        if fileURL == nil {
            saveAs()
            return
        }
        do {
            try flush()
            hasUnsavedChanges = false
            setStatus(.saved)
        } catch {
            if let conflict = error as? AutosaveError {
                hasUnsavedChanges = true
                setStatus(.externalConflict, tooltip: conflict.localizedDescription)
                onExternalConflict?(self, conflict)
            } else {
                setStatus(.saveFailed, tooltip: error.localizedDescription)
            }
            presentWorkspaceError(error)
        }
    }

    @objc public func saveAs() {
        presentSaveAsPanel(completion: nil)
    }

    @objc public func saveAsTemplate() {
        guard let window else { return }
        if editor.hasMarkedText() { editor.unmarkText() }
        let lang = AppLanguage.current
        let alert = NSAlert()
        alert.messageText = AppStrings.saveAsTemplateTitle(lang)
        alert.informativeText = AppStrings.saveAsTemplateMessage(lang)
        alert.addButton(withTitle: AppStrings.saveButton(lang))
        alert.addButton(withTitle: AppStrings.cancelButton(lang))
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        field.placeholderString = AppStrings.saveAsTemplatePlaceholder(lang)
        field.stringValue = displayTitle
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .alertFirstButtonReturn else { return }
            let trimmed = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            do {
                _ = try self.saveCurrentAsTemplate(named: trimmed, to: .shared)
                self.setStatus(.templateSaved)
            } catch {
                window.presentError(error)
            }
        }
    }

    @discardableResult
    public func saveCurrentAsTemplate(named name: String, to store: TemplateStore = .shared) throws -> DocumentTemplate {
        let template = editor.adapter.document.snapshotAsCustomTemplate(name: name)
        try store.save(template)
        return template
    }

    private func presentSaveAsPanel(completion: ((Bool) -> Void)?) {
        commitMarkedTextIfNeeded()
        let finishWithURL: (URL?, Bool) -> Void = { [weak self] url, userConfirmedOverwrite in
            guard let self, let url else {
                completion?(false)
                return
            }
            do {
                try self.saveDocumentAs(to: url, allowOverwrite: userConfirmedOverwrite)
                completion?(true)
            } catch {
                self.presentWorkspaceError(error)
                completion?(false)
            }
        }
        if let saveAsPromptHandler {
            saveAsPromptHandler(self) { url in
                finishWithURL(url, false)
            }
            return
        }
        guard let window else { completion?(false); return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.studio1564]
        panel.nameFieldStringValue = displayTitle + ".1564"
        if let dir = fileURL?.deletingLastPathComponent() {
            panel.directoryURL = dir
        }
        panel.beginSheetModal(for: window) { response in
            finishWithURL(response == .OK ? panel.url : nil, true)
        }
    }

    public func saveDocumentAs(to url: URL, allowOverwrite: Bool = false, backupDirectory: URL? = nil) throws {
        commitMarkedTextIfNeeded()
        var targetURL = url.standardizedFileURL
        if targetURL.pathExtension.lowercased() != "1564" {
            targetURL = targetURL.appendingPathExtension("1564")
        }
        if onCheckFileOwnership?(self, targetURL) != nil {
            throw StudioDocumentError.fileAlreadyOpenInAnotherWindow(targetURL)
        }
        let oldURL = fileURL
        let oldSave = save
        // Route Save As through the unified destination persistence helper BEFORE cancelling or replacing the source coordinator.
        let encoded = try StudioFileCodec.encode(editor.adapter.document)
        let writeResult = try AtomicDocumentWriter.acquireDestination(
            encoded,
            to: targetURL,
            allowOverwrite: allowOverwrite,
            backupDirectory: backupDirectory,
            backupLabel: "pre-save-as"
        )
        self.lastDestinationArchive = DestinationArchiveResult(
            primaryBackupURL: writeResult.backupURL,
            recoveryBackupURL: writeResult.recoveryBackupURL
        )

        // Destination write & paired safety archiving succeeded: switch ownership cleanly.
        oldSave?.cancelPending()
        if oldURL == nil {
            try? oldSave?.clearRecovery()
        }
        let coordinator = AutosaveCoordinator(file: targetURL, initialBaseRevision: writeResult.revision)
        self.save = coordinator
        self.fileURL = targetURL
        self.suggestedName = nil
        self.hasUnsavedChanges = false
        attachSaveStatusHandler()
        if case .untitledRecoveryFailed = activeNotice {
            clearNotice()
        }
        window?.representedURL = targetURL
        recentStore?.record(targetURL)
        setStatus(.saved)
        updateTitleLabel()
        rollingBackup?.updateSnapshot(editor.adapter.document, projectName: displayTitle)
        if !drawer.isHidden { drawer.refresh() }
        onFileURLChange?(self, oldURL, targetURL)
    }

    // MARK: - Drawer, Cover & Popovers

    @objc public func toggleDrawer() {
        drawer.isHidden.toggle()
        drawerWidth.constant = drawer.isHidden ? 0 : 292
        navButton.isActive = !drawer.isHidden
        if !drawer.isHidden {
            drawer.refresh()
            drawer.focusActiveScene()
        } else if let avTableEditor {
            avTableEditor.focusFirstCell()
        } else {
            window?.makeFirstResponder(editor)
        }
    }

    @discardableResult
    func mutateDocumentPreservingIME(_ transform: (inout StudioDocument) -> Void) -> Bool {
        editor.adapter.mutateDocument(transform)
    }

    public func selectEpisode(_ index: Int) {
        editor.adapter.navigate(episode: index)
    }

    func applyTitlePage(_ page: TitlePage) {
        mutateDocumentPreservingIME { doc in
            doc.titlePage = page
        }
    }

    func applyTitlePageHubResult(_ result: TitlePageHubResult) {
        mutateDocumentPreservingIME { doc in
            doc.titlePage = result.titlePage
            doc.developmentPacket = result.developmentPacket
            doc.characterStatsConfig = result.characterStatsConfig
        }
    }

    @objc public func editCover() {
        guard let window else { return }
        commitMarkedTextIfNeeded()
        let sheet = TitlePageSheet()
        self.titlePageSheet = sheet
        sheet.show(
            window,
            document: editor.adapter.document,
            warmPaper: warm,
            onDismiss: { [weak self] in
                guard let self else { return }
                self.titlePageSheet = nil
                self.window?.makeFirstResponder(self.editor)
            }
        ) { [weak self] result in
            self?.applyTitlePageHubResult(result)
        }
    }

    @objc private func showImportMenu(_ sender: NSButton) {
        let lang = AppLanguage.current
        let menu = NSMenu(title: AppStrings.importMenuTitle(lang))
        menu.addItem(withTitle: AppStrings.importFile(lang), action: #selector(importFile), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: AppStrings.importFDX(lang), action: #selector(importFDX), keyEquivalent: "").target = self
        menu.addItem(withTitle: AppStrings.importFountain(lang), action: #selector(importFountain), keyEquivalent: "").target = self
        menu.addItem(withTitle: AppStrings.importLegacyText(lang), action: #selector(importLegacy), keyEquivalent: "").target = self
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 6), in: sender)
    }

    func buildExportMenu() -> NSMenu {
        let lang = AppLanguage.current
        let menu = NSMenu(title: AppStrings.exportMenuTitle(lang))
        menu.autoenablesItems = false
        let pdfItem = menu.addItem(withTitle: AppStrings.exportPDF(lang), action: #selector(exportPDF), keyEquivalent: "")
        pdfItem.target = self
        pdfItem.isEnabled = true

        let fdxItem = menu.addItem(withTitle: AppStrings.exportFDX(lang), action: #selector(exportFDX), keyEquivalent: "")
        fdxItem.target = self
        fdxItem.isEnabled = !isTabularAVMode

        let fountainItem = menu.addItem(withTitle: AppStrings.exportFountain(lang), action: #selector(exportFountain), keyEquivalent: "")
        fountainItem.target = self
        fountainItem.isEnabled = !isTabularAVMode

        return menu
    }

    @objc private func showExportMenu(_ sender: NSButton) {
        let menu = buildExportMenu()
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 6), in: sender)
    }

    @objc private func showCustomizePopover(_ sender: NSButton) {
        if let popover = customizePopover, popover.isShown {
            popover.performClose(sender)
            return
        }
        let controller = customizeController ?? {
            let c = CustomizePopoverController()
            c.onLanguageChange = { language in
                AppLanguage.current = language
            }
            c.onThemeChange = { mode in
                AppThemeMode.current = mode
            }
            c.onPaperChange = { [weak self] isWhite in
                self?.setPaperMode(warm: isWhite)
            }
            c.onZoomChange = { [weak self] level in
                self?.setZoom(level, persist: true)
            }
            c.onResetZoom = { [weak self] in
                self?.resetZoom()
            }
            c.onSceneNumberingChange = { [weak self] config in
                self?.applySceneNumbering(config)
            }
            c.onRollingBackupToggle = { enabled in
                RollingBackupPreferences.isEnabled = enabled
            }
            c.onOpenFontManager = { [weak self] in
                self?.customizePopover?.performClose(nil)
                self?.showFontManager()
            }
            c.onOpenSmartTypeManager = { [weak self] in
                self?.customizePopover?.performClose(nil)
                self?.showSmartTypeManager()
            }
            customizeController = c
            return c
        }()

        let popover = customizePopover ?? {
            let p = NSPopover()
            p.behavior = .transient
            p.animates = true
            p.appearance = AppThemeMode.current.nsAppearance
            p.contentViewController = controller
            customizePopover = p
            return p
        }()

        popover.appearance = AppThemeMode.current.nsAppearance
        controller.sync(
            language: AppLanguage.current,
            themeMode: AppThemeMode.current,
            warmPaper: warm,
            zoom: scroll.magnification,
            sceneNumbering: editor.adapter.document.sceneNumbering,
            rollingBackupEnabled: RollingBackupPreferences.isEnabled
        )
        popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .maxY)
    }

    // MARK: - Inline Find & Replace

    private func setFindBarHeight(_ height: CGFloat, animated: Bool) {
        if animated && window?.isVisible == true {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.14
                ctx.allowsImplicitAnimation = true
                findBarHeight.animator().constant = height
                window?.contentView?.layoutSubtreeIfNeeded()
            }
        } else {
            findBarHeight.constant = height
            window?.contentView?.layoutSubtreeIfNeeded()
        }
    }

    @objc public func showFind() {
        openFindBar(showReplace: false)
    }

    @objc public func showFindAndReplace() {
        openFindBar(showReplace: true)
    }

    private func openFindBar(showReplace: Bool) {
        editor.smartType.dismiss()
        if findBar.isHidden {
            findBar.isHidden = false
            findButton.isActive = true
            findBar.open(showReplace: showReplace)
            setFindBarHeight(findBar.preferredHeight, animated: true)
        } else {
            if showReplace && !findBar.isReplaceExpanded {
                findBar.setReplaceExpanded(true, notify: true)
            }
            if window?.firstResponder === editor {
                findBar.open(showReplace: showReplace || findBar.isReplaceExpanded)
            } else {
                findBar.focusSearchField()
            }
        }
    }

    public override func cancelOperation(_ sender: Any?) {
        if !findBar.isHidden {
            closeFindBar()
        }
    }

    public func closeFindBar() {
        guard !findBar.isHidden else { return }
        findBar.clearHighlights()
        findBar.isHidden = true
        findButton.isActive = false
        setFindBarHeight(0, animated: true)
        window?.makeFirstResponder(editor)
    }

    @objc public func findNext() {
        if findBar.isHidden {
            if !findBar.query.isEmpty {
                openFindBar(showReplace: findBar.isReplaceExpanded)
            } else {
                openFindBar(showReplace: false)
                return
            }
        }
        findBar.findNextAction()
    }

    @objc public func findPrevious() {
        if findBar.isHidden {
            if !findBar.query.isEmpty {
                openFindBar(showReplace: findBar.isReplaceExpanded)
            } else {
                openFindBar(showReplace: false)
                return
            }
        }
        findBar.findPreviousAction()
    }

    // MARK: - Scene Numbers & Typography Manager

    public func applySceneNumbering(_ config: SceneNumberingConfig) {
        let activeEpisode = editor.adapter.activeEpisode
        let mutated = mutateDocumentPreservingIME { doc in
            let current = doc.sceneNumbering
            guard config != current else { return }
            if config.startNumber != current.startNumber, doc.episodes.indices.contains(activeEpisode) {
                for a in doc.episodes[activeEpisode].acts.indices {
                    for s in doc.episodes[activeEpisode].acts[a].scenes.indices {
                        if let raw = doc.episodes[activeEpisode].acts[a].scenes[s].number?.trimmingCharacters(in: .whitespacesAndNewlines),
                           Int(raw) != nil {
                            doc.episodes[activeEpisode].acts[a].scenes[s].number = nil
                        }
                    }
                }
            }
            doc.sceneNumbering = config
        }
        if mutated {
            repaginate()
        }
    }

    @objc public func showFontManager() {
        guard let window else { return }
        commitMarkedTextIfNeeded()
        customizePopover?.performClose(nil)
        let sheet = FontManagerSheet()
        self.fontManagerSheet = sheet
        let layoutMode = editor.adapter.document.layoutMode
        sheet.show(
            from: window,
            profile: editor.adapter.document.typographyProfile,
            layoutMode: layoutMode,
            defaultProfile: layoutMode.defaultTypography,
            warmPaper: warm,
            onDismiss: { [weak self] in
                guard let self else { return }
                self.fontManagerSheet = nil
                self.window?.makeFirstResponder(self.editor)
            }
        ) { [weak self] nextProfile in
            guard let self else { return }
            self.applyTypographyProfile(nextProfile)
        }
    }

    public func applyTypographyProfile(_ profile: TypographyProfile) {
        let mutated = mutateDocumentPreservingIME { doc in
            guard profile != doc.typographyProfile else { return }
            doc.typographyProfile = profile
        }
        if mutated {
            repaginate()
            window?.makeFirstResponder(editor)
        }
    }

    @objc public func showSmartTypeManager() {
        guard let window else { return }
        commitMarkedTextIfNeeded()
        customizePopover?.performClose(nil)
        editor.smartType.dismiss()
        let sheet = SmartTypeManagerSheet()
        self.smartTypeManagerSheet = sheet
        sheet.show(
            from: window,
            document: editor.adapter.document,
            warmPaper: warm,
            onDismiss: { [weak self] in
                guard let self else { return }
                self.smartTypeManagerSheet = nil
                self.window?.makeFirstResponder(self.editor)
            }
        ) { [weak self] nextConfig in
            self?.applySmartTypeConfig(nextConfig)
        }
    }

    @objc public func showFormatAssistant() {
        guard let window else { return }
        commitMarkedTextIfNeeded()
        customizePopover?.performClose(nil)
        editor.smartType.dismiss()
        let sheet = formatAssistantSheet ?? FormatAssistantSheet()
        self.formatAssistantSheet = sheet
        sheet.show(
            from: window,
            editor: editor,
            warmPaper: warm,
            onClose: { [weak self] in
                guard let self else { return }
                self.window?.makeFirstResponder(self.editor)
            }
        )
    }

    public func applySmartTypeConfig(_ config: SmartTypeConfig) {
        let mutated = mutateDocumentPreservingIME { doc in
            guard config != doc.smartTypeConfig else { return }
            doc.smartTypeConfig = config
        }
        if mutated {
            editor.adapter.smartTypeCache.invalidate()
            window?.makeFirstResponder(editor)
        }
    }

    // MARK: - Zoom

    public func setZoom(_ level: CGFloat, persist: Bool = true) {
        let clamped = StudioZoom.clamp(level)
        let visible = scroll.contentView.bounds
        let center = NSPoint(x: visible.midX, y: visible.midY)
        scroll.setMagnification(clamped, centeredAt: center)
        fitDesk()
        if persist {
            StudioZoom.save(clamped)
        }
        customizeController?.updateZoom(clamped)
    }

    @objc public func zoomIn() {
        let next = ((scroll.magnification * 10).rounded() + 1) / 10
        setZoom(next, persist: true)
    }

    @objc public func zoomOut() {
        let next = ((scroll.magnification * 10).rounded() - 1) / 10
        setZoom(next, persist: true)
    }

    @objc public func resetZoom() {
        setZoom(StudioZoom.defaultLevel, persist: true)
    }

    @objc private func willStartLiveMagnify() {
        isLiveMagnifying = true
        editor.smartType.dismiss()
    }

    @objc private func didEndLiveMagnify() {
        isLiveMagnifying = false
        let clamped = StudioZoom.clamp(scroll.magnification)
        if abs(scroll.magnification - clamped) > 0.001 {
            scroll.magnification = clamped
        }
        StudioZoom.save(clamped)
        fitDesk()
        customizeController?.updateZoom(clamped)
    }

    // MARK: - Import / Export

    @objc public func importFile() {
        guard let window else { return }
        let open = NSOpenPanel()
        open.allowedContentTypes = [.fdx, .fountain, .plainText]
        open.beginSheetModal(for: window) { [weak self] result in
            guard let self, result == .OK, let url = open.url else { return }
            switch url.pathExtension.lowercased() {
            case "fdx": self.performImport(from: url, format: .fdx)
            case "fountain": self.performImport(from: url, format: .fountain)
            default: LegacyImportSheet.preview(url: url, in: window, adapter: self.editor.adapter)
            }
        }
    }

    @objc public func importFDX() {
        guard let window else { return }
        let open = NSOpenPanel()
        open.allowedContentTypes = [.fdx]
        open.beginSheetModal(for: window) { [weak self] result in
            guard let self, result == .OK, let url = open.url else { return }
            self.performImport(from: url, format: .fdx)
        }
    }

    @objc public func importFountain() {
        guard let window else { return }
        let open = NSOpenPanel()
        open.allowedContentTypes = [.fountain]
        open.beginSheetModal(for: window) { [weak self] result in
            guard let self, result == .OK, let url = open.url else { return }
            self.performImport(from: url, format: .fountain)
        }
    }

    @objc public func importLegacy() { if let window { LegacyImportSheet.show(window, adapter: editor.adapter) } }

    private enum InterchangeFormat { case fdx, fountain }

    private func performImport(from url: URL, format: InterchangeFormat) {
        guard let window else { return }
        if editor.hasMarkedText() { editor.unmarkText() }
        setStatus(.importing)
        let episodeTitle = url.deletingPathExtension().lastPathComponent
        let importLanguage = AppLanguage.current
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let data = try Data(contentsOf: url)
                let imported: StudioDocument
                let report: InterchangeReport
                switch format {
                case .fdx:
                    let result = try FDXImporter.importWithReport(data, episodeTitle: episodeTitle, language: importLanguage)
                    imported = result.document
                    report = result.report
                case .fountain:
                    let result = try FountainImporter.importWithReport(data, episodeTitle: episodeTitle, language: importLanguage)
                    imported = result.document
                    report = result.report
                }
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.applyImportedDocument(imported, report: report)
                }
            } catch {
                DispatchQueue.main.async {
                    self?.setStatus(.importFailed)
                    window.presentError(error)
                }
            }
        }
    }

    private static func hasMeaningfulCustomData(_ doc: StudioDocument) -> Bool {
        if doc.developmentPacket.hasContent { return true }
        return doc.customData.keys.contains { key in
            key != StudioDocument.templateCustomDataKey && key != "projectType"
        }
    }

    func applyImportedDocument(_ imported: StudioDocument, report: InterchangeReport? = nil) {
        commitMarkedTextIfNeeded()
        let adapter = editor.adapter
        var doc = adapter.document
        let scriptBodyIsBlank = doc.episodes.count == 1
            && doc.episodes[0].acts.count == 1
            && doc.episodes[0].acts[0].scenes.count == 1
            && doc.episodes[0].acts[0].scenes[0].elements.count == 1
            && doc.episodes[0].acts[0].scenes[0].elements[0].text.isEmpty
        let isDefaultBlank = scriptBodyIsBlank
            && !TitlePagePrint.hasContent(doc.titlePage)
            && doc.metadata.isEmpty
            && !Self.hasMeaningfulCustomData(doc)

        if isDefaultBlank {
            var next = imported
            next.documentID = doc.documentID
            for (key, value) in doc.metadata where next.metadata[key] == nil {
                next.metadata[key] = value
            }
            for (key, value) in doc.customData where next.customData[key] == nil {
                next.customData[key] = value
            }
            adapter.commit(next, episode: 0)
            adapter.navigate(episode: 0)
        } else {
            let targetEpisode: Int
            if scriptBodyIsBlank {
                doc.episodes = imported.episodes
                targetEpisode = 0
            } else {
                targetEpisode = doc.episodes.count
                doc.episodes.append(contentsOf: imported.episodes)
            }
            if !TitlePagePrint.hasContent(doc.titlePage) && TitlePagePrint.hasContent(imported.titlePage) {
                doc.titlePage = imported.titlePage
            }
            // Preserve all existing metadata keys; only fill missing keys from the imported document.
            for (key, value) in imported.metadata where doc.metadata[key] == nil {
                doc.metadata[key] = value
            }
            // Preserve all existing customData keys; only fill missing keys from the imported document.
            for (key, value) in imported.customData where doc.customData[key] == nil {
                doc.customData[key] = value
            }
            adapter.commit(doc, episode: targetEpisode)
            adapter.navigate(episode: targetEpisode)
        }
        if let report {
            markImportReport(report)
        } else {
            setStatus(.imported)
        }
        if !drawer.isHidden { drawer.refresh() }
    }

    // MARK: - Pagination & Scroll (120Hz Architecture Preserved)

    private func scheduleRepaginate() {
        guard avTableEditor == nil else { return }
        repaginateWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.repaginate() }
        repaginateWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: item)
    }

    private func repaginate() {
        guard avTableEditor == nil else { return }
        repaginateWorkItem?.cancel()
        repaginateWorkItem = nil
        let adapter = editor.adapter
        let episode = adapter.document.episodes[adapter.activeEpisode]
        let profile = adapter.document.typographyProfile
        let layoutMode = adapter.document.layoutMode
        let snConfig = adapter.document.sceneNumbering
        lastSceneNumbering = snConfig
        let resolvedNumbers = SceneNumbering.resolveNumbers(in: episode, config: snConfig)
        let source = PaginationParagraph.episode(episode)
        let result = pagination.update(source, profile: profile, sceneNumbers: resolvedNumbers, layoutMode: layoutMode)
        let snMarkers = adapter.sceneNumberMarkers(using: resolvedNumbers)
        editor.pageDecoration.update(
            result,
            rows: adapter.projection.rows,
            in: editor,
            sceneNumbers: snMarkers,
            sceneNumberMode: snConfig.mode,
            typographyProfile: profile,
            layoutMode: layoutMode
        )
        updatePageLabel()
    }

    @objc private func selectionDidChange() {
        guard avTableEditor == nil else { return }
        updatePageLabel()
        updateActiveElementIndicator()
        formatAssistantSheet?.selectionDidChange()
    }

    private func updatePageLabel() {
        guard avTableEditor == nil else { return }
        showPage(at: editor.selectedRange().location)
    }

    @objc private func scrolled() {
        editor.smartType.dismiss()
        guard !scroll.contentView.inLiveResize,
              !isLiveMagnifying,
              !editor.pageDecoration.markers.isEmpty else { return }
        scrollLabelWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.updatePageLabelForVisibleRect() }
        scrollLabelWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: item)
    }

    private func updatePageLabelForVisibleRect() {
        scrollLabelWorkItem = nil
        guard !scroll.contentView.inLiveResize,
              !isLiveMagnifying,
              !editor.pageDecoration.markers.isEmpty,
              let layout = editor.layoutManager,
              let container = editor.textContainer,
              let length = editor.textStorage?.length, length > 0 else { return }
        let origin = editor.textContainerOrigin
        let point = NSPoint(x: A4Geometry.left - origin.x, y: editor.visibleRect.minY - origin.y)
        let offset = layout.characterIndex(for: point, in: container, fractionOfDistanceBetweenInsertionPoints: nil)
        showPage(at: min(offset, length))
    }

    private func showPage(at offset: Int) {
        let page = editor.pageDecoration.markers.last(where: { $0.offset <= offset })?.page ?? 1
        let total = max(1, pagination.result.pages.count)
        guard page != lastPage || total != lastTotalPages else { return }
        lastPage = page
        lastTotalPages = total
        pageLabel.stringValue = AppStrings.pageCount(page, of: total)
    }

    static func makeA4PrintInfo() -> NSPrintInfo {
        let info = (NSPrintInfo.shared.copy() as? NSPrintInfo) ?? NSPrintInfo()
        info.paperSize = NSSize(width: A4Geometry.width, height: A4Geometry.height)
        info.orientation = .portrait
        info.topMargin = 0
        info.bottomMargin = 0
        info.leftMargin = 0
        info.rightMargin = 0
        info.horizontalPagination = .fit
        info.verticalPagination = .fit
        info.isHorizontallyCentered = true
        info.isVerticallyCentered = true
        return info
    }

    func makePrintOperation(from pdfData: Data, jobTitle: String) -> NSPrintOperation? {
        guard let pdfDoc = PDFDocument(data: pdfData) else { return nil }
        let printInfo = Self.makeA4PrintInfo()
        guard let operation = pdfDoc.printOperation(for: printInfo, scalingMode: .pageScaleNone, autoRotate: false) else {
            return nil
        }
        operation.showsPrintPanel = true
        operation.showsProgressPanel = true
        operation.jobTitle = jobTitle
        return operation
    }

    @objc public func printDocument(_ sender: Any? = nil) {
        guard window != nil else { return }
        commitMarkedTextIfNeeded()
        if avTableEditor == nil { repaginate() }
        let result = pagination.result
        let document = editor.adapter.document
        let avTable = document.avScriptTable
        let title = document.titlePage
        let profile = document.typographyProfile
        let sceneNumbering = document.sceneNumbering
        let devPacket = document.developmentPacket
        let includeStats = document.characterStatsConfig.includeInPDFExport
        let statsReport = includeStats ? CharacterStatistics.compute(for: document) : nil
        let printLanguage = AppLanguage.current
        let jobTitle = displayTitle
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let pdfData: Data
                if let avTable, avTable.isTabularMode {
                    pdfData = try ScreenplayPDF.avTableData(
                        avTable,
                        titlePage: title,
                        developmentPacket: devPacket,
                        language: printLanguage
                    )
                } else {
                    pdfData = try ScreenplayPDF.data(
                        result,
                        titlePage: title,
                        profile: profile,
                        sceneNumbering: sceneNumbering,
                        developmentPacket: devPacket,
                        characterStatistics: statsReport,
                        includeCharacterStats: includeStats,
                        language: printLanguage
                    )
                }
                DispatchQueue.main.async { [weak self] in
                    guard let self, let win = self.window else { return }
                    guard let operation = self.makePrintOperation(from: pdfData, jobTitle: jobTitle) else {
                        self.presentWorkspaceError(CocoaError(.fileReadCorruptFile))
                        return
                    }
                    operation.runModal(for: win, delegate: nil, didRun: nil, contextInfo: nil)
                }
            } catch {
                DispatchQueue.main.async { [weak self] in
                    self?.presentWorkspaceError(error)
                }
            }
        }
    }

    @objc public func exportPDF() {
        guard let window else { return }
        commitMarkedTextIfNeeded()
        if avTableEditor == nil { repaginate() }
        let result = pagination.result
        let document = editor.adapter.document
        let avTable = document.avScriptTable
        let title = document.titlePage
        let profile = document.typographyProfile
        let sceneNumbering = document.sceneNumbering
        let devPacket = document.developmentPacket
        let includeStats = document.characterStatsConfig.includeInPDFExport
        let statsReport = includeStats ? CharacterStatistics.compute(for: document) : nil
        let exportLanguage = AppLanguage.current
        let baseName = (avTable?.isTabularMode == true)
            ? displayTitle
            : document.episodes[editor.adapter.activeEpisode].title
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = baseName + ".pdf"
        let includePacket = devPacket.includeInPDFExport && devPacket.hasContent
        if let scopeNotice = AppStrings.pdfExportScopeNotice(
            includePacket: includePacket,
            includeStats: (avTable?.isTabularMode == true) ? false : includeStats,
            exportLanguage
        ) {
            panel.message = scopeNotice
        }
        panel.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .OK, let url = panel.url else { return }
            self.setStatus(.exporting)
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                do {
                    let pdfData: Data
                    if let avTable, avTable.isTabularMode {
                        pdfData = try ScreenplayPDF.avTableData(
                            avTable,
                            titlePage: title,
                            developmentPacket: devPacket,
                            language: exportLanguage
                        )
                    } else {
                        pdfData = try ScreenplayPDF.data(
                            result,
                            titlePage: title,
                            profile: profile,
                            sceneNumbering: sceneNumbering,
                            developmentPacket: devPacket,
                            characterStatistics: statsReport,
                            includeCharacterStats: includeStats,
                            language: exportLanguage
                        )
                    }
                    try pdfData.write(to: url, options: .atomic)
                    DispatchQueue.main.async {
                        self?.markExportedStatus()
                    }
                } catch {
                    DispatchQueue.main.async {
                        self?.setStatus(.exportFailed)
                        window.presentError(error)
                    }
                }
            }
        }
    }

    @objc public func exportFDX() {
        guard !isTabularAVMode else {
            NSSound.beep()
            return
        }
        exportInterchange(format: .fdx, contentType: .fdx, extensionName: "fdx")
    }

    @objc public func exportFountain() {
        guard !isTabularAVMode else {
            NSSound.beep()
            return
        }
        exportInterchange(format: .fountain, contentType: .fountain, extensionName: "fountain")
    }

    private func exportInterchange(format: InterchangeFormat, contentType: UTType, extensionName: String) {
        guard !isTabularAVMode else {
            NSSound.beep()
            return
        }
        guard let window else { return }
        if editor.hasMarkedText() { editor.unmarkText() }
        let snapshot = editor.adapter.document
        let episodeIndex = editor.adapter.activeEpisode
        let baseName = snapshot.episodes[episodeIndex].title
        let exportLanguage = AppLanguage.current
        let panel = NSSavePanel()
        panel.allowedContentTypes = [contentType]
        panel.nameFieldStringValue = baseName + "." + extensionName
        panel.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .OK, let url = panel.url else { return }
            self.setStatus(.exporting)
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                do {
                    let output: Data
                    switch format {
                    case .fdx:
                        output = try FDXExporter.export(snapshot, episodeIndex: episodeIndex, language: exportLanguage)
                    case .fountain:
                        output = try FountainExporter.export(snapshot, episodeIndex: episodeIndex)
                    }
                    try output.write(to: url, options: .atomic)
                    DispatchQueue.main.async {
                        self?.markExportedStatus()
                    }
                } catch {
                    DispatchQueue.main.async {
                        self?.setStatus(.exportFailed)
                        window.presentError(error)
                    }
                }
            }
        }
    }

    @objc private func fitDesk() {
        guard !isLiveMagnifying else { return }
        let scale = max(StudioZoom.min, scroll.magnification)
        let content = scroll.contentSize
        let viewport = NSSize(width: content.width / scale, height: content.height / scale)
        desk.fit(in: viewport)
    }

    @objc public func togglePaper() {
        setPaperMode(warm: !warm)
        if avTableEditor == nil {
            window?.makeFirstResponder(editor)
        }
    }

    public func setPaperMode(warm nextWarm: Bool) {
        guard warm != nextWarm else { return }
        warm = nextWarm
        applyPaperTheme()
    }

    /// Updates ONLY the system-wide UI chrome (Day Warm Milk / Night Warm Obsidian).
    /// Strictly preserves the independent Page Paper theme (`warm`).
    public func applyAppTheme() {
        let mode = AppThemeMode.current
        let palette = StudioSheetPalette.forTheme(mode)
        window?.appearance = mode.nsAppearance
        bar.layer?.backgroundColor = palette.surfaceBg.cgColor
        barDivider.layer?.backgroundColor = palette.borderColor.cgColor
        subbar.layer?.backgroundColor = palette.surfaceBg.cgColor
        pageLabel.textColor = palette.secondaryText
        logoBadge.applyTheme(mode)
        scroll.backgroundColor = palette.windowBg
        desk.applyTheme(appMode: mode, warmPaper: warm)

        titleButton.refreshTheme()
        elementSelector.refreshTheme()
        for button in [navButton, findButton, coverButton, importButton, exportButton, customizeButton] {
            button?.refreshTheme()
        }
        renderStatus()
        renderNoticeBanner()
        drawer.applyAppTheme()
        findBar.applyAppTheme()
        avTableEditor?.applyAppTheme()
        customizePopover?.appearance = mode.nsAppearance
        customizeController?.updateTheme(mode)
    }

    /// Updates ONLY the Page Paper theme (White Paper #FAF8F4 vs. Dark Paper #1B1B19).
    /// Strictly preserves the independent Day/Night App Appearance (`AppThemeMode.current`).
    private func applyPaperTheme() {
        if editor.hasMarkedText() { editor.unmarkText() }
        editor.appearance = NSAppearance(named: warm ? .aqua : .darkAqua)
        editor.backgroundColor = StudioBrand.paperBackground(warmPaper: warm)
        editor.adapter.ink = StudioBrand.paperInk(warmPaper: warm)
        editor.insertionPointColor = StudioBrand.paperAccent(warmPaper: warm)
        editor.adapter.renderAll()
        editor.setNeedsDisplay(editor.visibleRect)
        desk.applyTheme(appMode: AppThemeMode.current, warmPaper: warm)
        findBar.setPaperMode(warm: warm)
        avTableEditor?.applyPaperMode(warm: warm)
        fontManagerSheet?.applyPaperMode(warm: warm)
        customizeController?.updatePaper(warm: warm)
    }

    public func flush() throws {
        commitMarkedTextIfNeeded()
        try save?.flush()
        if fileURL != nil {
            hasUnsavedChanges = false
        }
    }

    @objc public func undo(_ sender: Any?) {
        undoEdit()
    }

    @objc public func redo(_ sender: Any?) {
        redoEdit()
    }

    @objc public func undoEdit() {
        if let avTableEditor { avTableEditor.performUndo() }
        else { editor.undo(nil) }
    }
    @objc public func redoEdit() {
        if let avTableEditor { avTableEditor.performRedo() }
        else { editor.redo(nil) }
    }
}

@MainActor
public enum StudioMenuActions {
    public static let undo = #selector(ScreenplayTextView.undo(_:))
    public static let redo = #selector(ScreenplayTextView.redo(_:))
    public static let applyElementFormat = #selector(ScreenplayTextView.applyElementFormat(_:))
}
