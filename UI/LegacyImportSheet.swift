import AppKit
import UniformTypeIdentifiers

@MainActor
enum LegacyImportSheet {
    static func apply(_ plan: [Transform], name: String, adapter: TextSystemAdapter) {
        guard !plan.isEmpty else { return }
        let original = plan.map(\.originalText).joined().replacingOccurrences(of: "\r\n",with: "\n").replacingOccurrences(of: "\r",with: "\n")
        let raw = original.components(separatedBy: "\n").map { ScriptElement(type: .action,runs: [TextRun(text: $0)]) }
        var doc = adapter.document
        let e = doc.episodes.count
        doc.episodes.append(Episode(title: name,acts: [Act(scenes: [Scene(elements: raw)])]))
        adapter.commit(doc, episode: e)
        doc.episodes[e].acts[0].scenes = ScreenplayNormalizer.scenes(plan)
        adapter.commit(doc, episode: e)
        adapter.navigate(episode: e)
    }
    static func show(_ window: NSWindow, adapter: TextSystemAdapter) {
        let open = NSOpenPanel(); open.allowedContentTypes = [.plainText]
        open.beginSheetModal(for: window) { result in
            guard result == .OK, let url = open.url else { return }
            preview(url: url, in: window, adapter: adapter)
        }
    }

    static func preview(url: URL, in window: NSWindow, adapter: TextSystemAdapter) {
        do {
            let lang = AppLanguage.current
            let plan = try ScreenplayNormalizer.plan(Data(contentsOf: url))
            guard !plan.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
            let alert = NSAlert(); alert.messageText = AppStrings.legacyImportTitle(lang)
            let body = NSView(frame: NSRect(x: 0,y: 0,width: 700,height: 380))
            let formatted = plan.map { record in
                let label = [
                    Confidence.exact: AppStrings.confidenceExact(lang),
                    .contextual: AppStrings.confidenceContextual(lang),
                    .ambiguous: AppStrings.confidenceAmbiguous(lang)
                ][record.confidence]!
                return record.proposedElements.map(\.text).joined(separator: "\n") + "\n" + label + (record.diagnostic.map { " · " + $0 } ?? "") + "\n"
            }.joined(separator: "\n")
            for (i, text) in [plan.map(\.originalText).joined(), formatted].enumerated() {
                let x = i*355
                let label = NSTextField(labelWithString: i == 0 ? AppStrings.legacyOriginal(lang) : AppStrings.legacyProposed(lang))
                label.frame = NSRect(x: x,y: 355,width: 340,height: 20); body.addSubview(label)
                let scroll = NSScrollView(frame: NSRect(x: x,y: 0,width: 345,height: 350))
                scroll.focusRingType = .none
                let view = NSTextView(frame: scroll.bounds); view.isEditable = false; view.font = NSFont(name: "Courier", size: 12)
                view.textColor = .labelColor; view.backgroundColor = .textBackgroundColor; view.drawsBackground = true
                view.string = text; view.isVerticallyResizable = true; view.textContainer?.widthTracksTextView = true
                scroll.hasVerticalScroller = true; scroll.documentView = view; body.addSubview(scroll)
            }
            alert.accessoryView = body; alert.addButton(withTitle: AppStrings.applyButton(lang)); alert.addButton(withTitle: AppStrings.cancelButton(lang))
            alert.beginSheetModal(for: window) { if $0 == .alertFirstButtonReturn { apply(plan,name: url.deletingPathExtension().lastPathComponent,adapter: adapter) } }
        } catch { NSApp.presentError(error) }
    }
}
