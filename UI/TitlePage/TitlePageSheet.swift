import AppKit
import UniformTypeIdentifiers

struct TitlePageHubResult {
    var titlePage: TitlePage
    var developmentPacket: DevelopmentPacket
    var characterStatsConfig: CharacterStatsConfig
}

@MainActor
private final class HubSheetPanel: NSPanel {
    var onCancel: (() -> Void)?

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }
}

@MainActor
private final class PassthroughGuideLabel: NSTextField {
    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
}

@MainActor
private final class FlippedStatsView: NSView {
    override var isFlipped: Bool { true }
}

@MainActor
private final class ProportionBarView: NSView {
    private let trackView = NSView()
    private let fillView = NSView()
    private var ratio: CGFloat = 0

    init(ratio: Double, trackColor: NSColor, fillColor: NSColor) {
        self.ratio = CGFloat(max(0, min(1, ratio)))
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        trackView.wantsLayer = true
        trackView.layer?.cornerRadius = 3
        trackView.layer?.backgroundColor = trackColor.cgColor
        trackView.translatesAutoresizingMaskIntoConstraints = false

        fillView.wantsLayer = true
        fillView.layer?.cornerRadius = 3
        fillView.layer?.backgroundColor = fillColor.cgColor
        fillView.translatesAutoresizingMaskIntoConstraints = false

        addSubview(trackView)
        trackView.addSubview(fillView)

        let widthConstraint = fillView.widthAnchor.constraint(equalTo: trackView.widthAnchor, multiplier: max(0.001, self.ratio))
        fillView.isHidden = self.ratio <= 0.0001

        NSLayoutConstraint.activate([
            trackView.leadingAnchor.constraint(equalTo: leadingAnchor),
            trackView.trailingAnchor.constraint(equalTo: trailingAnchor),
            trackView.centerYAnchor.constraint(equalTo: centerYAnchor),
            trackView.heightAnchor.constraint(equalToConstant: 6),

            fillView.leadingAnchor.constraint(equalTo: trackView.leadingAnchor),
            fillView.topAnchor.constraint(equalTo: trackView.topAnchor),
            fillView.bottomAnchor.constraint(equalTo: trackView.bottomAnchor),
            widthConstraint
        ])
    }

    required init?(coder: NSCoder) { fatalError() }
}

@MainActor
final class TitlePageSheet: NSObject, NSTextFieldDelegate, NSTextViewDelegate, NSWindowDelegate {
    private final class Preview: NSView {
        var page = TitlePage()
        var language: AppLanguage = .current
        override func draw(_ dirtyRect: NSRect) {
            guard let ctx = NSGraphicsContext.current?.cgContext else { return }
            ctx.saveGState()
            defer { ctx.restoreGState() }
            ctx.scaleBy(x: bounds.width / A4Geometry.width, y: bounds.height / A4Geometry.height)
            TitlePagePrint.draw(page, language: language, in: ctx)
        }
    }

    private var panel: HubSheetPanel?
    private weak var parentWindow: NSWindow?
    private var lang: AppLanguage = .current
    private var warmPaper = false
    private var palette: StudioSheetPalette = .current
    private var initialTitlePage = TitlePage()
    private var didEditTitlePageFields = false

    private var headerDividerRef: NSView?
    private var footerDividerRef: NSView?
    private var previewCardRef: NSView?
    private var titleFieldCaptions: [NSTextField] = []
    private var devEditorCardRef: NSView?
    private var cancelButtonRef: StudioPillButton?

    private var packet: DevelopmentPacket = .empty
    private var statsConfig: CharacterStatsConfig = .default
    private var statsReport: CharacterStatisticsReport = .empty
    private var sourceDocument: StudioDocument?
    private var hasBuiltStatsTab = false
    private var currentSection: DevelopmentSection = .logline

    private var saveHandler: ((TitlePageHubResult) -> Void)?
    private var dismissHandler: (() -> Void)?

    // Top tabs & tab containers
    private let tabControl = NSSegmentedControl(labels: ["", "", ""], trackingMode: .selectOne, target: nil, action: nil)
    private let titlePageTabView = NSView()
    private let devPacketTabView = NSView()
    private let statsTabView = NSView()

    // Tab 1: Title Page
    private let fields = (0..<8).map { _ in StudioTextField(palette: .current, fontSize: 12.5, horizontalInset: 8) }
    private let preview = Preview(frame: .zero)

    // Tab 2: Development Packet
    private let devSectionControl = NSSegmentedControl(labels: ["", "", "", ""], trackingMode: .selectOne, target: nil, action: nil)
    private let targetBadgeLabel = NSTextField(labelWithString: "")
    private let devTextView = NSTextView()
    private let guideLabel = PassthroughGuideLabel(wrappingLabelWithString: "")
    private let wordCountLabel = NSTextField(labelWithString: "")
    private let devIncludePDFCheckbox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private var exportPacketButton: StudioPillButton?
    private let exportStatusLabel = NSTextField(labelWithString: "")

    // Tab 3: Character Stats
    private let statsIncludePDFCheckbox = NSButton(checkboxWithTitle: "", target: nil, action: nil)

    // Footer buttons & validation hint
    private let validationHintLabel = NSTextField(labelWithString: "")
    private var saveButton: StudioPillButton?

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    static func canSave(currentTitlePage: TitlePage, initialTitlePage: TitlePage, didEditTitlePage: Bool) -> Bool {
        guard didEditTitlePage && currentTitlePage != initialTitlePage else {
            return true
        }
        let empty = !TitlePagePrint.hasContent(currentTitlePage)
        return empty || (!currentTitlePage.title.isEmpty && !currentTitlePage.author.isEmpty)
    }

    var isSaveEnabledForTesting: Bool { saveButton?.isEnabled ?? false }
    var isValidationHintVisibleForTesting: Bool { !validationHintLabel.isHidden }
    var activeSaveButtonForTesting: StudioPillButton? { saveButton }

    private var currentTitlePage: TitlePage {
        let v = fields.map { $0.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) }
        func optional(_ i: Int) -> String? { v[i].isEmpty ? nil : v[i] }
        return TitlePage(
            title: v[0],
            episodeDraft: optional(1),
            basedOn: optional(2),
            author: v[3],
            date: optional(4),
            contact: .init(location: optional(5), email: optional(6), phone: optional(7))
        )
    }

    func show(_ window: NSWindow, page: TitlePage, save: @escaping (TitlePage) -> Void) {
        var doc = StudioDocument()
        doc.titlePage = page
        show(window, document: doc, warmPaper: false) { result in
            save(result.titlePage)
        }
    }

    func show(
        _ window: NSWindow,
        document: StudioDocument,
        warmPaper: Bool = false,
        onDismiss: (() -> Void)? = nil,
        save: @escaping (TitlePageHubResult) -> Void
    ) {
        self.parentWindow = window
        self.warmPaper = warmPaper
        self.palette = .current
        self.lang = AppLanguage.current
        self.packet = document.developmentPacket
        self.statsConfig = document.characterStatsConfig
        self.sourceDocument = document
        self.statsReport = .empty
        self.hasBuiltStatsTab = false
        self.currentSection = .logline
        self.saveHandler = save
        self.dismissHandler = onDismiss
        self.titleFieldCaptions = []

        let width: CGFloat = 740
        let height: CGFloat = 588
        let sheet = HubSheetPanel(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        sheet.title = AppStrings.titlePageTooltip(lang)
        sheet.appearance = AppThemeMode.current.nsAppearance
        sheet.isReleasedWhenClosed = false
        sheet.delegate = self
        sheet.onCancel = { [weak self] in self?.cancelAction() }
        self.panel = sheet

        let root = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        root.wantsLayer = true
        root.layer?.backgroundColor = palette.windowBg.cgColor
        sheet.contentView = root

        // Header bar with 3-tab segmented control
        tabControl.setLabel(AppStrings.hubTabTitlePage(lang), forSegment: 0)
        tabControl.setLabel(AppStrings.hubTabDevelopmentPacket(lang), forSegment: 1)
        tabControl.setLabel(AppStrings.hubTabCharacterStats(lang), forSegment: 2)
        tabControl.selectedSegment = 0
        tabControl.segmentDistribution = .fillProportionally
        tabControl.target = self
        tabControl.action = #selector(mainTabChanged)
        tabControl.translatesAutoresizingMaskIntoConstraints = false

        let headerDivider = makeDivider()
        let footerDivider = makeDivider()
        self.headerDividerRef = headerDivider
        self.footerDividerRef = footerDivider

        let contentHost = NSView()
        contentHost.translatesAutoresizingMaskIntoConstraints = false

        for tabView in [titlePageTabView, devPacketTabView, statsTabView] {
            tabView.translatesAutoresizingMaskIntoConstraints = false
            contentHost.addSubview(tabView)
            NSLayoutConstraint.activate([
                tabView.topAnchor.constraint(equalTo: contentHost.topAnchor),
                tabView.leadingAnchor.constraint(equalTo: contentHost.leadingAnchor),
                tabView.trailingAnchor.constraint(equalTo: contentHost.trailingAnchor),
                tabView.bottomAnchor.constraint(equalTo: contentHost.bottomAnchor)
            ])
        }

        buildTitlePageTab(with: document.titlePage)
        self.initialTitlePage = currentTitlePage
        self.didEditTitlePageFields = false
        self.preview.language = lang
        buildDevelopmentPacketTab()

        validationHintLabel.stringValue = AppStrings.titlePageValidationHint(lang)
        validationHintLabel.font = .systemFont(ofSize: 11.5, weight: .medium)
        validationHintLabel.textColor = palette.accent
        validationHintLabel.lineBreakMode = .byTruncatingTail
        validationHintLabel.isEditable = false
        validationHintLabel.isSelectable = false
        validationHintLabel.isHidden = true
        validationHintLabel.translatesAutoresizingMaskIntoConstraints = false

        let cancelButton = StudioPillButton(
            title: AppStrings.cancelButton(lang),
            style: .subtle,
            palette: palette,
            height: 30,
            horizontalPadding: 14,
            centered: true
        )
        cancelButton.onClick = { [weak self] in self?.cancelAction() }
        self.cancelButtonRef = cancelButton

        let saveBtn = StudioPillButton(
            title: AppStrings.saveButton(lang),
            style: .primary,
            palette: palette,
            height: 30,
            horizontalPadding: 16,
            centered: true
        )
        saveBtn.onClick = { [weak self] in self?.saveAction() }
        self.saveButton = saveBtn

        for v in [tabControl, headerDivider, contentHost, footerDivider, validationHintLabel, cancelButton, saveBtn] {
            root.addSubview(v)
        }

        NSLayoutConstraint.activate([
            tabControl.topAnchor.constraint(equalTo: root.topAnchor, constant: 14),
            tabControl.centerXAnchor.constraint(equalTo: root.centerXAnchor),

            headerDivider.topAnchor.constraint(equalTo: tabControl.bottomAnchor, constant: 12),
            headerDivider.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            headerDivider.trailingAnchor.constraint(equalTo: root.trailingAnchor),

            contentHost.topAnchor.constraint(equalTo: headerDivider.bottomAnchor),
            contentHost.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            contentHost.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            contentHost.bottomAnchor.constraint(equalTo: footerDivider.topAnchor),

            footerDivider.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            footerDivider.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            footerDivider.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -54),

            validationHintLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 22),
            validationHintLabel.trailingAnchor.constraint(lessThanOrEqualTo: cancelButton.leadingAnchor, constant: -12),
            validationHintLabel.centerYAnchor.constraint(equalTo: saveBtn.centerYAnchor),

            saveBtn.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),
            saveBtn.centerYAnchor.constraint(equalTo: root.bottomAnchor, constant: -27),

            cancelButton.trailingAnchor.constraint(equalTo: saveBtn.leadingAnchor, constant: -10),
            cancelButton.centerYAnchor.constraint(equalTo: root.bottomAnchor, constant: -27)
        ])

        NotificationCenter.default.addObserver(self, selector: #selector(handleThemeChanged), name: .studioThemeDidChange, object: nil)
        updateMainTabVisibility()
        updateTitlePageState()
        loadDevSection(.logline)

        window.beginSheet(sheet) { _ in }
        sheet.makeFirstResponder(fields.first)
    }

    @objc private func handleThemeChanged() {
        guard let panel else { return }
        palette = .current
        panel.appearance = AppThemeMode.current.nsAppearance
        panel.contentView?.layer?.backgroundColor = palette.windowBg.cgColor
        headerDividerRef?.layer?.backgroundColor = palette.borderColor.cgColor
        footerDividerRef?.layer?.backgroundColor = palette.borderColor.cgColor
        previewCardRef?.layer?.borderColor = palette.borderColor.cgColor
        for caption in titleFieldCaptions { caption.textColor = palette.secondaryText }
        for field in fields { field.palette = palette }
        targetBadgeLabel.textColor = palette.secondaryText
        devEditorCardRef?.layer?.backgroundColor = palette.cardBg.cgColor
        devEditorCardRef?.layer?.borderColor = palette.borderColor.cgColor
        devTextView.textColor = palette.primaryText
        devTextView.insertionPointColor = palette.accent
        guideLabel.textColor = palette.guideText
        exportPacketButton?.palette = palette
        validationHintLabel.textColor = palette.accent
        cancelButtonRef?.palette = palette
        saveButton?.palette = palette
        updateDevEditorIndicators()
        if hasBuiltStatsTab {
            for sub in statsTabView.subviews { sub.removeFromSuperview() }
            buildCharacterStatsTab()
        }
    }

    // MARK: - Tab 1: Title Page

    private func buildTitlePageTab(with page: TitlePage) {
        let formContainer = NSView()
        formContainer.translatesAutoresizingMaskIntoConstraints = false
        titlePageTabView.addSubview(formContainer)

        let previewCard = NSView()
        previewCard.wantsLayer = true
        previewCard.layer?.cornerRadius = 6
        previewCard.layer?.borderWidth = 1
        previewCard.layer?.borderColor = palette.borderColor.cgColor
        previewCard.layer?.masksToBounds = true
        previewCard.translatesAutoresizingMaskIntoConstraints = false
        self.previewCardRef = previewCard
        titlePageTabView.addSubview(previewCard)

        preview.translatesAutoresizingMaskIntoConstraints = false
        previewCard.addSubview(preview)

        let values = [
            page.title, page.episodeDraft, page.basedOn, page.author,
            page.date, page.contact.location, page.contact.email, page.contact.phone
        ]
        let labels = AppStrings.titlePageFields(lang)

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        formContainer.addSubview(stack)

        for (i, labelText) in labels.enumerated() {
            let group = NSStackView()
            group.orientation = .vertical
            group.alignment = .leading
            group.spacing = 3
            group.translatesAutoresizingMaskIntoConstraints = false

            let caption = NSTextField(labelWithString: labelText)
            caption.font = .systemFont(ofSize: 11, weight: .medium)
            caption.textColor = palette.secondaryText
            caption.translatesAutoresizingMaskIntoConstraints = false
            titleFieldCaptions.append(caption)

            let field = fields[i]
            field.palette = palette
            field.stringValue = values[i] ?? ""
            field.delegate = self

            group.addArrangedSubview(caption)
            group.addArrangedSubview(field)
            stack.addArrangedSubview(group)

            NSLayoutConstraint.activate([
                group.widthAnchor.constraint(equalTo: stack.widthAnchor),
                field.widthAnchor.constraint(equalTo: group.widthAnchor),
                field.heightAnchor.constraint(equalToConstant: 26)
            ])
        }

        // Preserve A4 aspect ratio (595.276 / 841.890 = 0.70707)
        let previewHeight: CGFloat = 452
        let previewWidth: CGFloat = previewHeight * (A4Geometry.width / A4Geometry.height)

        NSLayoutConstraint.activate([
            formContainer.topAnchor.constraint(equalTo: titlePageTabView.topAnchor, constant: 16),
            formContainer.leadingAnchor.constraint(equalTo: titlePageTabView.leadingAnchor, constant: 22),
            formContainer.bottomAnchor.constraint(lessThanOrEqualTo: titlePageTabView.bottomAnchor, constant: -14),
            formContainer.widthAnchor.constraint(equalToConstant: 332),

            stack.topAnchor.constraint(equalTo: formContainer.topAnchor),
            stack.leadingAnchor.constraint(equalTo: formContainer.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: formContainer.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: formContainer.bottomAnchor),

            previewCard.centerYAnchor.constraint(equalTo: titlePageTabView.centerYAnchor),
            previewCard.trailingAnchor.constraint(equalTo: titlePageTabView.trailingAnchor, constant: -24),
            previewCard.widthAnchor.constraint(equalToConstant: previewWidth),
            previewCard.heightAnchor.constraint(equalToConstant: previewHeight),

            preview.topAnchor.constraint(equalTo: previewCard.topAnchor),
            preview.leadingAnchor.constraint(equalTo: previewCard.leadingAnchor),
            preview.trailingAnchor.constraint(equalTo: previewCard.trailingAnchor),
            preview.bottomAnchor.constraint(equalTo: previewCard.bottomAnchor)
        ])
    }

    // MARK: - Tab 2: Development Packet

    private func buildDevelopmentPacketTab() {
        for (idx, section) in DevelopmentSection.allCases.enumerated() {
            devSectionControl.setLabel(AppStrings.devSectionTitle(section, lang), forSegment: idx)
        }
        devSectionControl.selectedSegment = 0
        devSectionControl.segmentDistribution = .fillEqually
        devSectionControl.target = self
        devSectionControl.action = #selector(devSectionChanged)
        devSectionControl.translatesAutoresizingMaskIntoConstraints = false

        targetBadgeLabel.font = .systemFont(ofSize: 11, weight: .medium)
        targetBadgeLabel.textColor = palette.secondaryText
        targetBadgeLabel.translatesAutoresizingMaskIntoConstraints = false

        let editorCard = NSView()
        editorCard.wantsLayer = true
        editorCard.layer?.cornerRadius = 8
        editorCard.layer?.backgroundColor = palette.cardBg.cgColor
        editorCard.layer?.borderWidth = 1
        editorCard.layer?.borderColor = palette.borderColor.cgColor
        editorCard.translatesAutoresizingMaskIntoConstraints = false
        self.devEditorCardRef = editorCard

        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.focusRingType = .none
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        devTextView.isRichText = false
        devTextView.allowsUndo = true
        devTextView.isAutomaticQuoteSubstitutionEnabled = false
        devTextView.isAutomaticDashSubstitutionEnabled = false
        devTextView.drawsBackground = false
        devTextView.font = NSFont(name: "Georgia", size: 13.5) ?? .systemFont(ofSize: 13.5)
        devTextView.textColor = palette.primaryText
        devTextView.insertionPointColor = palette.accent
        devTextView.textContainerInset = NSSize(width: 14, height: 14)
        devTextView.isVerticallyResizable = true
        devTextView.isHorizontallyResizable = false
        devTextView.autoresizingMask = [.width]
        devTextView.textContainer?.widthTracksTextView = true
        devTextView.delegate = self

        scrollView.documentView = devTextView
        editorCard.addSubview(scrollView)

        guideLabel.font = NSFont(name: "Georgia-Italic", size: 13) ?? .systemFont(ofSize: 13)
        guideLabel.textColor = palette.guideText
        guideLabel.isEditable = false
        guideLabel.isSelectable = false
        guideLabel.drawsBackground = false
        guideLabel.maximumNumberOfLines = 0
        guideLabel.lineBreakMode = .byWordWrapping
        guideLabel.translatesAutoresizingMaskIntoConstraints = false
        editorCard.addSubview(guideLabel)

        wordCountLabel.font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
        wordCountLabel.textColor = palette.secondaryText
        wordCountLabel.translatesAutoresizingMaskIntoConstraints = false

        devIncludePDFCheckbox.title = AppStrings.devIncludeInPDF(lang)
        devIncludePDFCheckbox.font = .systemFont(ofSize: 12)
        devIncludePDFCheckbox.state = packet.includeInPDFExport ? .on : .off
        devIncludePDFCheckbox.target = self
        devIncludePDFCheckbox.action = #selector(devIncludePDFToggled)
        devIncludePDFCheckbox.translatesAutoresizingMaskIntoConstraints = false

        let exportBtn = StudioPillButton(
            title: AppStrings.devExportPacketPDF(lang),
            symbolName: "square.and.arrow.up",
            style: .green,
            palette: palette,
            height: 30,
            horizontalPadding: 14,
            iconGap: 8,
            cornerRadius: StudioBrand.radiusControl,
            fontSize: 12,
            symbolPointSize: 11.5
        )
        exportBtn.onClick = { [weak self] in self?.exportPacketPDFAction() }
        self.exportPacketButton = exportBtn

        exportStatusLabel.font = .systemFont(ofSize: 11)
        exportStatusLabel.textColor = palette.success
        exportStatusLabel.stringValue = ""
        exportStatusLabel.translatesAutoresizingMaskIntoConstraints = false

        for v in [devSectionControl, targetBadgeLabel, editorCard, wordCountLabel, devIncludePDFCheckbox, exportStatusLabel, exportBtn] {
            devPacketTabView.addSubview(v)
        }

        NSLayoutConstraint.activate([
            devSectionControl.topAnchor.constraint(equalTo: devPacketTabView.topAnchor, constant: 16),
            devSectionControl.leadingAnchor.constraint(equalTo: devPacketTabView.leadingAnchor, constant: 22),
            devSectionControl.trailingAnchor.constraint(equalTo: devPacketTabView.trailingAnchor, constant: -22),

            targetBadgeLabel.topAnchor.constraint(equalTo: devSectionControl.bottomAnchor, constant: 10),
            targetBadgeLabel.leadingAnchor.constraint(equalTo: devPacketTabView.leadingAnchor, constant: 24),

            wordCountLabel.centerYAnchor.constraint(equalTo: targetBadgeLabel.centerYAnchor),
            wordCountLabel.trailingAnchor.constraint(equalTo: devPacketTabView.trailingAnchor, constant: -24),

            editorCard.topAnchor.constraint(equalTo: targetBadgeLabel.bottomAnchor, constant: 8),
            editorCard.leadingAnchor.constraint(equalTo: devPacketTabView.leadingAnchor, constant: 22),
            editorCard.trailingAnchor.constraint(equalTo: devPacketTabView.trailingAnchor, constant: -22),
            editorCard.bottomAnchor.constraint(equalTo: devIncludePDFCheckbox.topAnchor, constant: -14),

            scrollView.topAnchor.constraint(equalTo: editorCard.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: editorCard.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: editorCard.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: editorCard.bottomAnchor),

            guideLabel.topAnchor.constraint(equalTo: editorCard.topAnchor, constant: 14),
            guideLabel.leadingAnchor.constraint(equalTo: editorCard.leadingAnchor, constant: 19),
            guideLabel.trailingAnchor.constraint(equalTo: editorCard.trailingAnchor, constant: -19),

            devIncludePDFCheckbox.leadingAnchor.constraint(equalTo: devPacketTabView.leadingAnchor, constant: 22),
            devIncludePDFCheckbox.bottomAnchor.constraint(equalTo: devPacketTabView.bottomAnchor, constant: -16),

            exportBtn.trailingAnchor.constraint(equalTo: devPacketTabView.trailingAnchor, constant: -22),
            exportBtn.centerYAnchor.constraint(equalTo: devIncludePDFCheckbox.centerYAnchor),

            exportStatusLabel.trailingAnchor.constraint(equalTo: exportBtn.leadingAnchor, constant: -10),
            exportStatusLabel.centerYAnchor.constraint(equalTo: devIncludePDFCheckbox.centerYAnchor)
        ])
    }

    // MARK: - Tab 3: Character Stats

    private func buildCharacterStatsTab() {
        let summaryStack = NSStackView(views: [
            makeSummaryPill(AppStrings.statsSummaryCharacters(statsReport.characters.count, lang)),
            makeSummaryPill(AppStrings.statsSummaryScenes(statsReport.totalScenes, lang)),
            makeSummaryPill(AppStrings.statsSummaryBlocks(statsReport.totalDialogueBlocks, lang)),
            makeSummaryPill(AppStrings.statsSummaryWords(statsReport.totalDialogueWords, lang))
        ])
        summaryStack.orientation = .horizontal
        summaryStack.spacing = 8
        summaryStack.translatesAutoresizingMaskIntoConstraints = false

        let tableCard = NSView()
        tableCard.wantsLayer = true
        tableCard.layer?.cornerRadius = 8
        tableCard.layer?.backgroundColor = palette.surfaceBg.cgColor
        tableCard.layer?.borderWidth = 1
        tableCard.layer?.borderColor = palette.borderColor.cgColor
        tableCard.translatesAutoresizingMaskIntoConstraints = false

        let headerRow = buildStatsHeaderRow()
        let headerLine = makeDivider()

        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.focusRingType = .none
        scroll.translatesAutoresizingMaskIntoConstraints = false

        let docView = FlippedStatsView()
        docView.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = docView

        let rowsStack = NSStackView()
        rowsStack.orientation = .vertical
        rowsStack.alignment = .leading
        rowsStack.spacing = 0
        rowsStack.translatesAutoresizingMaskIntoConstraints = false
        docView.addSubview(rowsStack)

        if statsReport.characters.isEmpty {
            let emptyLabel = NSTextField(labelWithString: AppStrings.statsEmptyState(lang))
            emptyLabel.font = .systemFont(ofSize: 12.5)
            emptyLabel.textColor = palette.secondaryText
            emptyLabel.translatesAutoresizingMaskIntoConstraints = false
            docView.addSubview(emptyLabel)
            NSLayoutConstraint.activate([
                emptyLabel.topAnchor.constraint(equalTo: docView.topAnchor, constant: 28),
                emptyLabel.centerXAnchor.constraint(equalTo: docView.centerXAnchor)
            ])
        } else {
            for (index, stat) in statsReport.characters.enumerated() {
                let row = buildStatsCharacterRow(stat: stat, isStriped: index % 2 == 1)
                rowsStack.addArrangedSubview(row)
                row.widthAnchor.constraint(equalTo: rowsStack.widthAnchor).isActive = true
            }
        }

        tableCard.addSubview(headerRow)
        tableCard.addSubview(headerLine)
        tableCard.addSubview(scroll)

        statsIncludePDFCheckbox.title = AppStrings.statsIncludeInPDF(lang)
        statsIncludePDFCheckbox.font = .systemFont(ofSize: 12)
        statsIncludePDFCheckbox.state = statsConfig.includeInPDFExport ? .on : .off
        statsIncludePDFCheckbox.target = self
        statsIncludePDFCheckbox.action = #selector(statsIncludePDFToggled)
        statsIncludePDFCheckbox.translatesAutoresizingMaskIntoConstraints = false

        for v in [summaryStack, tableCard, statsIncludePDFCheckbox] {
            statsTabView.addSubview(v)
        }

        NSLayoutConstraint.activate([
            summaryStack.topAnchor.constraint(equalTo: statsTabView.topAnchor, constant: 16),
            summaryStack.leadingAnchor.constraint(equalTo: statsTabView.leadingAnchor, constant: 22),
            summaryStack.trailingAnchor.constraint(lessThanOrEqualTo: statsTabView.trailingAnchor, constant: -22),

            tableCard.topAnchor.constraint(equalTo: summaryStack.bottomAnchor, constant: 12),
            tableCard.leadingAnchor.constraint(equalTo: statsTabView.leadingAnchor, constant: 22),
            tableCard.trailingAnchor.constraint(equalTo: statsTabView.trailingAnchor, constant: -22),
            tableCard.bottomAnchor.constraint(equalTo: statsIncludePDFCheckbox.topAnchor, constant: -14),

            headerRow.topAnchor.constraint(equalTo: tableCard.topAnchor),
            headerRow.leadingAnchor.constraint(equalTo: tableCard.leadingAnchor),
            headerRow.trailingAnchor.constraint(equalTo: tableCard.trailingAnchor),
            headerRow.heightAnchor.constraint(equalToConstant: 32),

            headerLine.topAnchor.constraint(equalTo: headerRow.bottomAnchor),
            headerLine.leadingAnchor.constraint(equalTo: tableCard.leadingAnchor),
            headerLine.trailingAnchor.constraint(equalTo: tableCard.trailingAnchor),

            scroll.topAnchor.constraint(equalTo: headerLine.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: tableCard.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: tableCard.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: tableCard.bottomAnchor),

            docView.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            docView.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            docView.trailingAnchor.constraint(equalTo: scroll.contentView.trailingAnchor),

            rowsStack.topAnchor.constraint(equalTo: docView.topAnchor),
            rowsStack.leadingAnchor.constraint(equalTo: docView.leadingAnchor),
            rowsStack.trailingAnchor.constraint(equalTo: docView.trailingAnchor),
            rowsStack.bottomAnchor.constraint(equalTo: docView.bottomAnchor),

            statsIncludePDFCheckbox.leadingAnchor.constraint(equalTo: statsTabView.leadingAnchor, constant: 22),
            statsIncludePDFCheckbox.bottomAnchor.constraint(equalTo: statsTabView.bottomAnchor, constant: -16)
        ])
    }

    private func makeSummaryPill(_ text: String) -> NSView {
        let container = NSView()
        container.wantsLayer = true
        container.layer?.cornerRadius = 6
        container.layer?.backgroundColor = palette.surfaceBg.cgColor
        container.layer?.borderWidth = 1
        container.layer?.borderColor = palette.borderColor.cgColor
        container.translatesAutoresizingMaskIntoConstraints = false

        let label = NSTextField(labelWithString: text)
        label.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        label.textColor = palette.secondaryText
        label.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(label)

        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: container.topAnchor, constant: 5),
            label.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -5),
            label.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 10),
            label.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -10)
        ])
        return container
    }

    private func buildStatsHeaderRow() -> NSView {
        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false

        let name = makeHeaderLabel(AppStrings.statsColCharacter(lang), align: .left)
        let scenes = makeHeaderLabel(AppStrings.statsColScenes(lang), align: .right)
        let blocks = makeHeaderLabel(AppStrings.statsColBlocksLines(lang), align: .right)
        let words = makeHeaderLabel(AppStrings.statsColWords(lang), align: .right)
        let share = makeHeaderLabel(AppStrings.statsColShare(lang), align: .right)

        for v in [name, scenes, blocks, words, share] { row.addSubview(v) }

        NSLayoutConstraint.activate([
            name.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 14),
            name.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            name.widthAnchor.constraint(equalToConstant: 196),

            scenes.leadingAnchor.constraint(equalTo: name.trailingAnchor, constant: 8),
            scenes.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            scenes.widthAnchor.constraint(equalToConstant: 62),

            blocks.leadingAnchor.constraint(equalTo: scenes.trailingAnchor, constant: 8),
            blocks.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            blocks.widthAnchor.constraint(equalToConstant: 110),

            words.leadingAnchor.constraint(equalTo: blocks.trailingAnchor, constant: 8),
            words.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            words.widthAnchor.constraint(equalToConstant: 68),

            share.leadingAnchor.constraint(equalTo: words.trailingAnchor, constant: 12),
            share.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -14),
            share.centerYAnchor.constraint(equalTo: row.centerYAnchor)
        ])
        return row
    }

    private func buildStatsCharacterRow(stat: CharacterStat, isStriped: Bool) -> NSView {
        let row = NSView()
        row.wantsLayer = true
        if isStriped {
            row.layer?.backgroundColor = (palette.isLight
                ? NSColor(rgb: 0x181715).withAlphaComponent(0.03)
                : NSColor(rgb: 0xF2EFE9).withAlphaComponent(0.025)).cgColor
        }
        row.translatesAutoresizingMaskIntoConstraints = false

        let name = NSTextField(labelWithString: stat.name)
        name.font = .systemFont(ofSize: 12.5, weight: .semibold)
        name.textColor = palette.primaryText
        name.lineBreakMode = .byTruncatingTail
        name.translatesAutoresizingMaskIntoConstraints = false

        let scenes = makeDigitLabel("\(stat.scenesAppeared)")
        let blocks = makeDigitLabel("\(stat.dialogueBlocks) / \(stat.dialogueLines)")
        let words = makeDigitLabel("\(stat.wordCount)")
        let bar = ProportionBarView(ratio: stat.dialogueShare, trackColor: palette.barTrack, fillColor: palette.accent)
        let pct = makeDigitLabel(stat.percentageText)

        for v in [name, scenes, blocks, words, bar, pct] { row.addSubview(v) }

        NSLayoutConstraint.activate([
            row.heightAnchor.constraint(equalToConstant: 34),

            name.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 14),
            name.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            name.widthAnchor.constraint(equalToConstant: 196),

            scenes.leadingAnchor.constraint(equalTo: name.trailingAnchor, constant: 8),
            scenes.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            scenes.widthAnchor.constraint(equalToConstant: 62),

            blocks.leadingAnchor.constraint(equalTo: scenes.trailingAnchor, constant: 8),
            blocks.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            blocks.widthAnchor.constraint(equalToConstant: 110),

            words.leadingAnchor.constraint(equalTo: blocks.trailingAnchor, constant: 8),
            words.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            words.widthAnchor.constraint(equalToConstant: 68),

            bar.leadingAnchor.constraint(equalTo: words.trailingAnchor, constant: 14),
            bar.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            bar.heightAnchor.constraint(equalToConstant: 12),

            pct.leadingAnchor.constraint(equalTo: bar.trailingAnchor, constant: 10),
            pct.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -14),
            pct.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            pct.widthAnchor.constraint(equalToConstant: 46)
        ])
        return row
    }

    private func makeHeaderLabel(_ text: String, align: NSTextAlignment) -> NSTextField {
        let label = NSTextField(labelWithString: text.uppercased(with: Locale(identifier: "en_US_POSIX")))
        label.font = .systemFont(ofSize: 10, weight: .semibold)
        label.textColor = palette.secondaryText
        label.alignment = align
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }

    private func makeDigitLabel(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        label.textColor = palette.secondaryText
        label.alignment = .right
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }

    private func makeDivider() -> NSView {
        let line = NSView()
        line.wantsLayer = true
        line.layer?.backgroundColor = palette.borderColor.cgColor
        line.translatesAutoresizingMaskIntoConstraints = false
        line.heightAnchor.constraint(equalToConstant: 1).isActive = true
        return line
    }

    // MARK: - State Sync & Actions

    private func updateMainTabVisibility() {
        let idx = tabControl.selectedSegment
        titlePageTabView.isHidden = idx != 0
        devPacketTabView.isHidden = idx != 1
        statsTabView.isHidden = idx != 2
    }

    private func updateTitlePageState() {
        let current = currentTitlePage
        preview.page = current
        preview.language = lang
        preview.needsDisplay = true
        let canSave = Self.canSave(
            currentTitlePage: current,
            initialTitlePage: initialTitlePage,
            didEditTitlePage: didEditTitlePageFields
        )
        saveButton?.isEnabled = canSave
        validationHintLabel.isHidden = canSave
    }

    private func loadDevSection(_ section: DevelopmentSection) {
        currentSection = section
        let text = packet.text(for: section)
        devTextView.string = text
        guideLabel.stringValue = AppStrings.devSectionGuide(section, lang)
        targetBadgeLabel.stringValue = AppStrings.devSectionTargetBadge(section, lang)
        updateDevEditorIndicators()
    }

    private func updateDevEditorIndicators() {
        let text = devTextView.string
        guideLabel.isHidden = !text.isEmpty
        let count = DevelopmentPacket.wordCount(of: text)
        wordCountLabel.stringValue = AppStrings.devWordCount(count, targetMax: currentSection.targetWordMax, lang)
        if let range = currentSection.targetWordRange, count > 0 {
            if range.contains(count) {
                wordCountLabel.textColor = palette.success
            } else if count > range.upperBound {
                wordCountLabel.textColor = palette.accent
            } else {
                wordCountLabel.textColor = palette.secondaryText
            }
        } else {
            wordCountLabel.textColor = palette.secondaryText
        }
    }

    func controlTextDidChange(_ obj: Notification) {
        if let field = obj.object as? NSTextField, fields.contains(where: { $0 === field }) {
            didEditTitlePageFields = true
        }
        updateTitlePageState()
    }

    func textDidChange(_ notification: Notification) {
        guard (notification.object as? NSTextView) === devTextView else { return }
        packet.setText(devTextView.string, for: currentSection)
        updateDevEditorIndicators()
    }

    private func ensureCharacterStatsBuilt() {
        guard !hasBuiltStatsTab else { return }
        hasBuiltStatsTab = true
        if let doc = sourceDocument {
            statsReport = CharacterStatistics.compute(for: doc)
        }
        buildCharacterStatsTab()
    }

    @objc private func mainTabChanged() {
        packet.setText(devTextView.string, for: currentSection)
        if tabControl.selectedSegment == 2 {
            ensureCharacterStatsBuilt()
        }
        updateMainTabVisibility()
        if tabControl.selectedSegment == 1 {
            panel?.makeFirstResponder(devTextView)
        }
    }

    @objc private func devSectionChanged() {
        packet.setText(devTextView.string, for: currentSection)
        let sections = DevelopmentSection.allCases
        let idx = max(0, min(sections.count - 1, devSectionControl.selectedSegment))
        loadDevSection(sections[idx])
        panel?.makeFirstResponder(devTextView)
    }

    @objc private func devIncludePDFToggled() {
        packet.includeInPDFExport = (devIncludePDFCheckbox.state == .on)
    }

    @objc private func statsIncludePDFToggled() {
        statsConfig.includeInPDFExport = (statsIncludePDFCheckbox.state == .on)
    }

    @objc private func exportPacketPDFAction() {
        guard let panel else { return }
        packet.setText(devTextView.string, for: currentSection)
        let snapshotPacket = packet
        let snapshotTitlePage = currentTitlePage
        let exportLang = lang

        let rawTitle = snapshotTitlePage.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let baseName = rawTitle.isEmpty ? AppStrings.untitledDocument(exportLang) : rawTitle

        let savePanel = NSSavePanel()
        savePanel.allowedContentTypes = [.pdf]
        savePanel.nameFieldStringValue = "\(baseName) - \(AppStrings.hubTabDevelopmentPacket(exportLang)).pdf"
        savePanel.beginSheetModal(for: panel) { [weak self] response in
            guard let self, response == .OK, let url = savePanel.url else { return }
            self.exportStatusLabel.textColor = self.palette.secondaryText
            self.exportStatusLabel.stringValue = AppStrings.statusExporting(exportLang)
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                do {
                    let pdfData = try ScreenplayPDF.developmentPacketData(
                        snapshotPacket,
                        titlePage: snapshotTitlePage,
                        language: exportLang
                    )
                    try pdfData.write(to: url, options: .atomic)
                    DispatchQueue.main.async { [weak self] in
                        guard let self else { return }
                        self.exportStatusLabel.textColor = self.palette.success
                        self.exportStatusLabel.stringValue = AppStrings.statusExported(exportLang)
                    }
                } catch {
                    DispatchQueue.main.async { [weak self] in
                        guard let self else { return }
                        self.exportStatusLabel.textColor = self.palette.critical
                        self.exportStatusLabel.stringValue = AppStrings.statusExportFailed(exportLang)
                        self.panel?.presentError(error)
                    }
                }
            }
        }
    }

    @objc private func saveAction() {
        guard saveButton?.isEnabled != false else { return }
        packet.setText(devTextView.string, for: currentSection)
        let result = TitlePageHubResult(
            titlePage: currentTitlePage,
            developmentPacket: packet,
            characterStatsConfig: statsConfig
        )
        let onSave = saveHandler
        dismiss()
        onSave?(result)
    }

    func selectMainTabForTesting(_ index: Int) {
        tabControl.selectedSegment = index
        mainTabChanged()
    }

    func setDevelopmentPacketTextForTesting(_ text: String, section: DevelopmentSection) {
        if let idx = DevelopmentSection.allCases.firstIndex(of: section) {
            devSectionControl.selectedSegment = idx
            devSectionChanged()
        }
        devTextView.string = text
        textDidChange(Notification(name: NSText.didChangeNotification, object: devTextView))
    }

    func setTitlePageFieldForTesting(index: Int, value: String) {
        guard fields.indices.contains(index) else { return }
        fields[index].stringValue = value
        controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: fields[index]))
    }

    func setStatsIncludePDFForTesting(_ enabled: Bool) {
        statsIncludePDFCheckbox.state = enabled ? .on : .off
        statsIncludePDFToggled()
    }

    @objc private func cancelAction() {
        dismiss()
    }

    private func dismiss() {
        NotificationCenter.default.removeObserver(self)
        guard let panel else { return }
        self.panel = nil
        panel.delegate = nil
        parentWindow?.endSheet(panel)
        let onDismiss = dismissHandler
        dismissHandler = nil
        saveHandler = nil
        sourceDocument = nil
        onDismiss?()
    }
}
