import AppKit

@MainActor
private final class FormatAssistantPanel: NSPanel {
    var onCancel: (() -> Void)?
    var onQuickElementKey: ((ElementType) -> Bool)?

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }

    override func keyDown(with event: NSEvent) {
        let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if mods.isEmpty,
           let chars = event.charactersIgnoringModifiers,
           let type = ElementTransitionTable.shortcuts[chars],
           onQuickElementKey?(type) == true {
            return
        }
        super.keyDown(with: event)
    }
}

@MainActor
final class FormatAssistantSheet: NSObject, NSWindowDelegate {
    private weak var parentWindow: NSWindow?
    private weak var editor: ScreenplayTextView?
    private var panel: FormatAssistantPanel?
    private var lang: AppLanguage = .current
    private var warmPaper = false
    private var palette: StudioSheetPalette = .current
    private var onCloseHandler: (() -> Void)?

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    private var allIssues: [FormatIssue] = []
    private var skippedKeys: Set<String> = []
    private var currentIssueIndex = 0
    private var lastStatusMessage: (text: String, isSuccess: Bool)?

    // Header
    private let titleLabel = NSTextField(labelWithString: "")
    private let subtitleLabel = NSTextField(labelWithString: "")

    // Section 1: Quick Reformat
    private let quickCard = NSView()
    private let quickSectionLabel = NSTextField(labelWithString: "")
    private let reformatSelectionButton = StudioPillButton(
        title: "", symbolName: "text.alignleft", style: .neutral, palette: .current,
        height: 30, horizontalPadding: 11, iconGap: 6, cornerRadius: 7, fontSize: 12, symbolPointSize: 11.5, centered: true
    )
    private let reformatEpisodeButton = StudioPillButton(
        title: "", symbolName: "wand.and.stars", style: .accent, palette: .current,
        height: 30, horizontalPadding: 11, iconGap: 6, cornerRadius: 7, fontSize: 12, symbolPointSize: 11.5, centered: true
    )
    private let quickStatusLabel = NSTextField(labelWithString: "")

    // Section 2: Format Assistant (Issue Review)
    private let reviewCard = NSView()
    private let reviewSectionLabel = NSTextField(labelWithString: "")
    private let issueCountBadge = NSTextField(labelWithString: "")
    private lazy var rescanButton = StudioHoverIconButton(
        symbolName: "arrow.clockwise", pointSize: 11, weight: .medium,
        target: self, action: #selector(rescanAction)
    )
    private let reviewDivider = StudioBrand.makeDivider()

    // Clean state
    private let cleanStateStack = NSStackView()
    private let cleanCheckIcon = NSImageView()
    private let cleanStateLabel = NSTextField(labelWithString: "")
    private let reviewSkippedButton = StudioPillButton(
        title: "", style: .subtle, palette: .current, height: 26,
        horizontalPadding: 12, cornerRadius: 6, fontSize: 11.5, centered: true
    )

    // Active issue state
    private let issueContainer = NSView()
    private let issueDot = NSView()
    private let issueDescriptionLabel = NSTextField(wrappingLabelWithString: "")
    private let excerptBox = NSView()
    private let excerptMetaLabel = NSTextField(labelWithString: "")
    private let excerptTextLabel = NSTextField(wrappingLabelWithString: "")
    private let fixButton = StudioPillButton(
        title: "", symbolName: "checkmark", style: .primary, palette: .current,
        height: 29, horizontalPadding: 13, iconGap: 6, cornerRadius: 7, fontSize: 12, symbolPointSize: 11, centered: true
    )
    private let skipButton = StudioPillButton(
        title: "", style: .neutral, palette: .current,
        height: 29, horizontalPadding: 13, cornerRadius: 7, fontSize: 12, centered: true
    )
    private let fixAllButton = StudioPillButton(
        title: "", style: .green, palette: .current,
        height: 29, horizontalPadding: 13, cornerRadius: 7, fontSize: 12, centered: true
    )
    private let reassignDivider = StudioBrand.makeDivider()
    private let reassignHeaderLabel = NSTextField(labelWithString: "")
    private var elementButtons: [StudioPillButton] = []

    // Footer
    private let footerDivider = StudioBrand.makeDivider()
    private let undoHintLabel = NSTextField(labelWithString: "")
    private let closeButton = StudioPillButton(
        title: "", style: .subtle, palette: .current,
        height: 28, horizontalPadding: 14, cornerRadius: 7, fontSize: 12, centered: true
    )

    var isVisible: Bool {
        panel?.isVisible ?? false
    }

    var activeIssues: [FormatIssue] {
        allIssues.filter { !skippedKeys.contains(skipKey(for: $0)) }
    }

    var currentIssue: FormatIssue? {
        let list = activeIssues
        guard list.indices.contains(currentIssueIndex) else { return list.first }
        return list[currentIssueIndex]
    }

    func show(
        from parent: NSWindow,
        editor: ScreenplayTextView,
        warmPaper: Bool,
        onClose: (() -> Void)? = nil
    ) {
        self.parentWindow = parent
        self.editor = editor
        self.lang = AppLanguage.current
        self.warmPaper = warmPaper
        self.palette = .current
        self.onCloseHandler = onClose

        if let existing = panel {
            applyAppTheme()
            applyLocalization(lang)
            rescan(highlightFirst: true)
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let width: CGFloat = 448
        let height: CGFloat = 468
        let win = FormatAssistantPanel(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
            styleMask: [.titled, .closable, .utilityWindow],
            backing: .buffered,
            defer: false
        )
        win.isFloatingPanel = true
        win.hidesOnDeactivate = false
        win.isReleasedWhenClosed = false
        win.delegate = self
        win.onCancel = { [weak self] in self?.closePanel() }
        win.onQuickElementKey = { [weak self] type in
            self?.reassignCurrentIssue(to: type) ?? false
        }
        self.panel = win

        buildLayout(in: win, width: width, height: height)
        positionPanel(win, relativeTo: parent)
        NotificationCenter.default.removeObserver(self, name: .studioThemeDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(handleThemeChanged), name: .studioThemeDidChange, object: nil)
        applyAppTheme()
        applyLocalization(lang)

        skippedKeys.removeAll()
        lastStatusMessage = nil
        rescan(highlightFirst: true)
        win.makeKeyAndOrderFront(nil)
    }

    func closePanel() {
        guard let panel else { return }
        panel.orderOut(nil)
        parentWindow?.makeKeyAndOrderFront(nil)
        if let editor {
            parentWindow?.makeFirstResponder(editor)
        }
        onCloseHandler?()
    }

    func windowWillClose(_ notification: Notification) {
        if let editor {
            parentWindow?.makeFirstResponder(editor)
        }
        onCloseHandler?()
    }

    @objc private func handleThemeChanged() {
        applyAppTheme()
    }

    func applyPaperMode(warm: Bool) {
        self.warmPaper = warm
        applyAppTheme()
    }

    func applyAppTheme() {
        self.palette = .current
        guard let panel else { return }
        panel.appearance = AppThemeMode.current.nsAppearance
        panel.contentView?.layer?.backgroundColor = palette.windowBg.cgColor

        titleLabel.textColor = palette.primaryText
        subtitleLabel.textColor = palette.secondaryText

        for card in [quickCard, reviewCard] {
            card.layer?.backgroundColor = palette.surfaceBg.cgColor
            card.layer?.borderColor = palette.borderColor.cgColor
        }
        excerptBox.layer?.backgroundColor = palette.cardBg.cgColor
        excerptBox.layer?.borderColor = palette.borderColor.cgColor

        for header in [quickSectionLabel, reviewSectionLabel, reassignHeaderLabel] {
            header.textColor = palette.secondaryText
        }
        for divider in [reviewDivider, reassignDivider, footerDivider] {
            divider.layer?.backgroundColor = palette.borderColor.cgColor
        }

        issueDescriptionLabel.textColor = palette.primaryText
        excerptMetaLabel.textColor = palette.secondaryText
        excerptTextLabel.textColor = palette.primaryText
        cleanStateLabel.textColor = palette.secondaryText
        cleanCheckIcon.contentTintColor = palette.success
        undoHintLabel.textColor = palette.secondaryText
        rescanButton.refreshTheme(palette)

        for button in [reformatSelectionButton, reformatEpisodeButton, reviewSkippedButton, fixButton, skipButton, fixAllButton, closeButton] + elementButtons {
            button.palette = palette
        }
        updateStatusLabelStyle()
        updateUI()
    }

    func applyLocalization(_ newLang: AppLanguage) {
        self.lang = newLang
        guard let panel else { return }
        let mode = editor?.adapter.document.layoutMode ?? .screenplayA4

        panel.title = AppStrings.formatAssistantTitle(newLang)
        titleLabel.stringValue = AppStrings.formatAssistantTitle(newLang)
        subtitleLabel.stringValue = AppStrings.formatAssistantSubtitle(newLang)

        quickSectionLabel.stringValue = AppStrings.formatAssistantQuickSection(newLang)
        reformatSelectionButton.title = AppStrings.formatAssistantReformatSelection(newLang)
        reformatEpisodeButton.title = AppStrings.formatAssistantReformatEpisode(newLang)

        reviewSectionLabel.stringValue = AppStrings.formatAssistantReviewSection(newLang)
        rescanButton.toolTip = AppStrings.formatAssistantRescanTooltip(newLang)
        cleanStateLabel.stringValue = mode.isLiterary
            ? AppStrings.formatAssistantLiteraryNotice(newLang)
            : AppStrings.formatAssistantNoIssues(newLang)
        reviewSkippedButton.title = AppStrings.formatAssistantReviewSkippedButton(newLang)

        fixButton.title = AppStrings.formatAssistantFixButton(newLang)
        skipButton.title = AppStrings.formatAssistantSkipButton(newLang)
        fixAllButton.title = AppStrings.formatAssistantFixAllButton(newLang)
        reassignHeaderLabel.stringValue = AppStrings.formatAssistantReassignHeader(newLang)

        let elementNames = AppStrings.formatElements(newLang, layoutMode: mode)
        for (idx, button) in elementButtons.enumerated() where elementNames.indices.contains(idx) {
            button.title = elementNames[idx]
        }

        undoHintLabel.stringValue = AppStrings.formatAssistantUndoHint(newLang)
        closeButton.title = AppStrings.aboutCloseButton(newLang)
        updateUI()
    }

    func selectionDidChange() {
        guard panel != nil else { return }
        updateReformatButtonsState()
    }

    func documentDidChange() {
        guard panel != nil, panel?.isVisible == true else { return }
        applyLocalization(lang)
        rescan(highlightFirst: false)
    }

    // MARK: - Actions (also testable programmatically)

    @discardableResult
    func reformatSelectionAction() -> Int {
        guard let editor else { return 0 }
        guard !editor.adapter.document.layoutMode.isLiterary else {
            lastStatusMessage = (AppStrings.formatAssistantLiteraryNotice(lang), false)
            updateStatusLabelStyle()
            return 0
        }
        let count = editor.adapter.reformatSelection()
        if count > 0 {
            lastStatusMessage = (AppStrings.formatAssistantReformattedCount(count, lang), true)
        } else {
            lastStatusMessage = (AppStrings.formatAssistantAlreadyClean(lang), false)
        }
        skippedKeys.removeAll()
        rescan(highlightFirst: false)
        updateStatusLabelStyle()
        return count
    }

    @discardableResult
    func reformatEpisodeAction() -> Int {
        guard let editor else { return 0 }
        guard !editor.adapter.document.layoutMode.isLiterary else {
            lastStatusMessage = (AppStrings.formatAssistantLiteraryNotice(lang), false)
            updateStatusLabelStyle()
            return 0
        }
        let count = editor.adapter.reformatActiveEpisode()
        if count > 0 {
            lastStatusMessage = (AppStrings.formatAssistantReformattedCount(count, lang), true)
        } else {
            lastStatusMessage = (AppStrings.formatAssistantAlreadyClean(lang), false)
        }
        skippedKeys.removeAll()
        rescan(highlightFirst: false)
        updateStatusLabelStyle()
        return count
    }

    @discardableResult
    func fixCurrentIssueAction() -> Bool {
        guard let editor, let issue = currentIssue else { return false }
        let ok = editor.adapter.fixFormatIssue(issue)
        if ok {
            lastStatusMessage = (AppStrings.formatAssistantFixedCount(1, lang), true)
            rescan(highlightFirst: true)
            updateStatusLabelStyle()
        }
        return ok
    }

    func skipCurrentIssueAction() {
        guard let issue = currentIssue else { return }
        skippedKeys.insert(skipKey(for: issue))
        let list = activeIssues
        if currentIssueIndex >= list.count {
            currentIssueIndex = 0
        }
        updateUI()
        highlightCurrentIssue()
    }

    @discardableResult
    func fixAllIssuesAction() -> Int {
        guard let editor else { return 0 }
        guard !editor.adapter.document.layoutMode.isLiterary else { return 0 }
        let count = editor.adapter.fixAllFormatIssues()
        if count > 0 {
            lastStatusMessage = (AppStrings.formatAssistantFixedCount(count, lang), true)
            skippedKeys.removeAll()
        }
        rescan(highlightFirst: false)
        updateStatusLabelStyle()
        return count
    }

    @discardableResult
    func reassignCurrentIssue(to type: ElementType) -> Bool {
        guard let editor, let issue = currentIssue else { return false }
        let ok = editor.adapter.reassignParagraph(at: issue.paragraphIndex, to: type)
        if ok {
            lastStatusMessage = (AppStrings.formatAssistantFixedCount(1, lang), true)
            rescan(highlightFirst: true)
            updateStatusLabelStyle()
        }
        return ok
    }

    @objc private func rescanAction() {
        skippedKeys.removeAll()
        currentIssueIndex = 0
        rescan(highlightFirst: true)
    }

    func rescan(highlightFirst: Bool) {
        guard let editor else {
            allIssues = []
            updateUI()
            return
        }
        if editor.adapter.document.layoutMode.isLiterary {
            allIssues = []
        } else {
            allIssues = SmartScreenplayParser.diagnose(paragraphs: editor.adapter.activeEpisodeParagraphs())
        }
        let validKeys = Set(allIssues.map { skipKey(for: $0) })
        skippedKeys = skippedKeys.intersection(validKeys)

        let list = activeIssues
        if list.isEmpty {
            currentIssueIndex = 0
        } else if currentIssueIndex >= list.count {
            currentIssueIndex = list.count - 1
        }
        updateUI()
        if highlightFirst {
            highlightCurrentIssue()
        }
    }

    // MARK: - Layout Construction

    private func buildLayout(in window: NSPanel, width: CGFloat, height: CGFloat) {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        root.wantsLayer = true
        window.contentView = root

        titleLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        subtitleLabel.font = .systemFont(ofSize: 11.5, weight: .regular)
        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false

        // Card 1: Quick Reformat
        styleCard(quickCard)
        quickSectionLabel.font = .systemFont(ofSize: 10, weight: .semibold)
        quickSectionLabel.translatesAutoresizingMaskIntoConstraints = false

        reformatSelectionButton.onClick = { [weak self] in _ = self?.reformatSelectionAction() }
        reformatEpisodeButton.onClick = { [weak self] in _ = self?.reformatEpisodeAction() }

        let quickRow = NSStackView(views: [reformatSelectionButton, reformatEpisodeButton])
        quickRow.orientation = .horizontal
        quickRow.distribution = .fillEqually
        quickRow.spacing = 8
        quickRow.translatesAutoresizingMaskIntoConstraints = false

        quickStatusLabel.font = .systemFont(ofSize: 11, weight: .medium)
        quickStatusLabel.lineBreakMode = .byTruncatingTail
        quickStatusLabel.translatesAutoresizingMaskIntoConstraints = false

        for v in [quickSectionLabel, quickRow, quickStatusLabel] {
            quickCard.addSubview(v)
        }

        // Card 2: Format Assistant
        styleCard(reviewCard)
        reviewSectionLabel.font = .systemFont(ofSize: 10, weight: .semibold)
        reviewSectionLabel.translatesAutoresizingMaskIntoConstraints = false

        issueCountBadge.font = .monospacedDigitSystemFont(ofSize: 10.5, weight: .semibold)
        issueCountBadge.alignment = .right
        issueCountBadge.translatesAutoresizingMaskIntoConstraints = false

        // Clean state
        let checkCfg = NSImage.SymbolConfiguration(pointSize: 22, weight: .medium)
        cleanCheckIcon.image = NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(checkCfg)
        cleanCheckIcon.translatesAutoresizingMaskIntoConstraints = false

        cleanStateLabel.font = .systemFont(ofSize: 12.5, weight: .medium)
        cleanStateLabel.alignment = .center
        cleanStateLabel.translatesAutoresizingMaskIntoConstraints = false

        reviewSkippedButton.onClick = { [weak self] in self?.rescanAction() }

        cleanStateStack.orientation = .vertical
        cleanStateStack.alignment = .centerX
        cleanStateStack.spacing = 8
        cleanStateStack.addArrangedSubview(cleanCheckIcon)
        cleanStateStack.addArrangedSubview(cleanStateLabel)
        cleanStateStack.addArrangedSubview(reviewSkippedButton)
        cleanStateStack.translatesAutoresizingMaskIntoConstraints = false

        // Issue container
        issueContainer.translatesAutoresizingMaskIntoConstraints = false

        issueDot.wantsLayer = true
        issueDot.layer?.cornerRadius = 3.5
        issueDot.translatesAutoresizingMaskIntoConstraints = false

        issueDescriptionLabel.font = .systemFont(ofSize: 12, weight: .medium)
        issueDescriptionLabel.maximumNumberOfLines = 2
        issueDescriptionLabel.translatesAutoresizingMaskIntoConstraints = false

        excerptBox.wantsLayer = true
        excerptBox.layer?.cornerRadius = 7
        excerptBox.layer?.borderWidth = 1
        excerptBox.translatesAutoresizingMaskIntoConstraints = false

        excerptMetaLabel.font = .systemFont(ofSize: 10.5, weight: .medium)
        excerptMetaLabel.lineBreakMode = .byTruncatingTail
        excerptMetaLabel.translatesAutoresizingMaskIntoConstraints = false

        excerptTextLabel.font = .monospacedSystemFont(ofSize: 11.5, weight: .regular)
        excerptTextLabel.maximumNumberOfLines = 2
        excerptTextLabel.lineBreakMode = .byTruncatingTail
        excerptTextLabel.translatesAutoresizingMaskIntoConstraints = false

        excerptBox.addSubview(excerptMetaLabel)
        excerptBox.addSubview(excerptTextLabel)

        fixButton.onClick = { [weak self] in _ = self?.fixCurrentIssueAction() }
        skipButton.onClick = { [weak self] in self?.skipCurrentIssueAction() }
        fixAllButton.onClick = { [weak self] in _ = self?.fixAllIssuesAction() }

        let actionRow = NSStackView(views: [fixButton, skipButton, fixAllButton])
        actionRow.orientation = .horizontal
        actionRow.distribution = .fillEqually
        actionRow.spacing = 7
        actionRow.translatesAutoresizingMaskIntoConstraints = false

        reassignHeaderLabel.font = .systemFont(ofSize: 9.5, weight: .semibold)
        reassignHeaderLabel.translatesAutoresizingMaskIntoConstraints = false

        elementButtons = ElementType.allCases.enumerated().map { index, type in
            let btn = StudioPillButton(
                title: "",
                shortcut: "\(index + 1)",
                style: .subtle,
                palette: palette,
                height: 26,
                horizontalPadding: 9,
                iconGap: 4,
                cornerRadius: 6,
                fontSize: 11,
                expandsContent: true
            )
            btn.onClick = { [weak self] in _ = self?.reassignCurrentIssue(to: type) }
            return btn
        }

        let elemRow1 = NSStackView(views: Array(elementButtons.prefix(3)))
        elemRow1.orientation = .horizontal
        elemRow1.distribution = .fillEqually
        elemRow1.spacing = 6
        elemRow1.translatesAutoresizingMaskIntoConstraints = false

        let elemRow2 = NSStackView(views: Array(elementButtons.dropFirst(3)))
        elemRow2.orientation = .horizontal
        elemRow2.distribution = .fillEqually
        elemRow2.spacing = 6
        elemRow2.translatesAutoresizingMaskIntoConstraints = false

        for v in [issueDot, issueDescriptionLabel, excerptBox, actionRow, reassignDivider, reassignHeaderLabel, elemRow1, elemRow2] {
            issueContainer.addSubview(v)
        }

        for v in [reviewSectionLabel, issueCountBadge, rescanButton, reviewDivider, cleanStateStack, issueContainer] {
            reviewCard.addSubview(v)
        }

        undoHintLabel.font = .systemFont(ofSize: 10.5, weight: .regular)
        undoHintLabel.translatesAutoresizingMaskIntoConstraints = false
        closeButton.onClick = { [weak self] in self?.closePanel() }

        for v in [titleLabel, subtitleLabel, quickCard, reviewCard, footerDivider, undoHintLabel, closeButton] {
            root.addSubview(v)
        }

        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: root.topAnchor, constant: 16),
            titleLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 18),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: root.trailingAnchor, constant: -18),

            subtitleLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 2),
            subtitleLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 18),
            subtitleLabel.trailingAnchor.constraint(lessThanOrEqualTo: root.trailingAnchor, constant: -18),

            // Card 1: Quick Reformat
            quickCard.topAnchor.constraint(equalTo: subtitleLabel.bottomAnchor, constant: 12),
            quickCard.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 18),
            quickCard.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -18),

            quickSectionLabel.topAnchor.constraint(equalTo: quickCard.topAnchor, constant: 10),
            quickSectionLabel.leadingAnchor.constraint(equalTo: quickCard.leadingAnchor, constant: 12),

            quickRow.topAnchor.constraint(equalTo: quickSectionLabel.bottomAnchor, constant: 8),
            quickRow.leadingAnchor.constraint(equalTo: quickCard.leadingAnchor, constant: 12),
            quickRow.trailingAnchor.constraint(equalTo: quickCard.trailingAnchor, constant: -12),

            quickStatusLabel.topAnchor.constraint(equalTo: quickRow.bottomAnchor, constant: 7),
            quickStatusLabel.leadingAnchor.constraint(equalTo: quickCard.leadingAnchor, constant: 12),
            quickStatusLabel.trailingAnchor.constraint(equalTo: quickCard.trailingAnchor, constant: -12),
            quickStatusLabel.bottomAnchor.constraint(equalTo: quickCard.bottomAnchor, constant: -9),

            // Card 2: Format Assistant
            reviewCard.topAnchor.constraint(equalTo: quickCard.bottomAnchor, constant: 12),
            reviewCard.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 18),
            reviewCard.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -18),
            reviewCard.bottomAnchor.constraint(equalTo: footerDivider.topAnchor, constant: -14),

            reviewSectionLabel.topAnchor.constraint(equalTo: reviewCard.topAnchor, constant: 10),
            reviewSectionLabel.leadingAnchor.constraint(equalTo: reviewCard.leadingAnchor, constant: 12),

            rescanButton.trailingAnchor.constraint(equalTo: reviewCard.trailingAnchor, constant: -10),
            rescanButton.centerYAnchor.constraint(equalTo: reviewSectionLabel.centerYAnchor),
            rescanButton.widthAnchor.constraint(equalToConstant: 22),
            rescanButton.heightAnchor.constraint(equalToConstant: 22),

            issueCountBadge.trailingAnchor.constraint(equalTo: rescanButton.leadingAnchor, constant: -6),
            issueCountBadge.centerYAnchor.constraint(equalTo: reviewSectionLabel.centerYAnchor),

            reviewDivider.topAnchor.constraint(equalTo: reviewSectionLabel.bottomAnchor, constant: 9),
            reviewDivider.leadingAnchor.constraint(equalTo: reviewCard.leadingAnchor),
            reviewDivider.trailingAnchor.constraint(equalTo: reviewCard.trailingAnchor),

            cleanStateStack.centerXAnchor.constraint(equalTo: reviewCard.centerXAnchor),
            cleanStateStack.centerYAnchor.constraint(equalTo: reviewCard.centerYAnchor, constant: 16),
            cleanStateStack.leadingAnchor.constraint(greaterThanOrEqualTo: reviewCard.leadingAnchor, constant: 20),
            cleanStateStack.trailingAnchor.constraint(lessThanOrEqualTo: reviewCard.trailingAnchor, constant: -20),

            issueContainer.topAnchor.constraint(equalTo: reviewDivider.bottomAnchor, constant: 10),
            issueContainer.leadingAnchor.constraint(equalTo: reviewCard.leadingAnchor, constant: 12),
            issueContainer.trailingAnchor.constraint(equalTo: reviewCard.trailingAnchor, constant: -12),
            issueContainer.bottomAnchor.constraint(equalTo: reviewCard.bottomAnchor, constant: -12),

            issueDot.topAnchor.constraint(equalTo: issueContainer.topAnchor, constant: 5),
            issueDot.leadingAnchor.constraint(equalTo: issueContainer.leadingAnchor),
            issueDot.widthAnchor.constraint(equalToConstant: 7),
            issueDot.heightAnchor.constraint(equalToConstant: 7),

            issueDescriptionLabel.topAnchor.constraint(equalTo: issueContainer.topAnchor),
            issueDescriptionLabel.leadingAnchor.constraint(equalTo: issueDot.trailingAnchor, constant: 7),
            issueDescriptionLabel.trailingAnchor.constraint(equalTo: issueContainer.trailingAnchor),

            excerptBox.topAnchor.constraint(equalTo: issueDescriptionLabel.bottomAnchor, constant: 8),
            excerptBox.leadingAnchor.constraint(equalTo: issueContainer.leadingAnchor),
            excerptBox.trailingAnchor.constraint(equalTo: issueContainer.trailingAnchor),

            excerptMetaLabel.topAnchor.constraint(equalTo: excerptBox.topAnchor, constant: 7),
            excerptMetaLabel.leadingAnchor.constraint(equalTo: excerptBox.leadingAnchor, constant: 10),
            excerptMetaLabel.trailingAnchor.constraint(equalTo: excerptBox.trailingAnchor, constant: -10),

            excerptTextLabel.topAnchor.constraint(equalTo: excerptMetaLabel.bottomAnchor, constant: 4),
            excerptTextLabel.leadingAnchor.constraint(equalTo: excerptBox.leadingAnchor, constant: 10),
            excerptTextLabel.trailingAnchor.constraint(equalTo: excerptBox.trailingAnchor, constant: -10),
            excerptTextLabel.bottomAnchor.constraint(equalTo: excerptBox.bottomAnchor, constant: -8),

            actionRow.topAnchor.constraint(equalTo: excerptBox.bottomAnchor, constant: 10),
            actionRow.leadingAnchor.constraint(equalTo: issueContainer.leadingAnchor),
            actionRow.trailingAnchor.constraint(equalTo: issueContainer.trailingAnchor),

            reassignDivider.topAnchor.constraint(equalTo: actionRow.bottomAnchor, constant: 11),
            reassignDivider.leadingAnchor.constraint(equalTo: issueContainer.leadingAnchor),
            reassignDivider.trailingAnchor.constraint(equalTo: issueContainer.trailingAnchor),

            reassignHeaderLabel.topAnchor.constraint(equalTo: reassignDivider.bottomAnchor, constant: 9),
            reassignHeaderLabel.leadingAnchor.constraint(equalTo: issueContainer.leadingAnchor),

            elemRow1.topAnchor.constraint(equalTo: reassignHeaderLabel.bottomAnchor, constant: 6),
            elemRow1.leadingAnchor.constraint(equalTo: issueContainer.leadingAnchor),
            elemRow1.trailingAnchor.constraint(equalTo: issueContainer.trailingAnchor),

            elemRow2.topAnchor.constraint(equalTo: elemRow1.bottomAnchor, constant: 6),
            elemRow2.leadingAnchor.constraint(equalTo: issueContainer.leadingAnchor),
            elemRow2.trailingAnchor.constraint(equalTo: issueContainer.trailingAnchor),

            // Footer
            footerDivider.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            footerDivider.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            footerDivider.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -46),

            undoHintLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 18),
            undoHintLabel.centerYAnchor.constraint(equalTo: root.bottomAnchor, constant: -23),

            closeButton.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -18),
            closeButton.centerYAnchor.constraint(equalTo: root.bottomAnchor, constant: -23)
        ])
    }

    private func styleCard(_ card: NSView) {
        card.wantsLayer = true
        card.layer?.cornerRadius = StudioBrand.radiusCard
        card.layer?.borderWidth = 1
        card.translatesAutoresizingMaskIntoConstraints = false
    }

    private func positionPanel(_ panel: NSPanel, relativeTo parent: NSWindow) {
        let parentFrame = parent.frame
        let size = panel.frame.size
        var origin = NSPoint(
            x: parentFrame.maxX - size.width - 24,
            y: parentFrame.maxY - size.height - 76
        )
        if let visible = parent.screen?.visibleFrame {
            origin.x = max(visible.minX + 12, min(origin.x, visible.maxX - size.width - 12))
            origin.y = max(visible.minY + 12, min(origin.y, visible.maxY - size.height - 12))
        }
        panel.setFrameOrigin(origin)
    }

    private func updateReformatButtonsState() {
        let isLiterary = editor?.adapter.document.layoutMode.isLiterary ?? false
        let hasSelection = (editor?.selectedRange().length ?? 0) > 0
        reformatSelectionButton.isEnabled = !isLiterary && hasSelection
        reformatEpisodeButton.isEnabled = !isLiterary
    }

    private func updateStatusLabelStyle() {
        if let msg = lastStatusMessage {
            quickStatusLabel.stringValue = msg.text
            quickStatusLabel.textColor = msg.isSuccess ? palette.success : palette.secondaryText
        } else {
            let isLiterary = editor?.adapter.document.layoutMode.isLiterary ?? false
            quickStatusLabel.stringValue = isLiterary ? AppStrings.formatAssistantLiteraryNotice(lang) : " "
            quickStatusLabel.textColor = palette.secondaryText
        }
    }

    private func updateUI() {
        updateReformatButtonsState()
        updateStatusLabelStyle()

        let list = activeIssues
        let mode = editor?.adapter.document.layoutMode ?? .screenplayA4

        if list.isEmpty {
            issueContainer.isHidden = true
            cleanStateStack.isHidden = false
            reviewSkippedButton.isHidden = skippedKeys.isEmpty
            issueCountBadge.stringValue = mode.isLiterary ? "" : AppStrings.formatAssistantIssuesCount(0, lang)
            issueCountBadge.textColor = palette.success
            return
        }

        cleanStateStack.isHidden = true
        issueContainer.isHidden = false
        let safeIndex = min(currentIssueIndex, list.count - 1)
        currentIssueIndex = safeIndex
        let issue = list[safeIndex]

        issueCountBadge.stringValue = "\(safeIndex + 1) / \(list.count) · \(AppStrings.formatAssistantIssuesCount(list.count, lang))"
        issueCountBadge.textColor = palette.accent

        let isCritical = issue.kind == .redundantEmptyParagraph || issue.kind == .orphanDialogue || issue.kind == .orphanParenthetical
        issueDot.layer?.backgroundColor = (isCritical ? palette.critical : palette.accent).cgColor
        issueDescriptionLabel.stringValue = AppStrings.formatIssueDescription(issue.kind, lang)

        let elementNames = AppStrings.formatElements(lang, layoutMode: mode)
        let currentTypeIdx = ElementType.allCases.firstIndex(of: issue.elementType) ?? 1
        let currentTypeName = elementNames.indices.contains(currentTypeIdx) ? elementNames[currentTypeIdx] : issue.elementType.rawValue

        let suggestionLabel: String
        if issue.removesParagraph {
            suggestionLabel = AppStrings.formatAssistantRemoveSuggestion(lang)
        } else if issue.kind == .strayWhitespace {
            suggestionLabel = AppStrings.formatAssistantTrimSuggestion(lang)
        } else if let suggested = issue.suggestedType,
                  let idx = ElementType.allCases.firstIndex(of: suggested),
                  elementNames.indices.contains(idx) {
            suggestionLabel = elementNames[idx]
        } else {
            suggestionLabel = currentTypeName
        }

        excerptMetaLabel.stringValue = "#\(issue.paragraphIndex + 1)  ·  \(currentTypeName)  →  \(suggestionLabel)"
        if issue.excerpt.isEmpty {
            excerptTextLabel.stringValue = AppStrings.formatAssistantEmptyParagraphLabel(lang)
            excerptTextLabel.textColor = palette.mutedText
        } else {
            // Make leading/trailing spaces subtly visible using middle dots when flagging stray whitespace.
            if issue.kind == .strayWhitespace {
                excerptTextLabel.stringValue = visualizeEdgeSpaces(issue.excerpt)
            } else {
                excerptTextLabel.stringValue = issue.excerpt
            }
            excerptTextLabel.textColor = palette.primaryText
        }

        for (idx, btn) in elementButtons.enumerated() {
            let isCurrent = ElementType.allCases[idx] == issue.elementType
            btn.style = isCurrent ? .accent : .subtle
        }
    }

    private func highlightCurrentIssue() {
        guard let editor, let issue = currentIssue else { return }
        editor.adapter.selectAndHighlightParagraph(at: issue.paragraphIndex)
    }

    private func skipKey(for issue: FormatIssue) -> String {
        "\(issue.elementID.uuidString)-\(issue.kind)"
    }

    private func visualizeEdgeSpaces(_ text: String) -> String {
        let leadingCount = text.prefix(while: { $0 == " " || $0 == "\t" }).count
        let withoutLeading = String(text.dropFirst(leadingCount))
        let trailingCount = withoutLeading.reversed().prefix(while: { $0 == " " || $0 == "\t" }).count
        let core = String(withoutLeading.dropLast(trailingCount))
        let leadMarker = String(repeating: "·", count: min(leadingCount, 8)) + (leadingCount > 8 ? "…" : "")
        let trailMarker = String(repeating: "·", count: min(trailingCount, 8)) + (trailingCount > 8 ? "…" : "")
        return leadMarker + core + trailMarker
    }
}
