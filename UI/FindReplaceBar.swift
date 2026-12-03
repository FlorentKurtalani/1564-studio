import AppKit

@MainActor
final class FindReplaceBar: NSView, NSTextFieldDelegate {
    static let collapsedHeight: CGFloat = 38
    static let expandedHeight: CGFloat = 72

    weak var editor: ScreenplayTextView?
    var onClose: (() -> Void)?
    var onHeightChange: ((CGFloat) -> Void)?

    private(set) var isReplaceExpanded = false
    private(set) var caseSensitive = false
    private(set) var matches: [NSRange] = []
    private(set) var activeMatchIndex: Int?

    private lazy var toggleReplaceButton = StudioHoverIconButton(
        symbolName: "chevron.right", pointSize: 10, weight: .medium,
        palette: .current,
        target: self, action: #selector(toggleReplaceRow)
    )
    private let searchField = StudioTextField(palette: .current, fontSize: 12.5, horizontalInset: 8)
    private let countLabel = NSTextField(labelWithString: "")
    private let caseButton = NSButton(title: "Aa", target: nil, action: nil)
    private lazy var prevButton = StudioHoverIconButton(
        symbolName: "chevron.up", pointSize: 11, weight: .medium,
        palette: .current,
        target: self, action: #selector(findPreviousAction)
    )
    private lazy var nextButton = StudioHoverIconButton(
        symbolName: "chevron.down", pointSize: 11, weight: .medium,
        palette: .current,
        target: self, action: #selector(findNextAction)
    )
    private lazy var closeButton = StudioHoverIconButton(
        symbolName: "xmark", pointSize: 11, weight: .medium,
        palette: .current,
        target: self, action: #selector(closeAction)
    )

    private let divider = StudioBrand.makeDivider()
    private let replaceRow = NSView()
    private let replaceField = StudioTextField(palette: .current, fontSize: 12.5, horizontalInset: 8)
    private lazy var replaceButton = StudioPillButton(
        title: "", style: .neutral, palette: .current, height: 24,
        horizontalPadding: 11, cornerRadius: 5, fontSize: 11.5, centered: true
    )
    private lazy var replaceAllButton = StudioPillButton(
        title: "", style: .neutral, palette: .current, height: 24,
        horizontalPadding: 11, cornerRadius: 5, fontSize: 11.5, centered: true
    )

    private var highlightedRanges: [NSRange] = []
    private var warmPaper = false
    private var matchesEpisodeID: UUID?
    private var matchesRevision: UInt64?
    private var matchesQuery = ""
    private var matchesCaseSensitive = false

    var preferredHeight: CGFloat {
        isReplaceExpanded ? Self.expandedHeight : Self.collapsedHeight
    }

    var query: String {
        get { searchField.stringValue }
        set {
            searchField.stringValue = newValue
            refreshMatches(selectNearest: true)
        }
    }

    var replacementText: String {
        get { replaceField.stringValue }
        set { replaceField.stringValue = newValue }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        addSubview(divider)

        let findRow = NSView()
        findRow.translatesAutoresizingMaskIntoConstraints = false
        addSubview(findRow)

        replaceRow.translatesAutoresizingMaskIntoConstraints = false
        replaceRow.isHidden = true
        addSubview(replaceRow)

        searchField.delegate = self
        replaceField.delegate = self

        countLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        countLabel.textColor = StudioBrand.textMuted
        countLabel.alignment = .right
        countLabel.translatesAutoresizingMaskIntoConstraints = false

        caseButton.target = self
        caseButton.action = #selector(toggleCaseSensitive)
        caseButton.isBordered = false
        caseButton.focusRingType = .none
        caseButton.font = .systemFont(ofSize: 11, weight: .semibold)
        caseButton.wantsLayer = true
        caseButton.layer?.cornerRadius = 5
        caseButton.layer?.borderWidth = 1
        caseButton.translatesAutoresizingMaskIntoConstraints = false
        updateCaseButtonAppearance()

        replaceButton.onClick = { [weak self] in self?.replaceCurrentAction() }
        replaceAllButton.onClick = { [weak self] in self?.replaceAllAction() }

        for v in [toggleReplaceButton, searchField, countLabel, caseButton, prevButton, nextButton, closeButton] {
            findRow.addSubview(v)
        }
        for v in [replaceField, replaceButton, replaceAllButton] {
            replaceRow.addSubview(v)
        }

        NSLayoutConstraint.activate([
            divider.leadingAnchor.constraint(equalTo: leadingAnchor),
            divider.trailingAnchor.constraint(equalTo: trailingAnchor),
            divider.bottomAnchor.constraint(equalTo: bottomAnchor),

            findRow.topAnchor.constraint(equalTo: topAnchor),
            findRow.leadingAnchor.constraint(equalTo: leadingAnchor),
            findRow.trailingAnchor.constraint(equalTo: trailingAnchor),
            findRow.heightAnchor.constraint(equalToConstant: Self.collapsedHeight),

            toggleReplaceButton.leadingAnchor.constraint(equalTo: findRow.leadingAnchor, constant: 12),
            toggleReplaceButton.centerYAnchor.constraint(equalTo: findRow.centerYAnchor),
            toggleReplaceButton.widthAnchor.constraint(equalToConstant: 22),
            toggleReplaceButton.heightAnchor.constraint(equalToConstant: 22),

            searchField.leadingAnchor.constraint(equalTo: toggleReplaceButton.trailingAnchor, constant: 6),
            searchField.centerYAnchor.constraint(equalTo: findRow.centerYAnchor),
            searchField.heightAnchor.constraint(equalToConstant: 24),
            searchField.widthAnchor.constraint(greaterThanOrEqualToConstant: 210),
            searchField.widthAnchor.constraint(lessThanOrEqualToConstant: 340),

            countLabel.leadingAnchor.constraint(equalTo: searchField.trailingAnchor, constant: 8),
            countLabel.centerYAnchor.constraint(equalTo: findRow.centerYAnchor),
            countLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 44),

            caseButton.leadingAnchor.constraint(equalTo: countLabel.trailingAnchor, constant: 8),
            caseButton.centerYAnchor.constraint(equalTo: findRow.centerYAnchor),
            caseButton.widthAnchor.constraint(equalToConstant: 28),
            caseButton.heightAnchor.constraint(equalToConstant: 22),

            prevButton.leadingAnchor.constraint(equalTo: caseButton.trailingAnchor, constant: 6),
            prevButton.centerYAnchor.constraint(equalTo: findRow.centerYAnchor),
            prevButton.widthAnchor.constraint(equalToConstant: 24),
            prevButton.heightAnchor.constraint(equalToConstant: 22),

            nextButton.leadingAnchor.constraint(equalTo: prevButton.trailingAnchor, constant: 2),
            nextButton.centerYAnchor.constraint(equalTo: findRow.centerYAnchor),
            nextButton.widthAnchor.constraint(equalToConstant: 24),
            nextButton.heightAnchor.constraint(equalToConstant: 22),

            closeButton.trailingAnchor.constraint(equalTo: findRow.trailingAnchor, constant: -14),
            closeButton.centerYAnchor.constraint(equalTo: findRow.centerYAnchor),
            closeButton.widthAnchor.constraint(equalToConstant: 22),
            closeButton.heightAnchor.constraint(equalToConstant: 22),
            nextButton.trailingAnchor.constraint(lessThanOrEqualTo: closeButton.leadingAnchor, constant: -10),

            replaceRow.topAnchor.constraint(equalTo: findRow.bottomAnchor),
            replaceRow.leadingAnchor.constraint(equalTo: leadingAnchor),
            replaceRow.trailingAnchor.constraint(equalTo: trailingAnchor),
            replaceRow.heightAnchor.constraint(equalToConstant: Self.expandedHeight - Self.collapsedHeight),

            replaceField.leadingAnchor.constraint(equalTo: searchField.leadingAnchor),
            replaceField.widthAnchor.constraint(equalTo: searchField.widthAnchor),
            replaceField.centerYAnchor.constraint(equalTo: replaceRow.centerYAnchor, constant: -2),
            replaceField.heightAnchor.constraint(equalToConstant: 24),

            replaceButton.leadingAnchor.constraint(equalTo: replaceField.trailingAnchor, constant: 8),
            replaceButton.centerYAnchor.constraint(equalTo: replaceField.centerYAnchor),

            replaceAllButton.leadingAnchor.constraint(equalTo: replaceButton.trailingAnchor, constant: 6),
            replaceAllButton.centerYAnchor.constraint(equalTo: replaceField.centerYAnchor)
        ])

        applyAppTheme()
        applyLocalization()
        updateNavigationButtons()
    }

    required init?(coder: NSCoder) { fatalError() }

    func applyAppTheme() {
        let palette = StudioSheetPalette.current
        layer?.backgroundColor = palette.surfaceBg.cgColor
        divider.layer?.backgroundColor = palette.borderColor.cgColor
        countLabel.textColor = palette.secondaryText
        searchField.palette = palette
        replaceField.palette = palette
        replaceButton.palette = palette
        replaceAllButton.palette = palette
        toggleReplaceButton.refreshTheme(palette)
        prevButton.refreshTheme(palette)
        nextButton.refreshTheme(palette)
        closeButton.refreshTheme(palette)
        updateCaseButtonAppearance()
    }

    private func updateCaseButtonAppearance() {
        let palette = StudioSheetPalette.current
        if caseSensitive {
            caseButton.contentTintColor = palette.accent
            caseButton.layer?.backgroundColor = palette.accent.withAlphaComponent(0.16).cgColor
            caseButton.layer?.borderColor = palette.accent.withAlphaComponent(0.38).cgColor
        } else {
            caseButton.contentTintColor = palette.secondaryText
            caseButton.layer?.backgroundColor = palette.cardBg.cgColor
            caseButton.layer?.borderColor = palette.borderColor.cgColor
        }
    }

    func applyLocalization(_ lang: AppLanguage = .current) {
        searchField.placeholderString = AppStrings.findPlaceholder(lang)
        replaceField.placeholderString = AppStrings.replacePlaceholder(lang)
        replaceButton.title = AppStrings.replaceButton(lang)
        replaceAllButton.title = AppStrings.replaceAllButton(lang)
        caseButton.toolTip = AppStrings.findCaseSensitiveTooltip(lang)
        prevButton.toolTip = AppStrings.findPreviousTooltip(lang)
        nextButton.toolTip = AppStrings.findNextTooltip(lang)
        toggleReplaceButton.toolTip = AppStrings.findToggleReplaceTooltip(lang)
        closeButton.toolTip = AppStrings.findCloseTooltip(lang)
    }

    func open(showReplace: Bool) {
        setReplaceExpanded(showReplace, notify: false)
        // Pre-fill from single-line editor selection if available.
        if let editor {
            let sel = editor.selectedRange()
            if sel.length > 0 && sel.length <= 160 {
                let selectedText = (editor.string as NSString).substring(with: sel)
                if !selectedText.contains("\n") && !selectedText.contains("\r") {
                    searchField.stringValue = selectedText
                }
            }
        }
        refreshMatches(selectNearest: true)
        focusSearchField()
    }

    func focusSearchField() {
        window?.makeFirstResponder(searchField)
        searchField.currentEditor()?.selectAll(nil)
    }

    func setReplaceExpanded(_ expanded: Bool, notify: Bool = true) {
        guard isReplaceExpanded != expanded else { return }
        isReplaceExpanded = expanded
        replaceRow.isHidden = !expanded
        let symbol = expanded ? "chevron.down" : "chevron.right"
        let config = NSImage.SymbolConfiguration(pointSize: 10, weight: .medium)
        toggleReplaceButton.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(config)
        if notify {
            onHeightChange?(preferredHeight)
        }
    }

    func setCaseSensitive(_ value: Bool) {
        guard caseSensitive != value else { return }
        caseSensitive = value
        updateCaseButtonAppearance()
        refreshMatches(selectNearest: true)
    }

    func documentDidChange() {
        guard !isHidden, !searchField.stringValue.isEmpty else {
            invalidateMatches()
            return
        }
        refreshMatches(selectNearest: false)
    }

    func episodeDidChange() {
        clearHighlights()
        invalidateMatches()
        if !isHidden, !searchField.stringValue.isEmpty {
            refreshMatches(selectNearest: false)
        } else {
            updateCounterAndButtons()
        }
    }

    private func invalidateMatches() {
        matches = []
        activeMatchIndex = nil
        matchesEpisodeID = nil
        matchesRevision = nil
        matchesQuery = ""
    }

    private func isMatchStateStale(for editor: ScreenplayTextView, query: String) -> Bool {
        matchesEpisodeID != editor.adapter.activeEpisodeID
            || matchesRevision != editor.adapter.documentRevision
            || matchesQuery != query
            || matchesCaseSensitive != caseSensitive
    }

    private func rangeStillMatchesQuery(_ range: NSRange, query: String, in text: NSString) -> Bool {
        guard range.location >= 0, range.length > 0, NSMaxRange(range) <= text.length else {
            return false
        }
        let slice = text.substring(with: range).precomposedStringWithCanonicalMapping
        let normalizedQuery = query.precomposedStringWithCanonicalMapping
        let options: String.CompareOptions = caseSensitive ? [] : [.caseInsensitive]
        return slice.compare(normalizedQuery, options: options, locale: Locale(identifier: "en_US_POSIX")) == .orderedSame
    }

    func clearHighlights() {
        guard let layout = editor?.layoutManager, !highlightedRanges.isEmpty else {
            highlightedRanges.removeAll()
            return
        }
        let maxLen = editor?.textStorage?.length ?? 0
        for range in highlightedRanges where range.location < maxLen {
            let safe = NSRange(location: range.location, length: min(range.length, maxLen - range.location))
            if safe.length > 0 {
                layout.removeTemporaryAttribute(.backgroundColor, forCharacterRange: safe)
            }
        }
        highlightedRanges.removeAll()
    }

    func refreshMatches(selectNearest: Bool) {
        clearHighlights()
        guard let editor else {
            invalidateMatches()
            updateCounterAndButtons()
            return
        }
        let q = searchField.stringValue
        guard !q.isEmpty else {
            invalidateMatches()
            updateCounterAndButtons()
            return
        }
        matches = editor.adapter.findMatches(query: q, caseSensitive: caseSensitive)
        matchesEpisodeID = editor.adapter.activeEpisodeID
        matchesRevision = editor.adapter.documentRevision
        matchesQuery = q
        matchesCaseSensitive = caseSensitive
        if matches.isEmpty {
            activeMatchIndex = nil
        } else {
            let caret = editor.selectedRange().location
            if let exact = matches.firstIndex(where: { $0 == editor.selectedRange() }) {
                activeMatchIndex = exact
            } else if let next = matches.firstIndex(where: { $0.location >= caret }) {
                activeMatchIndex = next
            } else {
                activeMatchIndex = 0
            }
            if selectNearest, let idx = activeMatchIndex {
                selectMatch(at: idx)
            } else {
                applyHighlights()
            }
        }
        updateCounterAndButtons()
    }

    func setPaperMode(warm: Bool) {
        warmPaper = warm
        if !isHidden && !matches.isEmpty {
            applyHighlights()
        }
    }

    override func cancelOperation(_ sender: Any?) {
        closeAction()
    }

    private func applyHighlights() {
        clearHighlights()
        guard let editor, let layout = editor.layoutManager else { return }
        let maxLen = editor.textStorage?.length ?? 0
        let highlightAccent = StudioBrand.paperAccent(warmPaper: warmPaper)
        let passiveColor = highlightAccent.withAlphaComponent(warmPaper ? 0.22 : 0.24)
        let activeColor = highlightAccent.withAlphaComponent(warmPaper ? 0.45 : 0.46)
        for (idx, range) in matches.enumerated() where NSMaxRange(range) <= maxLen && range.length > 0 {
            layout.addTemporaryAttribute(.backgroundColor, value: idx == activeMatchIndex ? activeColor : passiveColor, forCharacterRange: range)
            highlightedRanges.append(range)
        }
    }

    private func selectMatch(at index: Int) {
        guard let editor, matches.indices.contains(index) else { return }
        activeMatchIndex = index
        let range = matches[index]
        let maxLen = editor.textStorage?.length ?? 0
        guard NSMaxRange(range) <= maxLen else { return }
        editor.setSelectedRange(range)
        editor.scrollRangeToVisible(range)
        applyHighlights()
        updateCounterAndButtons()
    }

    private func updateCounterAndButtons() {
        if searchField.stringValue.isEmpty {
            countLabel.stringValue = ""
        } else if matches.isEmpty {
            countLabel.stringValue = "0"
        } else {
            let current = (activeMatchIndex ?? 0) + 1
            countLabel.stringValue = "\(current) / \(matches.count)"
        }
        updateNavigationButtons()
    }

    private func updateNavigationButtons() {
        let hasMatches = !matches.isEmpty
        prevButton.isEnabled = hasMatches
        nextButton.isEnabled = hasMatches
        replaceButton.isEnabled = hasMatches
        replaceAllButton.isEnabled = hasMatches
        let alpha: CGFloat = hasMatches ? 1.0 : 0.4
        prevButton.alphaValue = alpha
        nextButton.alphaValue = alpha
    }

    // MARK: - Actions

    @objc func findNextAction() {
        guard let editor else { return }
        let q = searchField.stringValue
        if (matches.isEmpty || isMatchStateStale(for: editor, query: q)) && !q.isEmpty {
            refreshMatches(selectNearest: true)
            return
        }
        guard !matches.isEmpty else { return }
        let next = ((activeMatchIndex ?? -1) + 1) % matches.count
        selectMatch(at: next)
    }

    @objc func findPreviousAction() {
        guard let editor else { return }
        let q = searchField.stringValue
        if (matches.isEmpty || isMatchStateStale(for: editor, query: q)) && !q.isEmpty {
            refreshMatches(selectNearest: true)
            return
        }
        guard !matches.isEmpty else { return }
        let count = matches.count
        let prev = ((activeMatchIndex ?? 0) - 1 + count) % count
        selectMatch(at: prev)
    }

    @objc func replaceCurrentAction() {
        guard let editor, !searchField.stringValue.isEmpty else { return }
        let query = searchField.stringValue
        if matches.isEmpty || isMatchStateStale(for: editor, query: query) {
            refreshMatches(selectNearest: true)
            return
        }
        guard let idx = activeMatchIndex, matches.indices.contains(idx) else { return }
        let targetRange = matches[idx]
        guard rangeStillMatchesQuery(targetRange, query: query, in: editor.string as NSString) else {
            refreshMatches(selectNearest: true)
            return
        }
        let replacement = replaceField.stringValue
        guard let replacedRange = editor.adapter.replaceMatch(at: targetRange, with: replacement) else { return }
        // Re-scan matches and advance to the next match after the replaced span.
        clearHighlights()
        matches = editor.adapter.findMatches(query: query, caseSensitive: caseSensitive)
        matchesEpisodeID = editor.adapter.activeEpisodeID
        matchesRevision = editor.adapter.documentRevision
        matchesQuery = query
        matchesCaseSensitive = caseSensitive
        if matches.isEmpty {
            activeMatchIndex = nil
            updateCounterAndButtons()
        } else {
            let nextIdx = matches.firstIndex(where: { $0.location >= NSMaxRange(replacedRange) }) ?? 0
            selectMatch(at: nextIdx)
        }
    }

    @discardableResult
    @objc func replaceAllAction() -> Int {
        guard let editor, !searchField.stringValue.isEmpty else { return 0 }
        let count = editor.adapter.replaceAll(
            query: searchField.stringValue,
            with: replaceField.stringValue,
            caseSensitive: caseSensitive
        )
        refreshMatches(selectNearest: false)
        return count
    }

    @objc private func toggleReplaceRow() {
        setReplaceExpanded(!isReplaceExpanded, notify: true)
    }

    @objc private func toggleCaseSensitive() {
        setCaseSensitive(!caseSensitive)
    }

    @objc private func closeAction() {
        clearHighlights()
        onClose?()
    }

    // MARK: - NSTextFieldDelegate

    func controlTextDidChange(_ obj: Notification) {
        if (obj.object as? NSTextField) === searchField {
            refreshMatches(selectNearest: true)
        }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            closeAction()
            return true
        }
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            if control === searchField {
                let shift = NSApp.currentEvent?.modifierFlags.contains(.shift) ?? false
                if shift {
                    findPreviousAction()
                } else {
                    findNextAction()
                }
                return true
            }
            if control === replaceField {
                replaceCurrentAction()
                return true
            }
        }
        return false
    }
}
