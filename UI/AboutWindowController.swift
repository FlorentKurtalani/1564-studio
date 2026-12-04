import AppKit

@MainActor
private final class AboutPanelWindow: NSWindow {
    var onCancel: (() -> Void)?

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }
}

@MainActor
private final class LegalSheetPanel: NSPanel {
    var onCancel: (() -> Void)?

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }
}

@MainActor
private final class AboutLegalSheet: NSObject, NSWindowDelegate {
    enum Section: Int, CaseIterable {
        case privacy = 0
        case terms = 1
        case license = 2
    }

    private var panel: LegalSheetPanel?
    private weak var parentWindow: NSWindow?
    private var palette: StudioSheetPalette = .current
    private var lang: AppLanguage = .current
    private var onDismiss: (() -> Void)?

    private let sectionControl = NSSegmentedControl(labels: ["", "", ""], trackingMode: .selectOne, target: nil, action: nil)
    private let card = NSView()
    private let footerDivider = StudioBrand.makeDivider()
    private var closeButton: StudioPillButton?
    private let textView = NSTextView()

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    func show(
        from parent: NSWindow,
        initialSection: Section,
        palette: StudioSheetPalette,
        lang: AppLanguage,
        onDismiss: @escaping () -> Void
    ) {
        self.parentWindow = parent
        self.palette = palette
        self.lang = lang
        self.onDismiss = onDismiss

        let width: CGFloat = 460
        let height: CGFloat = 356
        let sheet = LegalSheetPanel(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        sheet.appearance = palette.mode.nsAppearance
        sheet.isReleasedWhenClosed = false
        sheet.delegate = self
        sheet.onCancel = { [weak self] in self?.closeSheet() }
        self.panel = sheet

        let root = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        root.wantsLayer = true
        root.layer?.backgroundColor = palette.windowBg.cgColor
        sheet.contentView = root

        sectionControl.setLabel(AppStrings.aboutTabPrivacy(lang), forSegment: 0)
        sectionControl.setLabel(AppStrings.aboutTabTerms(lang), forSegment: 1)
        sectionControl.setLabel(AppStrings.aboutTabLicense(lang), forSegment: 2)
        sectionControl.segmentDistribution = .fillEqually
        sectionControl.selectedSegment = initialSection.rawValue
        sectionControl.target = self
        sectionControl.action = #selector(sectionChanged)
        sectionControl.translatesAutoresizingMaskIntoConstraints = false

        card.wantsLayer = true
        card.layer?.backgroundColor = palette.cardBg.cgColor
        card.layer?.cornerRadius = StudioBrand.radiusCard
        card.layer?.borderWidth = 1
        card.layer?.borderColor = palette.borderColor.cgColor
        card.translatesAutoresizingMaskIntoConstraints = false

        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.focusRingType = .none
        scroll.translatesAutoresizingMaskIntoConstraints = false

        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: 14, height: 14)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        scroll.documentView = textView
        card.addSubview(scroll)

        footerDivider.layer?.backgroundColor = palette.borderColor.cgColor

        let closeBtn = StudioPillButton(
            title: AppStrings.aboutCloseButton(lang),
            style: .primary,
            palette: palette,
            height: 30,
            horizontalPadding: 18,
            centered: true
        )
        closeBtn.onClick = { [weak self] in self?.closeSheet() }
        self.closeButton = closeBtn

        for v in [sectionControl, card, footerDivider, closeBtn] {
            root.addSubview(v)
        }

        NSLayoutConstraint.activate([
            sectionControl.topAnchor.constraint(equalTo: root.topAnchor, constant: 16),
            sectionControl.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            sectionControl.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),

            card.topAnchor.constraint(equalTo: sectionControl.bottomAnchor, constant: 12),
            card.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            card.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),
            card.bottomAnchor.constraint(equalTo: footerDivider.topAnchor, constant: -14),

            scroll.topAnchor.constraint(equalTo: card.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: card.bottomAnchor),

            footerDivider.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            footerDivider.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            footerDivider.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -52),

            closeBtn.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),
            closeBtn.centerYAnchor.constraint(equalTo: root.bottomAnchor, constant: -26)
        ])

        NotificationCenter.default.addObserver(self, selector: #selector(themeDidChange), name: .studioThemeDidChange, object: nil)
        renderSection(initialSection)
        parent.beginSheet(sheet) { _ in }
    }

    @objc private func themeDidChange() {
        guard let panel else { return }
        palette = .current
        panel.appearance = AppThemeMode.current.nsAppearance
        panel.contentView?.layer?.backgroundColor = palette.windowBg.cgColor
        card.layer?.backgroundColor = palette.cardBg.cgColor
        card.layer?.borderColor = palette.borderColor.cgColor
        footerDivider.layer?.backgroundColor = palette.borderColor.cgColor
        closeButton?.palette = palette
        let section = Section(rawValue: sectionControl.selectedSegment) ?? .privacy
        renderSection(section)
    }

    private func renderSection(_ section: Section) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 4
        paragraph.paragraphSpacing = 6

        let body: String
        let font: NSFont
        switch section {
        case .privacy:
            body = AppStrings.aboutPrivacyBody(lang)
            font = .systemFont(ofSize: 12.5, weight: .regular)
        case .terms:
            body = AppStrings.aboutTermsBody(lang)
            font = .systemFont(ofSize: 12.5, weight: .regular)
        case .license:
            body = AppStrings.aboutLicenseBody(lang)
            font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        }
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: palette.primaryText,
            .paragraphStyle: paragraph
        ]
        textView.textStorage?.setAttributedString(NSAttributedString(string: body, attributes: attrs))
        textView.scrollToBeginningOfDocument(nil)
    }

    @objc private func sectionChanged() {
        let section = Section(rawValue: sectionControl.selectedSegment) ?? .privacy
        renderSection(section)
    }

    @objc private func closeSheet() {
        NotificationCenter.default.removeObserver(self)
        guard let panel else { return }
        self.panel = nil
        panel.delegate = nil
        parentWindow?.endSheet(panel)
        let cb = onDismiss
        onDismiss = nil
        cb?()
    }

    func windowWillClose(_ notification: Notification) {
        closeSheet()
    }
}

@MainActor
public final class AboutWindowController: NSWindowController, NSWindowDelegate {
    public static let shared = AboutWindowController()

    private var legalSheet: AboutLegalSheet?
    private var updateButton: StudioPillButton?
    private var isCheckingUpdates = false
    private var palette: StudioSheetPalette = .current
    private var lang: AppLanguage = .current

    private init() {
        let width: CGFloat = 468
        let height: CGFloat = 374
        let win = AboutPanelWindow(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        win.isReleasedWhenClosed = false
        win.titlebarAppearsTransparent = false
        super.init(window: win)
        win.delegate = self
        win.onCancel = { [weak self] in self?.close() }
        NotificationCenter.default.addObserver(self, selector: #selector(languageDidChange), name: .studioLanguageDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(themeDidChange), name: .studioThemeDidChange, object: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    public func show(warmPaper: Bool? = nil) {
        guard let win = window else { return }
        let mode: AppThemeMode
        if let warmPaper {
            mode = warmPaper ? .day : .night
        } else {
            mode = AppThemeMode.current
        }
        palette = .forTheme(mode)
        lang = AppLanguage.current
        win.appearance = mode.nsAppearance
        win.title = AppStrings.menuAboutApp(lang)
        rebuildContent(in: win)
        if !win.isVisible {
            win.center()
        }
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func languageDidChange() {
        guard let win = window, win.isVisible else { return }
        lang = AppLanguage.current
        win.title = AppStrings.menuAboutApp(lang)
        rebuildContent(in: win)
    }

    @objc private func themeDidChange() {
        guard let win = window, win.isVisible else { return }
        let mode = AppThemeMode.current
        palette = .forTheme(mode)
        win.appearance = mode.nsAppearance
        rebuildContent(in: win)
    }

    private func resolvedVersionString() -> String {
        if let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String, !short.isEmpty {
            return short
        }
        return "3.1.1"
    }

    private func rebuildContent(in window: NSWindow) {
        let size = window.contentRect(forFrameRect: window.frame).size
        let root = NSView(frame: NSRect(origin: .zero, size: size))
        root.wantsLayer = true
        root.layer?.backgroundColor = palette.windowBg.cgColor
        window.contentView = root

        // Brandbook 3-color micro signature bar (Green · Blender Orange · Magenta)
        let signatureBar = NSStackView()
        signatureBar.orientation = .horizontal
        signatureBar.distribution = .fillEqually
        signatureBar.spacing = 0
        signatureBar.wantsLayer = true
        signatureBar.layer?.cornerRadius = 1
        signatureBar.layer?.masksToBounds = true
        signatureBar.translatesAutoresizingMaskIntoConstraints = false
        for color in [StudioBrand.green, StudioBrand.accent, StudioBrand.pink] {
            let seg = NSView()
            seg.wantsLayer = true
            seg.layer?.backgroundColor = color.cgColor
            seg.translatesAutoresizingMaskIntoConstraints = false
            signatureBar.addArrangedSubview(seg)
        }

        // Crisp 72x72 adaptive Day/Night Shakespeare emblem badge
        let logoBadge = StudioLogoBadgeView(size: 72)
        logoBadge.applyTheme(palette.mode)

        let titleLabel = NSTextField(labelWithString: "1564 Studio")
        titleLabel.font = .systemFont(ofSize: 20, weight: .semibold)
        titleLabel.textColor = palette.primaryText
        titleLabel.alignment = .center
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        // Version Pill Badge
        let versionPill = NSView()
        versionPill.wantsLayer = true
        versionPill.layer?.cornerRadius = 11
        versionPill.layer?.backgroundColor = palette.surfaceBg.cgColor
        versionPill.layer?.borderWidth = 1
        versionPill.layer?.borderColor = palette.borderColor.cgColor
        versionPill.translatesAutoresizingMaskIntoConstraints = false

        let versionLabel = NSTextField(labelWithString: AppStrings.aboutVersionLine(resolvedVersionString(), lang))
        versionLabel.font = .monospacedSystemFont(ofSize: 10.5, weight: .medium)
        versionLabel.textColor = palette.mutedText
        versionLabel.alignment = .center
        versionLabel.translatesAutoresizingMaskIntoConstraints = false
        versionPill.addSubview(versionLabel)

        // Tagline
        let taglineLabel = NSTextField(wrappingLabelWithString: AppStrings.aboutCredits(lang))
        taglineLabel.font = .systemFont(ofSize: 13, weight: .regular)
        taglineLabel.textColor = palette.secondaryText
        taglineLabel.alignment = .center
        taglineLabel.maximumNumberOfLines = 2
        taglineLabel.isEditable = false
        taglineLabel.isSelectable = false
        taglineLabel.translatesAutoresizingMaskIntoConstraints = false

        // Copyright
        let copyrightLabel = NSTextField(labelWithString: AppStrings.aboutCopyright(lang))
        copyrightLabel.font = .systemFont(ofSize: 11, weight: .regular)
        copyrightLabel.textColor = palette.mutedText
        copyrightLabel.alignment = .center
        copyrightLabel.translatesAutoresizingMaskIntoConstraints = false

        let checkUpdatesBtn = StudioPillButton(
            title: isCheckingUpdates ? AppStrings.updateChecking(lang) : AppStrings.menuCheckForUpdates(lang),
            symbolName: "arrow.triangle.2.circlepath",
            style: .neutral,
            palette: palette,
            height: 30,
            horizontalPadding: 14,
            iconGap: 8,
            cornerRadius: StudioBrand.radiusControl,
            fontSize: 12,
            symbolPointSize: 11.5,
            centered: true
        )
        checkUpdatesBtn.isEnabled = !isCheckingUpdates
        checkUpdatesBtn.onClick = { [weak self] in
            self?.checkForUpdates(anchorWindow: self?.window)
        }
        self.updateButton = checkUpdatesBtn

        let divider = StudioBrand.makeDivider(color: palette.borderColor)

        // Official Legal & Info Strip
        let privacyBtn = StudioPillButton(
            title: AppStrings.aboutTabPrivacy(lang),
            symbolName: "lock.shield",
            style: .subtle,
            palette: palette,
            height: 30,
            horizontalPadding: 14,
            iconGap: 7,
            cornerRadius: StudioBrand.radiusControl,
            fontSize: 12,
            symbolPointSize: 11.5
        )
        privacyBtn.onClick = { [weak self] in self?.presentLegal(.privacy) }

        let termsBtn = StudioPillButton(
            title: AppStrings.aboutTabTerms(lang),
            symbolName: "doc.text",
            style: .subtle,
            palette: palette,
            height: 30,
            horizontalPadding: 14,
            iconGap: 7,
            cornerRadius: StudioBrand.radiusControl,
            fontSize: 12,
            symbolPointSize: 11.5
        )
        termsBtn.onClick = { [weak self] in self?.presentLegal(.terms) }

        let licenseBtn = StudioPillButton(
            title: AppStrings.aboutTabLicense(lang),
            symbolName: "checkmark.seal",
            style: .subtle,
            palette: palette,
            height: 30,
            horizontalPadding: 14,
            iconGap: 7,
            cornerRadius: StudioBrand.radiusControl,
            fontSize: 12,
            symbolPointSize: 11.5
        )
        licenseBtn.onClick = { [weak self] in self?.presentLegal(.license) }

        let legalStrip = NSStackView(views: [privacyBtn, termsBtn, licenseBtn])
        legalStrip.orientation = .horizontal
        legalStrip.alignment = .centerY
        legalStrip.spacing = 10
        legalStrip.translatesAutoresizingMaskIntoConstraints = false

        for v in [signatureBar, logoBadge, titleLabel, versionPill, taglineLabel, copyrightLabel, checkUpdatesBtn, divider, legalStrip] {
            root.addSubview(v)
        }

        NSLayoutConstraint.activate([
            signatureBar.topAnchor.constraint(equalTo: root.topAnchor, constant: 18),
            signatureBar.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            signatureBar.widthAnchor.constraint(equalToConstant: 84),
            signatureBar.heightAnchor.constraint(equalToConstant: 2),

            logoBadge.topAnchor.constraint(equalTo: signatureBar.bottomAnchor, constant: 18),
            logoBadge.centerXAnchor.constraint(equalTo: root.centerXAnchor),

            titleLabel.topAnchor.constraint(equalTo: logoBadge.bottomAnchor, constant: 12),
            titleLabel.centerXAnchor.constraint(equalTo: root.centerXAnchor),

            versionPill.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 8),
            versionPill.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            versionLabel.topAnchor.constraint(equalTo: versionPill.topAnchor, constant: 4),
            versionLabel.bottomAnchor.constraint(equalTo: versionPill.bottomAnchor, constant: -4),
            versionLabel.leadingAnchor.constraint(equalTo: versionPill.leadingAnchor, constant: 12),
            versionLabel.trailingAnchor.constraint(equalTo: versionPill.trailingAnchor, constant: -12),

            taglineLabel.topAnchor.constraint(equalTo: versionPill.bottomAnchor, constant: 16),
            taglineLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 34),
            taglineLabel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -34),

            copyrightLabel.topAnchor.constraint(equalTo: taglineLabel.bottomAnchor, constant: 14),
            copyrightLabel.centerXAnchor.constraint(equalTo: root.centerXAnchor),

            checkUpdatesBtn.topAnchor.constraint(equalTo: copyrightLabel.bottomAnchor, constant: 16),
            checkUpdatesBtn.centerXAnchor.constraint(equalTo: root.centerXAnchor),

            divider.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            divider.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            divider.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -58),

            legalStrip.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            legalStrip.centerYAnchor.constraint(equalTo: root.bottomAnchor, constant: -29)
        ])
    }

    public func checkForUpdates(anchorWindow: NSWindow? = nil) {
        guard !isCheckingUpdates else { return }
        let activeLang = AppLanguage.current
        isCheckingUpdates = true
        updateButton?.title = AppStrings.updateChecking(activeLang)
        updateButton?.isEnabled = false

        let targetWindow = anchorWindow ?? (window?.isVisible == true ? window : NSApp.keyWindow)

        UpdateChecker.checkForUpdates(language: activeLang) { [weak self] result in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.isCheckingUpdates = false
                let currentLang = AppLanguage.current
                self.updateButton?.title = AppStrings.menuCheckForUpdates(currentLang)
                self.updateButton?.isEnabled = true
                self.presentUpdateResult(result, anchorWindow: targetWindow, lang: currentLang)
            }
        }
    }

    private func presentUpdateResult(_ result: UpdateCheckResult, anchorWindow: NSWindow?, lang: AppLanguage) {
        let alert = NSAlert()
        alert.alertStyle = .informational
        if let icon = NSApp.applicationIconImage {
            alert.icon = icon
        }

        switch result {
        case .upToDate(let currentVersion):
            alert.messageText = AppStrings.updateUpToDateTitle(lang)
            alert.informativeText = AppStrings.updateUpToDateMessage(currentVersion, lang)
            alert.addButton(withTitle: AppStrings.aboutCloseButton(lang))
            presentAlert(alert, on: anchorWindow) { _ in }

        case .updateAvailable(let version, let notes, let downloadURL, _):
            alert.messageText = AppStrings.updateAvailableTitle(version, lang)
            let body = notes.isEmpty ? AppStrings.updateDefaultNotes(lang) : Self.truncatedNotes(notes)
            alert.informativeText = body
            alert.addButton(withTitle: AppStrings.updateDownloadButton(lang))
            alert.addButton(withTitle: AppStrings.updateLaterButton(lang))
            presentAlert(alert, on: anchorWindow) { response in
                if response == .alertFirstButtonReturn {
                    NSWorkspace.shared.open(downloadURL)
                }
            }

        case .failed(let message):
            alert.messageText = AppStrings.updateErrorTitle(lang)
            alert.informativeText = message
            alert.addButton(withTitle: AppStrings.aboutCloseButton(lang))
            presentAlert(alert, on: anchorWindow) { _ in }
        }
    }

    private func presentAlert(
        _ alert: NSAlert,
        on anchorWindow: NSWindow?,
        completion: @escaping (NSApplication.ModalResponse) -> Void
    ) {
        if let anchorWindow, anchorWindow.isVisible, anchorWindow.attachedSheet == nil {
            alert.beginSheetModal(for: anchorWindow, completionHandler: completion)
        } else {
            let response = alert.runModal()
            completion(response)
        }
    }

    private static func truncatedNotes(_ notes: String, maxLength: Int = 420) -> String {
        let cleaned = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleaned.count > maxLength else { return cleaned }
        return String(cleaned.prefix(maxLength)).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
    }

    private func presentLegal(_ section: AboutLegalSheet.Section) {
        guard let window else { return }
        let sheet = AboutLegalSheet()
        self.legalSheet = sheet
        sheet.show(from: window, initialSection: section, palette: palette, lang: lang) { [weak self] in
            self?.legalSheet = nil
        }
    }

    public func windowWillClose(_ notification: Notification) {
        legalSheet = nil
    }
}
