import CoreText
import Foundation

enum PrintDrawing {
    enum Alignment { case left, center, right }

    static func text(_ value: String, at x: CGFloat, top: CGFloat, in context: CGContext,
                     font: CTFont = ElementMetrics.font, align: Alignment = .left,
                     limit: CGFloat? = nil, underline: Bool = false) {
        guard !value.isEmpty else { return }
        let line = CTLineCreateWithAttributedString(LineMeasurer.attributed(value, font: font, underline: underline))
        let rawWidth = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        let width = max(0, rawWidth - CGFloat(CTLineGetTrailingWhitespaceWidth(line)))
        let scale = min(1, (limit ?? max(1, width)) / max(1, width))
        let origin = x - (align == .center ? width * scale / 2 : align == .right ? width * scale : 0)
        context.saveGState()
        context.setFillColor(gray: 0, alpha: 1)
        context.textMatrix = CGAffineTransform(scaleX: scale, y: 1)
        context.textPosition = CGPoint(x: origin, y: A4Geometry.height - top - CTFontGetAscent(font))
        CTLineDraw(line, context)
        context.restoreGState()
    }

    static func paper(in context: CGContext) {
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(A4Geometry.mediaBox)
    }
}

enum TitlePagePrint {
    static func hasContent(_ p: TitlePage) -> Bool {
        [p.title, p.author, p.episodeDraft, p.basedOn, p.date, p.contact.location, p.contact.email, p.contact.phone]
            .compactMap { $0 }.contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    static func formatBasedOn(_ raw: String, language: AppLanguage = .current) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let lowered = trimmed.precomposedStringWithCanonicalMapping.lowercased()
        if lowered.hasPrefix("bazuar në ") || lowered.hasPrefix("based on ")
            || lowered.hasPrefix("bazuar në:") || lowered.hasPrefix("based on:")
            || lowered == "bazuar në" || lowered == "based on" {
            return trimmed
        }
        return AppStrings.titlePageBasedOnPrefix(language) + trimmed
    }

    static func draw(_ page: TitlePage, language: AppLanguage = .current, in context: CGContext) {
        PrintDrawing.paper(in: context)
        func line(_ text: String?, _ y: CGFloat, _ size: CGFloat, _ name: String = "Courier",
                  _ alignment: PrintDrawing.Alignment = .center) {
            guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            let x = alignment == .center ? A4Geometry.width / 2 : alignment == .left ? 48 : A4Geometry.width - 48
            PrintDrawing.text(text, at: x, top: y, in: context,
                              font: CTFontCreateWithName(name as CFString, size, nil), align: alignment,
                              limit: alignment == .center ? A4Geometry.width - 96 : A4Geometry.width / 2 - 54)
        }
        // A monochrome signature keeps the exported cover print-ready.
        context.setFillColor(gray: 0, alpha: 1)
        for i in 0..<3 {
            context.fill(CGRect(x: A4Geometry.width / 2 - 24 + CGFloat(i * 17),
                                y: A4Geometry.height - 37, width: 14, height: 2))
        }
        line(ElementType.sceneHeading.normalize(page.title), 310, 14, "Courier-Bold")
        line(page.episodeDraft, 345, 11)
        let basedOn = formatBasedOn(page.basedOn ?? "", language: language)
        if !basedOn.isEmpty { line(basedOn, 370, 10, "Courier-Oblique") }
        let author = page.author.trimmingCharacters(in: .whitespacesAndNewlines)
        if !author.isEmpty { line(AppStrings.titlePageWrittenBy(language), 425, 11) }
        line(author, 448, 11.5, "Courier-Bold")
        let contact = [page.contact.location, page.contact.email, page.contact.phone]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        for (index, value) in contact.enumerated() { line(value, 735 + CGFloat(index * 13), 9.5, "Courier", .left) }
        line(page.date, 746, 9.5, "Courier", .right)
        line("1564 STUDIO · A4", 780, 8, "Courier", .right)
    }
}

enum DevelopmentPacketPrint {
    private static let margin: CGFloat = 72
    private static let contentWidth: CGFloat = A4Geometry.width - margin * 2
    private static let maxY: CGFloat = A4Geometry.height - margin

    private static func serifFont(size: CGFloat, bold: Bool = false, italic: Bool = false) -> CTFont {
        let name: String
        if bold {
            name = "Georgia-Bold"
        } else if italic {
            name = "Georgia-Italic"
        } else {
            name = "Georgia"
        }
        return CTFontCreateWithName(name as CFString, size, nil)
    }

    private static func wrapParagraph(_ paragraph: String, font: CTFont, width: CGFloat) -> [String] {
        let normalized = paragraph.precomposedStringWithCanonicalMapping
        if normalized.isEmpty { return [""] }
        let attributed = LineMeasurer.attributed(normalized, font: font)
        let typesetter = CTTypesetterCreateWithAttributedString(attributed)
        let ns = normalized as NSString
        let totalLength = ns.length
        var lines: [String] = []
        var offset = 0
        while offset < totalLength {
            var count = CTTypesetterSuggestLineBreak(typesetter, offset, Double(width))
            if count <= 0 {
                count = CTTypesetterSuggestClusterBreak(typesetter, offset, Double(width))
            }
            if count <= 0 {
                count = 1
            }
            let slice = ns.substring(with: NSRange(location: offset, length: min(count, totalLength - offset)))
                .trimmingCharacters(in: CharacterSet(charactersIn: "\r\n"))
            lines.append(slice)
            offset += count
            while offset < totalLength {
                let ch = ns.character(at: offset)
                if ch == 0x20 { // skip leading spaces introduced at wrap boundary
                    offset += 1
                } else {
                    break
                }
            }
        }
        return lines
    }

    static func draw(_ packet: DevelopmentPacket, titlePage: TitlePage, language: AppLanguage, in context: CGContext) {
        let bodyFont = serifFont(size: 12)
        let sectionFont = serifFont(size: 12, bold: true)
        let titleFont = serifFont(size: 16, bold: true)
        let subtitleFont = serifFont(size: 10.5, italic: true)
        let metaFont = CTFontCreateWithName("Courier" as CFString, 9.5, nil)
        let lineHeight: CGFloat = 18

        var pageNumber = 0
        var y: CGFloat = margin

        func beginNewPage() {
            if pageNumber > 0 {
                context.endPDFPage()
            }
            pageNumber += 1
            context.beginPDFPage(nil)
            PrintDrawing.paper(in: context)
            if pageNumber > 1 {
                PrintDrawing.text("\(pageNumber).", at: A4Geometry.width - margin, top: 36, in: context, font: metaFont, align: .right)
            }
            y = margin
        }

        func ensureSpace(_ height: CGFloat) {
            if y + height > maxY {
                beginNewPage()
            }
        }

        beginNewPage()

        // Studio header block on first page
        PrintDrawing.text(AppStrings.devPacketPDFTitle(language), at: margin, top: y, in: context, font: metaFont, align: .left)
        PrintDrawing.text("1564 STUDIO · A4", at: A4Geometry.width - margin, top: y, in: context, font: metaFont, align: .right)
        y += 18

        let docTitle = titlePage.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayTitle = docTitle.isEmpty ? AppStrings.untitledDocument(language) : docTitle
        PrintDrawing.text(displayTitle, at: margin, top: y, in: context, font: titleFont, align: .left, limit: contentWidth)
        y += 24

        let author = titlePage.author.trimmingCharacters(in: .whitespacesAndNewlines)
        if !author.isEmpty {
            PrintDrawing.text(author, at: margin, top: y, in: context, font: subtitleFont, align: .left, limit: contentWidth)
            y += 18
        }

        context.saveGState()
        context.setFillColor(gray: 0.15, alpha: 1)
        context.fill(CGRect(x: margin, y: A4Geometry.height - (y + 4), width: contentWidth, height: 0.75))
        context.restoreGState()
        y += 22

        let nonEmptySections = DevelopmentSection.allCases.filter {
            !packet.text(for: $0).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }

        if nonEmptySections.isEmpty {
            PrintDrawing.text(AppStrings.devPacketEmptyNotice(language), at: margin, top: y, in: context, font: subtitleFont, align: .left, limit: contentWidth)
        } else {
            for (sectionIndex, section) in nonEmptySections.enumerated() {
                if sectionIndex > 0 {
                    y += 12
                }
                ensureSpace(lineHeight * 3)

                let heading = AppStrings.devSectionTitle(section, language)
                    .uppercased(with: Locale(identifier: "en_US_POSIX"))
                let wordCountText = AppStrings.devWordCount(packet.wordCount(for: section), targetMax: section.targetWordMax, language)
                PrintDrawing.text(heading, at: margin, top: y, in: context, font: sectionFont, align: .left)
                PrintDrawing.text(wordCountText, at: A4Geometry.width - margin, top: y + 1, in: context, font: metaFont, align: .right)
                y += 16

                context.saveGState()
                context.setFillColor(gray: 0.75, alpha: 1)
                context.fill(CGRect(x: margin, y: A4Geometry.height - (y + 1), width: contentWidth, height: 0.5))
                context.restoreGState()
                y += 10

                let rawContent = packet.text(for: section)
                    .replacingOccurrences(of: "\r\n", with: "\n")
                    .replacingOccurrences(of: "\r", with: "\n")
                let paragraphs = rawContent.components(separatedBy: "\n")

                for paragraph in paragraphs {
                    let trimmedLine = paragraph.trimmingCharacters(in: .whitespaces)
                    if trimmedLine.isEmpty {
                        y += lineHeight * 0.55
                        continue
                    }
                    let wrapped = wrapParagraph(paragraph, font: bodyFont, width: contentWidth)
                    for line in wrapped {
                        ensureSpace(lineHeight)
                        PrintDrawing.text(line, at: margin, top: y, in: context, font: bodyFont, align: .left, limit: contentWidth)
                        y += lineHeight
                    }
                    y += 4
                }
            }
        }

        context.endPDFPage()
    }
}

enum CharacterStatisticsPrint {
    private static let margin: CGFloat = 72
    private static let contentWidth: CGFloat = A4Geometry.width - margin * 2
    private static let maxY: CGFloat = A4Geometry.height - margin

    static func draw(_ report: CharacterStatisticsReport, titlePage: TitlePage, language: AppLanguage, in context: CGContext) {
        let titleFont = CTFontCreateWithName("Georgia-Bold" as CFString, 15, nil)
        let headerFont = CTFontCreateWithName("Courier-Bold" as CFString, 9.5, nil)
        let rowBoldFont = CTFontCreateWithName("Courier-Bold" as CFString, 10, nil)
        let rowFont = CTFontCreateWithName("Courier" as CFString, 10, nil)
        let metaFont = CTFontCreateWithName("Courier" as CFString, 9, nil)
        let rowHeight: CGFloat = 22

        let colNameX = margin
        let colScenesRightX = margin + 218
        let colBlocksRightX = margin + 294
        let colWordsRightX = margin + 350
        let colBarX = margin + 362
        let colBarWidth: CGFloat = 48
        let colShareRightX = A4Geometry.width - margin

        var pageNumber = 0
        var y: CGFloat = margin

        func drawTableHeader() {
            PrintDrawing.text(AppStrings.statsColCharacter(language).uppercased(with: Locale(identifier: "en_US_POSIX")), at: colNameX, top: y, in: context, font: headerFont, align: .left)
            PrintDrawing.text(AppStrings.statsColScenes(language).uppercased(with: Locale(identifier: "en_US_POSIX")), at: colScenesRightX, top: y, in: context, font: headerFont, align: .right)
            PrintDrawing.text(AppStrings.statsColBlocksLines(language).uppercased(with: Locale(identifier: "en_US_POSIX")), at: colBlocksRightX, top: y, in: context, font: headerFont, align: .right)
            PrintDrawing.text(AppStrings.statsColWords(language).uppercased(with: Locale(identifier: "en_US_POSIX")), at: colWordsRightX, top: y, in: context, font: headerFont, align: .right)
            PrintDrawing.text(AppStrings.statsColShare(language).uppercased(with: Locale(identifier: "en_US_POSIX")), at: colShareRightX, top: y, in: context, font: headerFont, align: .right)
            y += 15
            context.saveGState()
            context.setFillColor(gray: 0.2, alpha: 1)
            context.fill(CGRect(x: margin, y: A4Geometry.height - y, width: contentWidth, height: 0.75))
            context.restoreGState()
            y += 9
        }

        func beginPage(first: Bool) {
            if pageNumber > 0 {
                context.endPDFPage()
            }
            pageNumber += 1
            context.beginPDFPage(nil)
            PrintDrawing.paper(in: context)
            y = margin

            if first {
                PrintDrawing.text(AppStrings.statsPDFTitle(language), at: margin, top: y, in: context, font: metaFont, align: .left)
                PrintDrawing.text("1564 STUDIO · A4", at: A4Geometry.width - margin, top: y, in: context, font: metaFont, align: .right)
                y += 18

                let docTitle = titlePage.title.trimmingCharacters(in: .whitespacesAndNewlines)
                let displayTitle = docTitle.isEmpty ? AppStrings.untitledDocument(language) : docTitle
                PrintDrawing.text(displayTitle, at: margin, top: y, in: context, font: titleFont, align: .left, limit: contentWidth)
                y += 22

                let summary = [
                    AppStrings.statsSummaryCharacters(report.characters.count, language),
                    AppStrings.statsSummaryScenes(report.totalScenes, language),
                    AppStrings.statsSummaryBlocks(report.totalDialogueBlocks, language),
                    AppStrings.statsSummaryWords(report.totalDialogueWords, language)
                ].joined(separator: "  ·  ")
                PrintDrawing.text(summary, at: margin, top: y, in: context, font: metaFont, align: .left, limit: contentWidth)
                y += 22
            } else {
                PrintDrawing.text(AppStrings.statsPDFTitle(language), at: margin, top: 36, in: context, font: metaFont, align: .left)
            }
            drawTableHeader()
        }

        beginPage(first: true)

        if report.characters.isEmpty {
            PrintDrawing.text(AppStrings.statsEmptyState(language), at: margin, top: y + 6, in: context, font: rowFont, align: .left, limit: contentWidth)
        } else {
            for stat in report.characters {
                if y + rowHeight > maxY {
                    beginPage(first: false)
                }

                PrintDrawing.text(stat.name, at: colNameX, top: y, in: context, font: rowBoldFont, align: .left, limit: 170)
                PrintDrawing.text("\(stat.scenesAppeared)", at: colScenesRightX, top: y, in: context, font: rowFont, align: .right)
                PrintDrawing.text("\(stat.dialogueBlocks) / \(stat.dialogueLines)", at: colBlocksRightX, top: y, in: context, font: rowFont, align: .right)
                PrintDrawing.text("\(stat.wordCount)", at: colWordsRightX, top: y, in: context, font: rowFont, align: .right)

                // Subtle proportional bar
                let barY = A4Geometry.height - (y + 9)
                context.saveGState()
                context.setFillColor(gray: 0.88, alpha: 1)
                context.fill(CGRect(x: colBarX, y: barY, width: colBarWidth, height: 5))
                let fillWidth = max(0, min(colBarWidth, colBarWidth * CGFloat(stat.dialogueShare)))
                if fillWidth > 0 {
                    context.setFillColor(gray: 0.18, alpha: 1)
                    context.fill(CGRect(x: colBarX, y: barY, width: fillWidth, height: 5))
                }
                context.restoreGState()

                PrintDrawing.text(stat.percentageText, at: colShareRightX, top: y, in: context, font: rowFont, align: .right)

                y += rowHeight - 4
                context.saveGState()
                context.setFillColor(gray: 0.90, alpha: 1)
                context.fill(CGRect(x: margin, y: A4Geometry.height - y, width: contentWidth, height: 0.5))
                context.restoreGState()
                y += 4
            }
        }

        context.endPDFPage()
    }
}

enum AVScriptTablePrint {
    private static let marginX: CGFloat = 48
    private static let marginTop: CGFloat = 54
    private static let marginBottom: CGFloat = 54
    private static let tableWidth: CGFloat = A4Geometry.width - marginX * 2
    private static let numberColWidth: CGFloat = 30
    private static let cellPadX: CGFloat = 6
    private static let cellPadY: CGFloat = 6
    private static let headerHeight: CGFloat = 24
    private static let lineHeight: CGFloat = 13.5
    private static let minRowHeight: CGFloat = 24

    private static func wrapCellText(_ raw: String, font: CTFont, width: CGFloat) -> [String] {
        let normalized = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .precomposedStringWithCanonicalMapping
        if normalized.isEmpty { return [""] }
        let paragraphs = normalized.components(separatedBy: "\n")
        var result: [String] = []
        for paragraph in paragraphs {
            if paragraph.isEmpty {
                result.append("")
                continue
            }
            let attributed = LineMeasurer.attributed(paragraph, font: font)
            let typesetter = CTTypesetterCreateWithAttributedString(attributed)
            let ns = paragraph as NSString
            let total = ns.length
            var offset = 0
            while offset < total {
                var count = CTTypesetterSuggestLineBreak(typesetter, offset, Double(width))
                if count <= 0 {
                    count = CTTypesetterSuggestClusterBreak(typesetter, offset, Double(width))
                }
                if count <= 0 { count = 1 }
                let slice = ns.substring(with: NSRange(location: offset, length: min(count, total - offset)))
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\r\n"))
                result.append(slice)
                offset += count
                while offset < total && ns.character(at: offset) == 0x20 {
                    offset += 1
                }
            }
        }
        return result.isEmpty ? [""] : result
    }

    private static func columnWidths(for visibleCount: Int) -> [CGFloat] {
        let count = max(1, visibleCount)
        let usable = tableWidth - numberColWidth
        if count == 3 {
            let w0 = (usable * 0.35).rounded(.down)
            let w1 = (usable * 0.39).rounded(.down)
            let w2 = usable - w0 - w1
            return [w0, w1, w2]
        } else if count == 2 {
            let w0 = (usable * 0.48).rounded(.down)
            let w1 = usable - w0
            return [w0, w1]
        } else {
            let each = (usable / CGFloat(count)).rounded(.down)
            var widths = Array(repeating: each, count: count)
            widths[count - 1] = usable - each * CGFloat(count - 1)
            return widths
        }
    }

    static func draw(_ table: AVScriptTable, titlePage: TitlePage, language: AppLanguage, in context: CGContext) {
        let visibleColumns = table.visibleColumns
        guard !visibleColumns.isEmpty else { return }

        let widths = columnWidths(for: visibleColumns.count)
        let isDense = visibleColumns.count >= 5
        let titleFont = CTFontCreateWithName("Georgia-Bold" as CFString, 14, nil)
        let metaFont = CTFontCreateWithName("Courier" as CFString, 9, nil)
        let headerFont = CTFontCreateWithName("Helvetica-Bold" as CFString, isDense ? 8.5 : 9.5, nil)
        let bodyFont = CTFontCreateWithName("Helvetica" as CFString, isDense ? 9 : 10, nil)
        let numberFont = CTFontCreateWithName("Courier" as CFString, 8.5, nil)
        let maxY = A4Geometry.height - marginBottom

        var pageNumber = 0
        var y: CGFloat = marginTop

        func strokeLine(from p1: CGPoint, to p2: CGPoint, gray: CGFloat, width: CGFloat) {
            context.saveGState()
            context.setStrokeColor(gray: gray, alpha: 1)
            context.setLineWidth(width)
            context.move(to: p1)
            context.addLine(to: p2)
            context.strokePath()
            context.restoreGState()
        }

        func drawHeaderRow() {
            let topY = y
            let bottomY = y + headerHeight
            let pdfBottom = A4Geometry.height - bottomY

            // Subtle neutral fill for header row
            context.saveGState()
            context.setFillColor(gray: 0.94, alpha: 1)
            context.fill(CGRect(x: marginX, y: pdfBottom, width: tableWidth, height: headerHeight))
            context.restoreGState()

            // Outer header border
            context.saveGState()
            context.setStrokeColor(gray: 0.22, alpha: 1)
            context.setLineWidth(0.75)
            context.stroke(CGRect(x: marginX, y: pdfBottom, width: tableWidth, height: headerHeight))
            context.restoreGState()

            // "#" column header
            let textTop = topY + 6.5
            PrintDrawing.text("#", at: marginX + numberColWidth / 2, top: textTop, in: context, font: headerFont, align: .center)

            var x = marginX + numberColWidth
            strokeLine(
                from: CGPoint(x: x, y: A4Geometry.height - topY),
                to: CGPoint(x: x, y: pdfBottom),
                gray: 0.35,
                width: 0.6
            )

            for (idx, col) in visibleColumns.enumerated() {
                let w = widths[idx]
                let label = col.title.precomposedStringWithCanonicalMapping.uppercased(with: Locale(identifier: "en_US_POSIX"))
                PrintDrawing.text(label, at: x + cellPadX, top: textTop, in: context, font: headerFont, align: .left, limit: max(20, w - cellPadX * 2))
                x += w
                if idx < visibleColumns.count - 1 {
                    strokeLine(
                        from: CGPoint(x: x, y: A4Geometry.height - topY),
                        to: CGPoint(x: x, y: pdfBottom),
                        gray: 0.35,
                        width: 0.6
                    )
                }
            }
            y = bottomY
        }

        func beginPage(first: Bool) {
            if pageNumber > 0 {
                context.endPDFPage()
            }
            pageNumber += 1
            context.beginPDFPage(nil)
            PrintDrawing.paper(in: context)
            y = marginTop

            if first {
                PrintDrawing.text(AppStrings.avTablePDFTitle(language), at: marginX, top: y, in: context, font: metaFont, align: .left)
                PrintDrawing.text("1564 STUDIO · A4", at: A4Geometry.width - marginX, top: y, in: context, font: metaFont, align: .right)
                y += 16

                let docTitle = titlePage.title.trimmingCharacters(in: .whitespacesAndNewlines)
                if !docTitle.isEmpty {
                    PrintDrawing.text(docTitle, at: marginX, top: y, in: context, font: titleFont, align: .left, limit: tableWidth)
                    y += 22
                } else {
                    y += 4
                }
            } else {
                PrintDrawing.text(AppStrings.avTablePDFTitle(language), at: marginX, top: 32, in: context, font: metaFont, align: .left)
                PrintDrawing.text("\(pageNumber).", at: A4Geometry.width - marginX, top: 32, in: context, font: metaFont, align: .right)
            }
            drawHeaderRow()
        }

        func drawRowSlice(rowLabel: String, wrappedByColumn: [[String]], lineStart: Int, lineCount: Int) {
            let rowHeight = max(minRowHeight, CGFloat(lineCount) * lineHeight + cellPadY * 2)
            let topY = y
            let bottomY = y + rowHeight
            let pdfTop = A4Geometry.height - topY
            let pdfBottom = A4Geometry.height - bottomY

            // Left, right, and bottom row borders
            strokeLine(from: CGPoint(x: marginX, y: pdfTop), to: CGPoint(x: marginX, y: pdfBottom), gray: 0.28, width: 0.65)
            strokeLine(from: CGPoint(x: marginX + tableWidth, y: pdfTop), to: CGPoint(x: marginX + tableWidth, y: pdfBottom), gray: 0.28, width: 0.65)
            strokeLine(from: CGPoint(x: marginX, y: pdfBottom), to: CGPoint(x: marginX + tableWidth, y: pdfBottom), gray: 0.68, width: 0.5)

            if !rowLabel.isEmpty {
                PrintDrawing.text(rowLabel, at: marginX + numberColWidth / 2, top: topY + cellPadY + 1, in: context, font: numberFont, align: .center)
            }

            var x = marginX + numberColWidth
            strokeLine(from: CGPoint(x: x, y: pdfTop), to: CGPoint(x: x, y: pdfBottom), gray: 0.68, width: 0.5)

            for (idx, lines) in wrappedByColumn.enumerated() {
                let w = widths[idx]
                let limit = max(20, w - cellPadX * 2)
                for localLine in 0..<lineCount {
                    let sourceIdx = lineStart + localLine
                    guard sourceIdx < lines.count else { break }
                    let lineText = lines[sourceIdx]
                    if !lineText.isEmpty {
                        PrintDrawing.text(
                            lineText,
                            at: x + cellPadX,
                            top: topY + cellPadY + CGFloat(localLine) * lineHeight,
                            in: context,
                            font: bodyFont,
                            align: .left,
                            limit: limit
                        )
                    }
                }
                x += w
                if idx < wrappedByColumn.count - 1 {
                    strokeLine(from: CGPoint(x: x, y: pdfTop), to: CGPoint(x: x, y: pdfBottom), gray: 0.68, width: 0.5)
                }
            }
            y = bottomY
        }

        beginPage(first: true)

        for (rowIdx, row) in table.rows.enumerated() {
            let wrappedByCol: [[String]] = visibleColumns.enumerated().map { idx, col in
                let maxTextWidth = max(20, widths[idx] - cellPadX * 2)
                return wrapCellText(row.text(for: col.id), font: bodyFont, width: maxTextWidth)
            }
            let totalLines = max(1, wrappedByCol.map(\.count).max() ?? 1)
            let fullRowHeight = max(minRowHeight, CGFloat(totalLines) * lineHeight + cellPadY * 2)
            let singlePageBudget = maxY - (marginTop + headerHeight)

            if fullRowHeight <= singlePageBudget {
                if y + fullRowHeight > maxY {
                    beginPage(first: false)
                }
                drawRowSlice(rowLabel: "\(rowIdx + 1)", wrappedByColumn: wrappedByCol, lineStart: 0, lineCount: totalLines)
            } else {
                // Very tall single row: split cleanly across continuation pages with repeated headers.
                var cursor = 0
                while cursor < totalLines {
                    let remainingHeight = maxY - y
                    let maxFittingLines = Int(floor((remainingHeight - cellPadY * 2) / lineHeight))
                    if maxFittingLines <= 0 {
                        beginPage(first: false)
                        continue
                    }
                    let sliceCount = min(maxFittingLines, totalLines - cursor)
                    let label = (cursor == 0) ? "\(rowIdx + 1)" : ""
                    drawRowSlice(rowLabel: label, wrappedByColumn: wrappedByCol, lineStart: cursor, lineCount: sliceCount)
                    cursor += sliceCount
                    if cursor < totalLines {
                        beginPage(first: false)
                    }
                }
            }
        }

        context.endPDFPage()
    }
}

enum ScreenplayPDF {
    static func avTableData(
        _ table: AVScriptTable,
        titlePage: TitlePage,
        developmentPacket: DevelopmentPacket? = nil,
        language: AppLanguage = .current
    ) throws -> Data {
        let data = NSMutableData()
        var box = A4Geometry.mediaBox
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: &box, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        if TitlePagePrint.hasContent(titlePage) {
            context.beginPDFPage(nil)
            TitlePagePrint.draw(titlePage, language: language, in: context)
            context.endPDFPage()
        }
        if let packet = developmentPacket, packet.includeInPDFExport, packet.hasContent {
            DevelopmentPacketPrint.draw(packet, titlePage: titlePage, language: language, in: context)
        }
        AVScriptTablePrint.draw(table, titlePage: titlePage, language: language, in: context)
        context.closePDF()
        return data as Data
    }

    static func developmentPacketData(
        _ packet: DevelopmentPacket,
        titlePage: TitlePage,
        language: AppLanguage = .current
    ) throws -> Data {
        let data = NSMutableData()
        var box = A4Geometry.mediaBox
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: &box, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        DevelopmentPacketPrint.draw(packet, titlePage: titlePage, language: language, in: context)
        context.closePDF()
        return data as Data
    }

    static func data(
        _ result: PaginationResult,
        titlePage: TitlePage,
        profile: TypographyProfile = .a4Standard,
        sceneNumbering: SceneNumberingConfig = .default,
        developmentPacket: DevelopmentPacket? = nil,
        characterStatistics: CharacterStatisticsReport? = nil,
        includeCharacterStats: Bool = false,
        language: AppLanguage = .current
    ) throws -> Data {
        let data = NSMutableData()
        var box = A4Geometry.mediaBox
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: &box, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        if TitlePagePrint.hasContent(titlePage) {
            context.beginPDFPage(nil)
            TitlePagePrint.draw(titlePage, language: language, in: context)
            context.endPDFPage()
        }
        if let packet = developmentPacket, packet.includeInPDFExport, packet.hasContent {
            DevelopmentPacketPrint.draw(packet, titlePage: titlePage, language: language, in: context)
        }
        let generalStyle = profile.resolved(for: .general)
        let generalFont = generalStyle.ctFont
        let moresStyle = profile.resolved(for: .moresAndContinueds)
        let moresFont = moresStyle.ctFont
        let sceneNumStyle = profile.resolved(for: .sceneNumbers)
        let sceneNumFont = sceneNumStyle.ctFont
        var elementStyles: [ElementType: (ResolvedTypographyStyle, CTFont)] = [:]
        for type in ElementType.allCases {
            let s = profile.resolved(for: type)
            elementStyles[type] = (s, s.ctFont)
        }

        for (index, page) in result.pages.enumerated() {
            context.beginPDFPage(nil)
            PrintDrawing.paper(in: context)
            if let number = A4Geometry.pageNumber(index + 1) {
                PrintDrawing.text(number, at: A4Geometry.right, top: 36, in: context, font: generalFont, align: .right)
            }
            for line in page.lines {
                let lineStyle: ResolvedTypographyStyle
                let lineFont: CTFont
                switch line.kind {
                case .source:
                    let type = line.elementType ?? .action
                    if let cached = elementStyles[type] {
                        lineStyle = cached.0
                        lineFont = cached.1
                    } else {
                        lineStyle = generalStyle
                        lineFont = generalFont
                    }
                case .more, .continued:
                    lineStyle = moresStyle
                    lineFont = moresFont
                }
                PrintDrawing.text(line.text, at: line.x, top: line.top, in: context,
                                  font: lineFont, limit: line.maxWidth, underline: lineStyle.isUnderline)

                if sceneNumbering.mode != .off, let rawNumber = line.sceneNumber, !rawNumber.isEmpty {
                    let formattedNumber = sceneNumStyle.formatText(rawNumber)
                    let baselineDelta = CTFontGetAscent(lineFont) - CTFontGetAscent(sceneNumFont)
                    let snTop = line.top + baselineDelta
                    PrintDrawing.text(formattedNumber, at: ElementMetrics.sceneNumberLeftRightEdge, top: snTop,
                                      in: context, font: sceneNumFont, align: .right,
                                      limit: ElementMetrics.sceneNumberMaxWidth, underline: sceneNumStyle.isUnderline)
                    if sceneNumbering.mode == .both {
                        PrintDrawing.text(formattedNumber, at: ElementMetrics.sceneNumberRightLeftEdge, top: snTop,
                                          in: context, font: sceneNumFont, align: .left,
                                          limit: ElementMetrics.sceneNumberMaxWidth, underline: sceneNumStyle.isUnderline)
                    }
                }
            }
            context.endPDFPage()
        }
        if includeCharacterStats, let stats = characterStatistics {
            CharacterStatisticsPrint.draw(stats, titlePage: titlePage, language: language, in: context)
        }
        context.closePDF()
        return data as Data
    }
}
