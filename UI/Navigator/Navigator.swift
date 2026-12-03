import AppKit

struct AutoSceneItem: Equatable {
    let id: UUID
    let title: String
    let episode: Int
    let act: Int
    let scene: Int
    let elementIndex: Int
}

@MainActor
private final class NavigatorOutlineView: NSOutlineView {
    var onReturn: (() -> Void)?
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 36 || event.keyCode == 76 { onReturn?(); return }
        super.keyDown(with: event)
    }
}

@MainActor
final class Navigator: NSView, NSOutlineViewDataSource, NSOutlineViewDelegate, NSMenuDelegate {
    enum NodeKind: Equatable {
        case project
        case episode
        case scene
    }

    final class Node: Hashable {
        static func == (lhs: Node, rhs: Node) -> Bool {
            lhs.id == rhs.id
                && lhs.kind == rhs.kind
                && lhs.label == rhs.label
                && lhs.e == rhs.e
                && lhs.a == rhs.a
                && lhs.s == rhs.s
                && lhs.elementIndex == rhs.elementIndex
                && lhs.children == rhs.children
        }

        func hash(into hasher: inout Hasher) {
            hasher.combine(id)
        }
        let kind: NodeKind
        let label: String
        let id: UUID
        let e: Int?
        let a: Int?
        let s: Int?
        let elementIndex: Int?
        let children: [Node]

        init(kind: NodeKind, label: String, id: UUID,
             e: Int? = nil, a: Int? = nil, s: Int? = nil, elementIndex: Int? = nil,
             children: [Node] = []) {
            self.kind = kind
            self.label = label
            self.id = id
            self.e = e
            self.a = a
            self.s = s
            self.elementIndex = elementIndex
            self.children = children
        }
    }

    static func isSeries(_ document: StudioDocument) -> Bool {
        if document.episodes.count > 1 { return true }
        if document.customData["projectType"] == .string("series") { return true }
        return DocumentTemplate.parseMetadata(from: document.customData[StudioDocument.templateCustomDataKey]).isMultiEpisode
    }

    static func extractScenes(in document: StudioDocument, episodeIndex: Int) -> [AutoSceneItem] {
        guard document.episodes.indices.contains(episodeIndex) else { return [] }
        let episode = document.episodes[episodeIndex]
        var items: [AutoSceneItem] = []
        for (a, act) in episode.acts.enumerated() {
            for (s, scene) in act.scenes.enumerated() {
                for (i, element) in scene.elements.enumerated() where element.type == .sceneHeading {
                    let trimmed = element.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else { continue }
                    items.append(AutoSceneItem(
                        id: element.id,
                        title: trimmed,
                        episode: episodeIndex,
                        act: a,
                        scene: s,
                        elementIndex: i
                    ))
                }
            }
        }
        return items
    }

    static func buildTree(document: StudioDocument, rootTitle: String, language: AppLanguage = .current) -> Node {
        let resolvedTitle = rootTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? AppStrings.navigatorRoot(language)
            : rootTitle

        if isSeries(document) {
            let usesChapters = document.layoutMode.usesChapterLabels
            let episodeNodes = document.episodes.enumerated().map { e, ep in
                let scenes = extractScenes(in: document, episodeIndex: e).map { item in
                    Node(kind: .scene, label: item.title, id: item.id,
                         e: item.episode, a: item.act, s: item.scene, elementIndex: item.elementIndex)
                }
                let epTitle = ep.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? (usesChapters ? AppStrings.chapterDefault(e + 1, language) : AppStrings.episodeDefault(e + 1, language))
                    : ep.title
                return Node(kind: .episode, label: epTitle, id: ep.id, e: e, children: scenes)
            }
            return Node(kind: .project, label: resolvedTitle, id: document.documentID, children: episodeNodes)
        } else {
            let scenes = extractScenes(in: document, episodeIndex: 0).map { item in
                Node(kind: .scene, label: item.title, id: item.id,
                     e: item.episode, a: item.act, s: item.scene, elementIndex: item.elementIndex)
            }
            return Node(kind: .project, label: resolvedTitle, id: document.documentID, children: scenes)
        }
    }

    let adapter: TextSystemAdapter
    var titleProvider: (() -> String)?
    var hasFileURL: (() -> Bool)?
    var onShowInFinder: (() -> Void)?
    var onRenameDocument: (() -> Void)?
    var onDuplicateDocument: (() -> Void)?
    var onCopyPath: (() -> Void)?

    private let outline = NavigatorOutlineView()
    private let headerLabel = NSTextField(labelWithString: "")
    private let headerDivider = NSView()
    private let rightBorder = NSView()
    private lazy var addEpisodeIconButton = StudioHoverIconButton(
        symbolName: "plus",
        pointSize: 12,
        weight: .semibold,
        palette: .current,
        cornerRadius: 5,
        target: self,
        action: #selector(addEpisode)
    )
    private struct RefreshSignature: Equatable {
        let structureRevision: UInt64
        let activeEpisode: Int
        let rootTitle: String
        let language: AppLanguage
        let isSeries: Bool
        let usesChapters: Bool
    }

    private let contextMenu = NSMenu()
    private var tree: Node?
    private var lastRefreshSignature: RefreshSignature?
    private var isRefreshing = false
    private var contextEpisodeIndex: Int?

    init(_ adapter: TextSystemAdapter) {
        self.adapter = adapter
        super.init(frame: .zero)
        wantsLayer = true

        let header = NSView()
        header.translatesAutoresizingMaskIntoConstraints = false
        headerDivider.translatesAutoresizingMaskIntoConstraints = false
        headerDivider.wantsLayer = true

        headerLabel.translatesAutoresizingMaskIntoConstraints = false
        headerLabel.font = .systemFont(ofSize: 10.5, weight: .semibold)

        header.addSubview(headerLabel)
        header.addSubview(addEpisodeIconButton)
        header.addSubview(headerDivider)

        let col = NSTableColumn(identifier: .init("series"))
        col.width = 275
        outline.addTableColumn(col)
        outline.outlineTableColumn = col
        outline.headerView = nil
        outline.backgroundColor = .clear
        outline.dataSource = self
        outline.delegate = self
        outline.target = self
        outline.doubleAction = #selector(focusEditor)
        outline.onReturn = { [weak self] in self?.focusEditor() }
        outline.rowSizeStyle = .small
        outline.focusRingType = .none

        contextMenu.autoenablesItems = false
        contextMenu.delegate = self
        outline.menu = contextMenu

        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.focusRingType = .none
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.documentView = outline
        scroll.translatesAutoresizingMaskIntoConstraints = false

        rightBorder.translatesAutoresizingMaskIntoConstraints = false
        rightBorder.wantsLayer = true

        addSubview(header)
        addSubview(scroll)
        addSubview(rightBorder)

        let headerLeading = headerLabel.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 14)
        headerLeading.priority = .defaultHigh
        let addTrailing = addEpisodeIconButton.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -10)
        addTrailing.priority = .defaultHigh
        let addWidth = addEpisodeIconButton.widthAnchor.constraint(equalToConstant: 24)
        addWidth.priority = .defaultHigh
        let scrollTrailing = scroll.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -1)
        scrollTrailing.priority = .defaultHigh
        let borderWidth = rightBorder.widthAnchor.constraint(equalToConstant: 1)
        borderWidth.priority = .defaultHigh

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: topAnchor),
            header.leadingAnchor.constraint(equalTo: leadingAnchor),
            header.trailingAnchor.constraint(equalTo: trailingAnchor),
            header.heightAnchor.constraint(equalToConstant: 32),

            headerLeading,
            headerLabel.centerYAnchor.constraint(equalTo: header.centerYAnchor),

            addTrailing,
            addEpisodeIconButton.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            addWidth,
            addEpisodeIconButton.heightAnchor.constraint(equalToConstant: 24),

            headerDivider.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            headerDivider.trailingAnchor.constraint(equalTo: header.trailingAnchor),
            headerDivider.bottomAnchor.constraint(equalTo: header.bottomAnchor),
            headerDivider.heightAnchor.constraint(equalToConstant: 1),

            scroll.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 4),
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollTrailing,
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor),

            rightBorder.topAnchor.constraint(equalTo: topAnchor),
            rightBorder.bottomAnchor.constraint(equalTo: bottomAnchor),
            rightBorder.trailingAnchor.constraint(equalTo: trailingAnchor),
            borderWidth
        ])

        applyAppTheme()
        applyLocalization()
        refresh()
    }

    required init?(coder: NSCoder) { fatalError() }

    func applyAppTheme() {
        let palette = StudioSheetPalette.current
        layer?.backgroundColor = palette.surfaceBg.cgColor
        headerDivider.layer?.backgroundColor = palette.borderColor.cgColor
        rightBorder.layer?.backgroundColor = palette.borderColor.cgColor
        headerLabel.textColor = palette.secondaryText
        addEpisodeIconButton.refreshTheme(palette)
        outline.needsDisplay = true
    }

    func applyLocalization() {
        let lang = AppLanguage.current
        updateHeader(lang: lang)
        refresh()
    }

    private func updateHeader(lang: AppLanguage = AppLanguage.current) {
        let series = Self.isSeries(adapter.document)
        let usesChapters = adapter.document.layoutMode.usesChapterLabels
        if series {
            headerLabel.stringValue = usesChapters ? AppStrings.navigatorChaptersHeader(lang) : AppStrings.navigatorSeriesHeader(lang)
        } else {
            headerLabel.stringValue = usesChapters ? AppStrings.navigatorSectionsHeader(lang) : AppStrings.navigatorScenesHeader(lang)
        }
        let addTooltip = usesChapters ? AppStrings.navigatorNewChapterTooltip(lang) : AppStrings.navigatorNewEpisodeTooltip(lang)
        addEpisodeIconButton.toolTip = addTooltip
        addEpisodeIconButton.setAccessibilityLabel(addTooltip)
        addEpisodeIconButton.isHidden = !series
    }

    func refresh() {
        let lang = AppLanguage.current
        let doc = adapter.document
        let rootTitle = titleProvider?() ?? (doc.titlePage.title.isEmpty ? AppStrings.navigatorRoot(lang) : doc.titlePage.title)
        let signature = RefreshSignature(
            structureRevision: adapter.structureRevision,
            activeEpisode: adapter.activeEpisode,
            rootTitle: rootTitle,
            language: lang,
            isSeries: Self.isSeries(doc),
            usesChapters: doc.layoutMode.usesChapterLabels
        )
        if tree != nil && lastRefreshSignature == signature {
            return
        }
        lastRefreshSignature = signature
        updateHeader(lang: lang)

        let selectedID = outline.selectedRow >= 0 ? (outline.item(atRow: outline.selectedRow) as? Node)?.id : nil
        let opened = Set((0..<outline.numberOfRows).compactMap { i -> UUID? in
            guard let n = outline.item(atRow: i) as? Node, outline.isItemExpanded(n) else { return nil }
            return n.id
        })
        let initial = tree == nil
        let next = Self.buildTree(document: doc, rootTitle: rootTitle, language: lang)
        guard tree != next else { return }

        isRefreshing = true
        defer { isRefreshing = false }
        tree = next
        outline.reloadData()

        func expand(_ node: Node) {
            let isRoot = node.kind == .project
            let isActiveEpisode = node.kind == .episode && node.e == adapter.activeEpisode
            if isRoot || opened.contains(node.id) || isActiveEpisode || (initial && node.e == adapter.activeEpisode) {
                outline.expandItem(node)
                node.children.forEach(expand)
            }
        }
        if let tree { expand(tree) }

        if let selectedID {
            for row in 0..<outline.numberOfRows {
                if let n = outline.item(atRow: row) as? Node, n.id == selectedID {
                    outline.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
                    break
                }
            }
        }
    }

    var outlineViewForTesting: NSOutlineView { outline }
    var selectedNodeIDForTesting: UUID? {
        guard outline.selectedRow >= 0,
              let node = outline.item(atRow: outline.selectedRow) as? Node else { return nil }
        return node.id
    }

    func focusActiveScene() {
        refresh()
        if let root = tree {
            outline.expandItem(root)
            for child in root.children where child.kind == .episode && child.e == adapter.activeEpisode {
                outline.expandItem(child)
            }
        }

        let activeEpisode = adapter.activeEpisode
        var activeSceneID: UUID?
        let rows = adapter.projection.rows
        if !rows.isEmpty {
            let caretLoc = adapter.view?.selectedRange().location ?? 0
            let currentRow = adapter.projection.row(at: caretLoc)
            for idx in stride(from: currentRow, through: 0, by: -1) {
                let element = adapter.document[rows[idx]]
                if element.type == .sceneHeading,
                   !element.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    activeSceneID = element.id
                    break
                }
            }
        }

        var targetRow: Int?
        if let activeSceneID {
            for row in 0..<outline.numberOfRows {
                if let node = outline.item(atRow: row) as? Node,
                   node.kind == .scene,
                   node.e == activeEpisode,
                   node.id == activeSceneID {
                    targetRow = row
                    break
                }
            }
        }
        if targetRow == nil {
            for row in 0..<outline.numberOfRows {
                if let node = outline.item(atRow: row) as? Node,
                   node.kind == .scene,
                   node.e == activeEpisode {
                    targetRow = row
                    break
                }
            }
        }
        if targetRow == nil {
            for row in 0..<outline.numberOfRows {
                if let node = outline.item(atRow: row) as? Node,
                   node.kind == .episode,
                   node.e == activeEpisode {
                    targetRow = row
                    break
                }
            }
        }
        if targetRow == nil, outline.numberOfRows > 0 {
            targetRow = 0
        }

        if let targetRow {
            isRefreshing = true
            outline.selectRowIndexes(IndexSet(integer: targetRow), byExtendingSelection: false)
            outline.scrollRowToVisible(targetRow)
            isRefreshing = false
        }
        window?.makeFirstResponder(outline)
    }

    // MARK: - NSOutlineViewDataSource & Delegate

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        (item as? Node)?.children.count ?? (tree == nil ? 0 : 1)
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        (item as? Node)?.children[index] ?? tree!
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        !(item as! Node).children.isEmpty
    }

    func outlineView(_ outlineView: NSOutlineView, objectValueFor tableColumn: NSTableColumn?, byItem item: Any?) -> Any? {
        (item as? Node)?.label
    }

    func outlineViewSelectionDidChange(_ notification: Notification) {
        guard !isRefreshing, outline.selectedRow >= 0,
              let node = outline.item(atRow: outline.selectedRow) as? Node else { return }
        switch node.kind {
        case .project:
            break
        case .episode:
            if let e = node.e {
                adapter.navigate(episode: e, focus: false)
            }
        case .scene:
            if let e = node.e {
                adapter.navigate(episode: e, act: node.a, scene: node.s, elementIndex: node.elementIndex, focus: false)
            }
        }
    }

    // MARK: - NSMenuDelegate (Context Menu)

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let lang = AppLanguage.current
        let row = outline.clickedRow
        guard row >= 0, let node = outline.item(atRow: row) as? Node else { return }
        let fileExists = hasFileURL?() ?? false

        let usesChapters = adapter.document.layoutMode.usesChapterLabels
        let newUnitTitle = usesChapters ? AppStrings.contextNewChapter(lang) : AppStrings.contextNewEpisode(lang)

        switch node.kind {
        case .project:
            if Self.isSeries(adapter.document) {
                let newEp = NSMenuItem(title: newUnitTitle, action: #selector(addEpisode), keyEquivalent: "")
                newEp.target = self
                menu.addItem(newEp)
                menu.addItem(.separator())
            }
            let showFinder = NSMenuItem(title: AppStrings.contextShowInFinder(lang), action: #selector(triggerShowInFinder), keyEquivalent: "")
            showFinder.target = self
            showFinder.isEnabled = fileExists
            menu.addItem(showFinder)

            let rename = NSMenuItem(title: AppStrings.contextRename(lang), action: #selector(triggerRenameDocument), keyEquivalent: "")
            rename.target = self
            menu.addItem(rename)

            let duplicate = NSMenuItem(title: AppStrings.contextDuplicate(lang), action: #selector(triggerDuplicateDocument), keyEquivalent: "")
            duplicate.target = self
            menu.addItem(duplicate)

            let copyPath = NSMenuItem(title: AppStrings.contextCopyPath(lang), action: #selector(triggerCopyPath), keyEquivalent: "")
            copyPath.target = self
            copyPath.isEnabled = fileExists
            menu.addItem(copyPath)

        case .episode:
            contextEpisodeIndex = node.e
            let newEp = NSMenuItem(title: newUnitTitle, action: #selector(addEpisode), keyEquivalent: "")
            newEp.target = self
            menu.addItem(newEp)

            let renameEp = NSMenuItem(title: AppStrings.contextRename(lang), action: #selector(renameEpisode), keyEquivalent: "")
            renameEp.target = self
            menu.addItem(renameEp)

            let deleteEp = NSMenuItem(title: AppStrings.contextDelete(lang), action: #selector(deleteEpisode), keyEquivalent: "")
            deleteEp.target = self
            deleteEp.isEnabled = adapter.document.episodes.count > 1
            menu.addItem(deleteEp)

            menu.addItem(.separator())

            let showFinder = NSMenuItem(title: AppStrings.contextShowInFinder(lang), action: #selector(triggerShowInFinder), keyEquivalent: "")
            showFinder.target = self
            showFinder.isEnabled = fileExists
            menu.addItem(showFinder)

        case .scene:
            let showFinder = NSMenuItem(title: AppStrings.contextShowInFinder(lang), action: #selector(triggerShowInFinder), keyEquivalent: "")
            showFinder.target = self
            showFinder.isEnabled = fileExists
            menu.addItem(showFinder)
        }
    }

    @objc private func focusEditor() {
        if let view = adapter.view { view.window?.makeFirstResponder(view) }
    }

    @objc private func triggerShowInFinder() { onShowInFinder?() }
    @objc private func triggerRenameDocument() { onRenameDocument?() }
    @objc private func triggerDuplicateDocument() { onDuplicateDocument?() }
    @objc private func triggerCopyPath() { onCopyPath?() }

    @objc func addEpisode() {
        let nextIndex = adapter.document.episodes.count
        adapter.mutateDocument(episode: nextIndex) { doc in
            doc.customData["projectType"] = .string("series")
            let defaultTitle = doc.layoutMode.usesChapterLabels
                ? AppStrings.chapterDefault(doc.episodes.count + 1)
                : AppStrings.episodeDefault(doc.episodes.count + 1)
            doc.episodes.append(Episode(title: defaultTitle))
        }
        refresh()
        adapter.navigate(episode: nextIndex)
    }

    @objc private func renameEpisode() {
        guard let index = contextEpisodeIndex,
              adapter.document.episodes.indices.contains(index),
              let window = self.window else { return }
        let lang = AppLanguage.current
        let alert = NSAlert()
        alert.messageText = adapter.document.layoutMode.usesChapterLabels
            ? AppStrings.renameChapterTitle(lang)
            : AppStrings.renameEpisodeTitle(lang)
        alert.addButton(withTitle: AppStrings.renameButton(lang))
        alert.addButton(withTitle: AppStrings.cancelButton(lang))
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = adapter.document.episodes[index].title
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .alertFirstButtonReturn else { return }
            let trimmed = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, self.adapter.document.episodes.indices.contains(index) else { return }
            self.adapter.mutateDocument { doc in
                guard doc.episodes.indices.contains(index) else { return }
                doc.episodes[index].title = trimmed
            }
            self.refresh()
        }
    }

    @objc private func deleteEpisode() {
        guard let index = contextEpisodeIndex,
              adapter.document.episodes.count > 1,
              adapter.document.episodes.indices.contains(index) else { return }
        let nextEpisode = min(adapter.activeEpisode, adapter.document.episodes.count - 2)
        adapter.mutateDocument(episode: nextEpisode) { doc in
            guard doc.episodes.count > 1, doc.episodes.indices.contains(index) else { return }
            doc.episodes.remove(at: index)
        }
        refresh()
        adapter.navigate(episode: nextEpisode)
    }
}
