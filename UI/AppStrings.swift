import Foundation

public extension Notification.Name {
    static let studioLanguageDidChange = Notification.Name("studio.1564.languageDidChange")
}

public enum AppLanguage: String, CaseIterable, Equatable, Sendable {
    case sq
    case en

    private static let defaultsKey = "studio.1564.language"

    public static func load(from defaults: UserDefaults = .standard) -> AppLanguage {
        guard let raw = defaults.string(forKey: defaultsKey),
              let language = AppLanguage(rawValue: raw) else {
            return .en
        }
        return language
    }

    public static func save(_ language: AppLanguage, to defaults: UserDefaults = .standard) {
        defaults.set(language.rawValue, forKey: defaultsKey)
    }

    public static var current: AppLanguage {
        get { load() }
        set {
            let previous = load()
            save(newValue)
            if previous != newValue {
                NotificationCenter.default.post(name: .studioLanguageDidChange, object: nil)
            }
        }
    }
}

public enum StudioZoom {
    public static let min: CGFloat = 0.10
    public static let max: CGFloat = 2.00
    public static let defaultLevel: CGFloat = 1.00
    private static let defaultsKey = "studio.1564.zoom"

    public static func clamp(_ value: CGFloat) -> CGFloat {
        guard value.isFinite else { return defaultLevel }
        return Swift.min(max, Swift.max(min, value))
    }

    public static func load(from defaults: UserDefaults = .standard) -> CGFloat {
        guard defaults.object(forKey: defaultsKey) != nil else { return defaultLevel }
        let stored = CGFloat(defaults.double(forKey: defaultsKey))
        guard stored > 0 else { return defaultLevel }
        return clamp(stored)
    }

    public static func save(_ value: CGFloat, to defaults: UserDefaults = .standard) {
        defaults.set(Double(clamp(value)), forKey: defaultsKey)
    }
}

public enum AppStrings {
    public static var language: AppLanguage { AppLanguage.current }

    private static func pick(_ sq: String, _ en: String, _ lang: AppLanguage = AppLanguage.current) -> String {
        lang == .sq ? sq : en
    }

    // MARK: - Top Bar & Tooltips
    public static func untitledDocument(_ lang: AppLanguage = .current) -> String { pick("Pa titull", "Untitled", lang) }
    public static func navigatorTooltip(_ lang: AppLanguage = .current) -> String { pick("Projekti", "Project", lang) }
    public static func titlePageTooltip(_ lang: AppLanguage = .current) -> String { pick("Faqja e titullit", "Title Page", lang) }
    public static func importTooltip(_ lang: AppLanguage = .current) -> String { pick("Importo…", "Import…", lang) }
    public static func exportTooltip(_ lang: AppLanguage = .current) -> String { pick("Eksporto…", "Export…", lang) }
    public static func customizeTooltip(_ lang: AppLanguage = .current) -> String { pick("Përshtat", "Customize", lang) }
    public static func findTooltip(_ lang: AppLanguage = .current) -> String { pick("Gjej (⌘F)", "Find (⌘F)", lang) }
    public static func activeElementTooltip(_ lang: AppLanguage = .current) -> String { pick("Elementi aktiv", "Active Element", lang) }

    // MARK: - Status & Pagination
    public static func statusSaved(_ lang: AppLanguage = .current) -> String { pick("E ruajtur", "Saved", lang) }
    public static func statusUnsaved(_ lang: AppLanguage = .current) -> String { pick("Pa ruajtur", "Unsaved", lang) }
    public static func statusSaving(_ lang: AppLanguage = .current) -> String { pick("Po ruhet…", "Saving…", lang) }
    public static func statusSaveFailed(_ lang: AppLanguage = .current) -> String { pick("Ruajtja dështoi", "Save failed", lang) }
    public static func statusUntitledRecoveryFailed(_ lang: AppLanguage = .current) -> String { pick("Rikuperimi dështoi", "Recovery failed", lang) }
    public static func statusBackupFailed(_ lang: AppLanguage = .current) -> String { pick("Kopja rezervë dështoi", "Backup failed", lang) }
    public static func statusExternalConflict(_ lang: AppLanguage = .current) -> String { pick("Konflikt në disk", "Disk conflict", lang) }
    public static func autosaveConflictModified(_ fileName: String, _ lang: AppLanguage = .current) -> String {
        lang == .sq
            ? "“\(fileName)” u ndryshua jashtë aplikacionit. Ndryshimet tuaja ruhen në kopjen e rikuperimit dhe nuk u mbishkruan."
            : "“\(fileName)” was modified outside 1564 Studio. Your local edits are preserved safely in the recovery journal."
    }
    public static func autosaveConflictReplaced(_ fileName: String, _ lang: AppLanguage = .current) -> String {
        lang == .sq
            ? "“\(fileName)” u zëvendësua jashtë aplikacionit. Ndryshimet tuaja ruhen në kopjen e rikuperimit dhe nuk u mbishkruan."
            : "“\(fileName)” was replaced outside 1564 Studio. Your local edits are preserved safely in the recovery journal."
    }
    public static func autosaveConflictDeleted(_ fileName: String, _ lang: AppLanguage = .current) -> String {
        lang == .sq
            ? "“\(fileName)” u fshi ose u zhvendos nga disku. Ndryshimet tuaja ruhen në kopjen e rikuperimit."
            : "“\(fileName)” was deleted or moved on disk. Your local edits are preserved safely in the recovery journal."
    }
    public static func autosaveConflictJournalFailed(_ fileName: String, _ detail: String, _ lang: AppLanguage = .current) -> String {
        lang == .sq
            ? "Konflikt në disk për “\(fileName)” dhe ruajtja e kopjes së rikuperimit dështoi: \(detail)"
            : "Disk conflict for “\(fileName)” and writing the recovery journal failed: \(detail)"
    }
    public static func autosaveBackupRequiredBeforeOverwrite(_ fileName: String, _ detail: String, _ lang: AppLanguage = .current) -> String {
        lang == .sq
            ? "Nuk mund të mbishkruhet “\(fileName)” pa një kopje rezervë lokale të verifikuar: \(detail)"
            : "Cannot overwrite “\(fileName)” without a verified local backup copy: \(detail)"
    }
    public static func exportUnsupportedForAVTable(_ lang: AppLanguage = .current) -> String {
        pick(
            "Eksporti FDX dhe Fountain nuk mbështetet për dokumentet Tabelë AV. Përdorni eksportin PDF (A4).",
            "FDX and Fountain export is not available for Tabular AV Script documents. Use PDF (A4) export instead.",
            lang
        )
    }
    public static func statusImporting(_ lang: AppLanguage = .current) -> String { pick("Po importohet…", "Importing…", lang) }
    public static func statusImported(_ lang: AppLanguage = .current) -> String { pick("U importua", "Imported", lang) }
    public static func statusImportedWithWarnings(_ count: Int, _ lang: AppLanguage = .current) -> String {
        if lang == .sq {
            return count == 1 ? "U importua (1 shënim)" : "U importua (\(count) shënime)"
        }
        return count == 1 ? "Imported (1 note)" : "Imported (\(count) notes)"
    }
    public static func statusImportFailed(_ lang: AppLanguage = .current) -> String { pick("Importimi dështoi", "Import failed", lang) }
    public static func pdfExportScopeNotice(includePacket: Bool, includeStats: Bool, _ lang: AppLanguage = .current) -> String? {
        switch (includePacket, includeStats) {
        case (true, true):
            return pick(
                "Teksti i episodit aktiv · Përfshin Paketën e Zhvillimit & Statistikat e plota të projektit",
                "Active episode text · Includes Development Packet & full-project Character Stats",
                lang
            )
        case (false, true):
            return pick(
                "Teksti i episodit aktiv · Statistikat e Personazheve (i gjithë projekti)",
                "Active episode text · Full-project Character Stats",
                lang
            )
        case (true, false):
            return pick(
                "Teksti i episodit aktiv · Përfshin Paketën e Zhvillimit",
                "Active episode text · Includes Development Packet",
                lang
            )
        case (false, false):
            return nil
        }
    }
    public static func statusExporting(_ lang: AppLanguage = .current) -> String { pick("Po eksportohet…", "Exporting…", lang) }
    public static func statusExported(_ lang: AppLanguage = .current) -> String { pick("U eksportua", "Exported", lang) }
    public static func statusExportFailed(_ lang: AppLanguage = .current) -> String { pick("Eksportimi dështoi", "Export failed", lang) }
    public static func statusRecoveryArchived(_ lang: AppLanguage = .current) -> String { pick("Rikuperimi i prishur u arkivua", "Corrupt recovery archived", lang) }
    public static func statusRecoveryVariantArchived(_ reason: RecoveryVariantReason, _ lang: AppLanguage = .current) -> String {
        switch reason {
        case .corrupt:
            return statusRecoveryArchived(lang)
        case .stale:
            return pick("Rikuperimi i vjetër u arkivua", "Stale recovery archived", lang)
        case .foreign:
            return pick("Rikuperimi tjetër u arkivua", "Foreign recovery archived", lang)
        }
    }
    public static func recoveryVariantNoticeMessage(_ reason: RecoveryVariantReason, fileName: String, _ lang: AppLanguage = .current) -> String {
        switch reason {
        case .corrupt:
            return lang == .sq
                ? "Kopja e prishur e rikuperimit (“\(fileName)”) u arkivua mënjanë."
                : "Damaged recovery draft (“\(fileName)”) was archived aside."
        case .stale:
            return lang == .sq
                ? "Një kopje më e vjetër rikuperimi (“\(fileName)”) u arkivua që skedari më i ri të mbetet i paprekur."
                : "An older recovery draft (“\(fileName)”) was archived so your newer file stayed intact."
        case .foreign:
            return lang == .sq
                ? "Një kopje rikuperimi nga një dokument tjetër (“\(fileName)”) u arkivua mënjanë."
                : "A recovery draft from a different document (“\(fileName)”) was archived aside."
        }
    }
    public static func revealVariantInFinderButton(_ lang: AppLanguage = .current) -> String {
        pick("Shfaq variantin në Finder", "Reveal Variant in Finder", lang)
    }
    public static func untitledRecoveryFailedNotice(_ detail: String, _ lang: AppLanguage = .current) -> String {
        lang == .sq
            ? "Rikuperimi i përkohshëm dështoi (\(detail)). Ruajeni dokumentin me “Ruaj si…”."
            : "Recovery journal write failed (\(detail)). Save this document with “Save As…”."
    }
    public static func rollingBackupFailedNotice(path: String, detail: String, _ lang: AppLanguage = .current) -> String {
        lang == .sq
            ? "Kopja automatike rezervë dështoi në “\(path)”: \(detail)"
            : "Automatic backup failed at “\(path)”: \(detail)"
    }
    public static func statusTemplateSaved(_ lang: AppLanguage = .current) -> String { pick("Shablloni u ruajt", "Template saved", lang) }
    public static func pageCount(_ current: Int, of total: Int, _ lang: AppLanguage = .current) -> String {
        lang == .sq ? "Faqja \(current) nga \(total)" : "Page \(current) of \(total)"
    }

    // MARK: - Customize Popover
    public static func languageLabel(_ lang: AppLanguage = .current) -> String { pick("Gjuha", "Language", lang) }
    public static func appearanceLabel(_ lang: AppLanguage = .current) -> String { pick("Tema", "Appearance", lang) }
    public static func appearanceDayShort(_ lang: AppLanguage = .current) -> String { pick("Ditë", "Day", lang) }
    public static func appearanceNightShort(_ lang: AppLanguage = .current) -> String { pick("Natë", "Night", lang) }
    public static func appearanceToggleTooltip(_ lang: AppLanguage = .current) -> String {
        pick("Ndërro temën (Ditë / Natë)", "Switch Appearance (Day / Night)", lang)
    }
    public static func paperLabel(_ lang: AppLanguage = .current) -> String { pick("Fleta", "Paper", lang) }
    public static func nightPaper(_ lang: AppLanguage = .current) -> String { pick("E errët", "Dark", lang) }
    public static func dayPaper(_ lang: AppLanguage = .current) -> String { pick("E bardhë", "White", lang) }
    public static func zoomLabel(_ lang: AppLanguage = .current) -> String { pick("Zmadhimi A4", "A4 Zoom", lang) }
    public static func resetZoomTooltip(_ lang: AppLanguage = .current) -> String { pick("Rivendos 100%", "Reset to 100%", lang) }
    public static func sceneNumbersLabel(_ lang: AppLanguage = .current) -> String { pick("Numrat e skenave", "Scene Numbers", lang) }
    public static func sceneNumbersOff(_ lang: AppLanguage = .current) -> String { pick("Jo", "Off", lang) }
    public static func sceneNumbersLeft(_ lang: AppLanguage = .current) -> String { pick("Majtas", "Left", lang) }
    public static func sceneNumbersBoth(_ lang: AppLanguage = .current) -> String { pick("Të dyja", "Both", lang) }
    public static func sceneNumbersStartLabel(_ lang: AppLanguage = .current) -> String { pick("Fillon nga", "Start at", lang) }
    public static func rollingBackupLabel(_ lang: AppLanguage = .current) -> String { pick("Kopje rezervë (3 min)", "Auto Backups (3 min)", lang) }
    public static func rollingBackupSubtitle(_ lang: AppLanguage = .current) -> String { pick("Deri në 20 kopje lokale (Application Support)", "Up to 20 local copies (Application Support)", lang) }
    public static func fontsAndElementsButton(_ lang: AppLanguage = .current) -> String { pick("Fontet & Elementet…", "Fonts & Elements…", lang) }
    public static func smartTypeManagerButton(_ lang: AppLanguage = .current) -> String { pick("SmartType…", "SmartType…", lang) }
    public static func formatAssistantMenuItem(_ lang: AppLanguage = .current) -> String { pick("Asistenti i Formatimit…", "Format Assistant…", lang) }

    // MARK: - Format Assistant & Reformat
    public static func formatAssistantTitle(_ lang: AppLanguage = .current) -> String {
        pick("Asistenti i Formatimit & Riformatimi", "Format Assistant & Reformat", lang)
    }
    public static func formatAssistantSubtitle(_ lang: AppLanguage = .current) -> String {
        pick("Riformatim me 1 klikim dhe skanim i anomalive të skenarit.", "One-click reformat and screenplay anomaly scanner.", lang)
    }
    public static func formatAssistantQuickSection(_ lang: AppLanguage = .current) -> String {
        pick("RIFORMATIM I SHPEJTË", "QUICK REFORMAT", lang)
    }
    public static func formatAssistantReformatSelection(_ lang: AppLanguage = .current) -> String {
        pick("Riformato Përzgjedhjen", "Reformat Selection", lang)
    }
    public static func formatAssistantReformatEpisode(_ lang: AppLanguage = .current) -> String {
        pick("Riformato Episodin Aktiv", "Reformat Active Episode", lang)
    }
    public static func formatAssistantReformattedCount(_ count: Int, _ lang: AppLanguage = .current) -> String {
        if lang == .sq {
            return count == 1 ? "U riformatua 1 element" : "U riformatuan \(count) elemente"
        }
        return count == 1 ? "Reformatted 1 element" : "Reformatted \(count) elements"
    }
    public static func formatAssistantFixedCount(_ count: Int, _ lang: AppLanguage = .current) -> String {
        if lang == .sq {
            return count == 1 ? "U rregullua 1 problem" : "U rregulluan \(count) probleme"
        }
        return count == 1 ? "Fixed 1 issue" : "Fixed \(count) issues"
    }
    public static func formatAssistantAlreadyClean(_ lang: AppLanguage = .current) -> String {
        pick("Nuk nevojitet riformatim.", "Already cleanly formatted.", lang)
    }
    public static func formatAssistantReviewSection(_ lang: AppLanguage = .current) -> String {
        pick("ASISTENTI I FORMATIMIT", "FORMAT ASSISTANT", lang)
    }
    public static func formatAssistantNoIssues(_ lang: AppLanguage = .current) -> String {
        pick("Nuk u gjetën probleme formatimi", "No formatting issues found", lang)
    }
    public static func formatAssistantIssuesCount(_ count: Int, _ lang: AppLanguage = .current) -> String {
        if lang == .sq {
            return count == 1 ? "1 problem" : "\(count) probleme"
        }
        return count == 1 ? "1 issue" : "\(count) issues"
    }
    public static func formatAssistantFixButton(_ lang: AppLanguage = .current) -> String { pick("Rregullo", "Fix", lang) }
    public static func formatAssistantSkipButton(_ lang: AppLanguage = .current) -> String { pick("Kalo", "Skip", lang) }
    public static func formatAssistantFixAllButton(_ lang: AppLanguage = .current) -> String { pick("Rregullo të gjitha", "Fix All", lang) }
    public static func formatAssistantReviewSkippedButton(_ lang: AppLanguage = .current) -> String { pick("Rishiko të kaluarat", "Review Skipped", lang) }
    public static func formatAssistantRescanTooltip(_ lang: AppLanguage = .current) -> String { pick("Skano përsëri", "Rescan", lang) }
    public static func formatAssistantReassignHeader(_ lang: AppLanguage = .current) -> String {
        pick("CAKTO ELEMENTIN (1–6)", "REASSIGN ELEMENT (1–6)", lang)
    }
    public static func formatAssistantEmptyParagraphLabel(_ lang: AppLanguage = .current) -> String {
        pick("(paragraf bosh)", "(empty paragraph)", lang)
    }
    public static func formatAssistantRemoveSuggestion(_ lang: AppLanguage = .current) -> String {
        pick("Hiq rreshtin bosh", "Remove empty line", lang)
    }
    public static func formatAssistantTrimSuggestion(_ lang: AppLanguage = .current) -> String {
        pick("Pastro hapësirat", "Trim whitespace", lang)
    }
    public static func formatAssistantUndoHint(_ lang: AppLanguage = .current) -> String {
        pick("Çdo rregullim zhbëhet me 1 hap (⌘Z)", "Single-step Undo (⌘Z)", lang)
    }
    public static func formatAssistantLiteraryNotice(_ lang: AppLanguage = .current) -> String {
        pick("Modaliteti letrar nuk aplikon rregulla skenari.", "Literary mode keeps prose formatting untouched.", lang)
    }
    static func formatIssueDescription(_ kind: FormatIssueKind, _ lang: AppLanguage = .current) -> String {
        switch kind {
        case .strayWhitespace:
            return pick("Hapësira të tepërta në fillim ose në fund të rreshtit.", "Stray leading or trailing indentation spaces.", lang)
        case .redundantEmptyParagraph:
            return pick("Paragraf bosh i panevojshëm mes elementeve.", "Redundant empty spacer paragraph.", lang)
        case .actionShouldBeSceneHeading:
            return pick("Veprimi fillon me INT./EXT./I/E. — duhet të jetë Kokë skene.", "Action starts with INT./EXT./I/E. — should be Scene Heading.", lang)
        case .orphanCharacter:
            return pick("Personazhi nuk pasohet nga Dialog ose Didaskali.", "Character is not followed by Dialogue or Parenthetical.", lang)
        case .orphanDialogue:
            return pick("Dialog pa Personazh paraardhës.", "Dialogue appears without a preceding Character.", lang)
        case .orphanParenthetical:
            return pick("Didaskali pa Personazh paraardhës.", "Parenthetical appears without a preceding Character.", lang)
        }
    }

    // MARK: - SmartType Manager
    public static func smartTypeTitle(_ lang: AppLanguage = .current) -> String { "SmartType" }
    public static func smartTypeSubtitle(_ lang: AppLanguage = .current) -> String {
        pick("Shto, redakto ose hiq sugjerimet automatike për këtë dokument.",
             "Add, edit, or remove autocomplete entries for this document.", lang)
    }
    public static func smartTypeCategoryName(_ category: SmartTypeCategory, _ lang: AppLanguage = .current) -> String {
        switch category {
        case .characters: return pick("Personazhet", "Characters", lang)
        case .sceneIntros: return pick("Hyrjet e Skenave", "Scene Intros", lang)
        case .locations: return pick("Lokacionet", "Locations", lang)
        case .timesOfDay: return pick("Koha e Ditës", "Times of Day", lang)
        case .extensions: return pick("Shtesat", "Extensions", lang)
        case .transitions: return pick("Tranzicionet", "Transitions", lang)
        }
    }
    public static func smartTypePlaceholder(_ category: SmartTypeCategory, _ lang: AppLanguage = .current) -> String {
        switch category {
        case .characters: return pick("Shto personazh (p.sh. ARTA)…", "Add character (e.g. ARTA)…", lang)
        case .sceneIntros: return pick("Shto hyrje (p.sh. INT./EXT.)…", "Add intro (e.g. INT./EXT.)…", lang)
        case .locations: return pick("Shto lokacion (p.sh. KAFENEJA)…", "Add location (e.g. COFFEE SHOP)…", lang)
        case .timesOfDay: return pick("Shto kohë (p.sh. AGIM, DAY)…", "Add time of day (e.g. DAWN, DAY)…", lang)
        case .extensions: return pick("Shto shtesë (p.sh. (V.O.))…", "Add extension (e.g. (V.O.))…", lang)
        case .transitions: return pick("Shto tranzicion (p.sh. DISSOLVE TO:)…", "Add transition (e.g. DISSOLVE TO:)…", lang)
        }
    }
    public static func smartTypeDoubleClickHint(_ lang: AppLanguage = .current) -> String {
        pick("Kliko dy herë për të redaktuar", "Double-click to edit", lang)
    }
    public static func smartTypeEntryCount(_ count: Int, _ lang: AppLanguage = .current) -> String {
        if lang == .sq {
            return count == 1 ? "1 zë" : "\(count) zëra"
        }
        return count == 1 ? "1 entry" : "\(count) entries"
    }
    public static func smartTypeBadgeCustom(_ lang: AppLanguage = .current) -> String { pick("E shtuar", "Custom", lang) }
    public static func smartTypeBadgeDocument(_ lang: AppLanguage = .current) -> String { pick("Dokument", "Document", lang) }
    public static func smartTypeBadgeDefault(_ lang: AppLanguage = .current) -> String { pick("Standard", "Default", lang) }
    public static func smartTypeAddTooltip(_ lang: AppLanguage = .current) -> String { pick("Shto", "Add", lang) }
    public static func smartTypeEditButton(_ lang: AppLanguage = .current) -> String { pick("Redakto", "Edit", lang) }
    public static func smartTypeRemoveTooltip(_ lang: AppLanguage = .current) -> String { pick("Hiq", "Remove", lang) }
    public static func smartTypeResetDefaults(_ lang: AppLanguage = .current) -> String { pick("Rivendos Standardet", "Reset to Defaults", lang) }
    public static func smartTypeEmptyState(_ lang: AppLanguage = .current) -> String {
        pick("Asnjë zë në këtë kategori. Shtoni një më poshtë.", "No entries in this category yet. Add one below.", lang)
    }

    // MARK: - Find & Replace Bar
    public static func findPlaceholder(_ lang: AppLanguage = .current) -> String { pick("Gjej…", "Find…", lang) }
    public static func replacePlaceholder(_ lang: AppLanguage = .current) -> String { pick("Zëvendëso me…", "Replace with…", lang) }
    public static func replaceButton(_ lang: AppLanguage = .current) -> String { pick("Zëvendëso", "Replace", lang) }
    public static func replaceAllButton(_ lang: AppLanguage = .current) -> String { pick("Të gjitha", "Replace All", lang) }
    public static func findCaseSensitiveTooltip(_ lang: AppLanguage = .current) -> String { pick("Dallo shkronjat e mëdha/vogla", "Match Case", lang) }
    public static func findPreviousTooltip(_ lang: AppLanguage = .current) -> String { pick("Paraardhësi (⇧⌘G)", "Previous (⇧⌘G)", lang) }
    public static func findNextTooltip(_ lang: AppLanguage = .current) -> String { pick("Tjetri (⌘G)", "Next (⌘G)", lang) }
    public static func findToggleReplaceTooltip(_ lang: AppLanguage = .current) -> String { pick("Shfaq/Fshih Zëvendësimin", "Toggle Replace", lang) }
    public static func findCloseTooltip(_ lang: AppLanguage = .current) -> String { pick("Mbyll (Esc)", "Close (Esc)", lang) }

    // MARK: - Font & Element Style Manager
    public static func fontManagerTitle(_ lang: AppLanguage = .current) -> String { pick("Fontet & Elementet", "Fonts & Elements", lang) }
    public static func fontManagerFeaturesHeader(_ lang: AppLanguage = .current) -> String { pick("VEÇORITË", "FEATURES", lang) }
    public static func fontManagerElementsHeader(_ lang: AppLanguage = .current) -> String { pick("ELEMENTET E SKENARIT", "SCRIPT ELEMENTS", lang) }
    public static func fontManagerTargetName(_ target: TypographyTarget, _ lang: AppLanguage = .current, layoutMode: LayoutMode = .screenplayA4) -> String {
        let elements = formatElements(lang, layoutMode: layoutMode)
        switch target {
        case .general: return pick("Të përgjithshme", "General", lang)
        case .sceneNumbers: return pick("Numrat e skenave", "Scene Numbers", lang)
        case .moresAndContinueds: return pick("Vazhdimet (MORE / CONT'D)", "Mores & Continueds", lang)
        case .sceneHeading: return elements[0]
        case .action: return elements[1]
        case .character: return elements[2]
        case .parenthetical: return elements[3]
        case .dialogue: return elements[4]
        case .transition: return elements[5]
        }
    }
    public static func fontManagerTargetHint(_ target: TypographyTarget, _ lang: AppLanguage = .current) -> String {
        switch target {
        case .general: return pick("Fonti bazë për të gjitha elementet pa mbishkrim.", "Base font for all elements without overrides.", lang)
        case .sceneNumbers: return pick("Stili i numrave të skenave në margjinat A4.", "Style for scene numbers in the A4 margins.", lang)
        case .moresAndContinueds: return pick("Etiketat (MORE) dhe (CONT'D) në ndarjet e faqeve.", "Labels for (MORE) and (CONT'D) across page breaks.", lang)
        default: return pick("Mbishkruan stilin bazë për këtë element.", "Overrides the base style for this script element.", lang)
        }
    }
    public static func fontLabel(_ lang: AppLanguage = .current) -> String { pick("Fonti", "Font", lang) }
    public static func fontSizeLabel(_ lang: AppLanguage = .current) -> String { pick("Madhësia", "Size", lang) }
    public static func fontStyleLabel(_ lang: AppLanguage = .current) -> String { pick("Stili", "Style", lang) }
    public static func styleBold(_ lang: AppLanguage = .current) -> String { pick("I trashë", "Bold", lang) }
    public static func styleItalic(_ lang: AppLanguage = .current) -> String { pick("I pjerrët", "Italic", lang) }
    public static func styleUnderline(_ lang: AppLanguage = .current) -> String { pick("I nënvizuar", "Underline", lang) }
    public static func capitalizationLabel(_ lang: AppLanguage = .current) -> String { pick("Shkronjat", "Capitalization", lang) }
    public static func capNormal(_ lang: AppLanguage = .current) -> String { pick("Normale", "Normal", lang) }
    public static func capAllCaps(_ lang: AppLanguage = .current) -> String { pick("TË MËDHA", "ALL CAPS", lang) }
    public static func resetToA4Standard(_ lang: AppLanguage = .current) -> String { pick("Rivendos Standardin A4", "Reset to A4 Standard", lang) }
    public static func previewLabel(_ lang: AppLanguage = .current) -> String { pick("PARAPAMJE", "LIVE PREVIEW", lang) }
    public static func fontCategoryTitle(_ category: TypographyFontCategory, _ lang: AppLanguage = .current) -> String {
        switch category {
        case .screenplayMono: return pick("Skenar / Mono", "Screenplay / Mono", lang)
        case .classicSerif: return pick("Serif Klasik", "Classic Serif", lang)
        case .cleanSans: return pick("Sans i Pastër", "Clean Sans", lang)
        }
    }
    public static func fontPreviewSample(for target: TypographyTarget, _ lang: AppLanguage = .current, layoutMode: LayoutMode = .screenplayA4) -> String {
        switch target {
        case .sceneNumbers:
            return layoutMode.isStagePlay
                ? pick("1   AKTI I — SKENA 1   1", "1   ACT I — SCENE 1   1", lang)
                : pick("12A   INT. SHTËPIA E ÇELËSIT - NATË   12A", "12A   INT. ÇELËSI'S HOUSE - NIGHT   12A", lang)
        case .moresAndContinueds:
            return "(MORE)   ·   ARTA (CONT'D)"
        default:
            return pick("Tekst shembull — Çelësi i ëndrrës në shtëpinë e vjetër (ë, ç, Ë, Ç)",
                        "Sample Text — Screenplay typography with ë, ç, Ë, Ç diacritics", lang)
        }
    }

    // MARK: - Import / Export Menus
    public static func importMenuTitle(_ lang: AppLanguage = .current) -> String { pick("Importo", "Import", lang) }
    public static func importFile(_ lang: AppLanguage = .current) -> String { pick("Importo skedar…", "Import File…", lang) }
    public static func importFDX(_ lang: AppLanguage = .current) -> String { "Final Draft (.fdx)…" }
    public static func importFountain(_ lang: AppLanguage = .current) -> String { "Fountain (.fountain)…" }
    public static func importLegacyText(_ lang: AppLanguage = .current) -> String { pick("Tekst shqip (.txt)…", "Albanian Text (.txt)…", lang) }
    public static func exportMenuTitle(_ lang: AppLanguage = .current) -> String { pick("Eksporto", "Export", lang) }
    public static func exportPDF(_ lang: AppLanguage = .current) -> String { "PDF (A4)…" }
    public static func exportFDX(_ lang: AppLanguage = .current) -> String { "Final Draft (.fdx)…" }
    public static func exportFountain(_ lang: AppLanguage = .current) -> String { "Fountain (.fountain)…" }

    // MARK: - Main Menu Bar
    public static func menuAboutApp(_ lang: AppLanguage = .current) -> String { pick("Rreth 1564 Studio", "About 1564 Studio", lang) }
    public static func menuCheckForUpdates(_ lang: AppLanguage = .current) -> String { pick("Kontrollo për Përditësime…", "Check for Updates…", lang) }
    public static func updateChecking(_ lang: AppLanguage = .current) -> String { pick("Po kontrollohet…", "Checking…", lang) }
    public static func updateUpToDateTitle(_ lang: AppLanguage = .current) -> String { pick("Jeni të përditësuar", "You’re Up to Date", lang) }
    public static func updateUpToDateMessage(_ version: String, _ lang: AppLanguage = .current) -> String {
        lang == .sq
            ? "Jeni me versionin më të fundit (v\(version))."
            : "You're up to date (v\(version))."
    }
    public static func updateAvailableTitle(_ version: String, _ lang: AppLanguage = .current) -> String {
        lang == .sq
            ? "Përditësim i ri: v\(version)"
            : "Update Available: v\(version)"
    }
    public static func updateDownloadButton(_ lang: AppLanguage = .current) -> String { pick("Shkarko Përditësimin", "Download Update", lang) }
    public static func updateLaterButton(_ lang: AppLanguage = .current) -> String { pick("Më vonë", "Later", lang) }
    public static func updateErrorTitle(_ lang: AppLanguage = .current) -> String { pick("Kontrolli dështoi", "Unable to Check for Updates", lang) }
    public static func updateOfflineMessage(_ lang: AppLanguage = .current) -> String {
        pick(
            "Nuk u lidh dot me GitHub. Kontrolloni lidhjen e internetit dhe provoni përsëri.",
            "Could not reach GitHub. Check your internet connection and try again.",
            lang
        )
    }
    public static func updateNoReleaseMessage(_ lang: AppLanguage = .current) -> String {
        pick(
            "Nuk u gjet ende asnjë version i publikuar në GitHub.",
            "No published release was found on GitHub yet.",
            lang
        )
    }
    public static func updateDefaultNotes(_ lang: AppLanguage = .current) -> String {
        pick(
            "Një version i ri i 1564 Studio është gati për shkarkim.",
            "A new version of 1564 Studio is ready to download.",
            lang
        )
    }
    public static func aboutCredits(_ lang: AppLanguage = .current) -> String {
        pick(
            "Studio për shkrimin e skenarit, dramës dhe veprave letrare.",
            "A studio for writing screenplays, stage plays, and literary works.",
            lang
        )
    }
    public static func aboutVersionLine(_ version: String, _ lang: AppLanguage = .current) -> String {
        lang == .sq
            ? "Versioni \(version) · macOS Apple Silicon"
            : "Version \(version) · macOS Apple Silicon"
    }
    public static func aboutCopyright(_ lang: AppLanguage = .current) -> String {
        "© 2026 Florent Kurtalani · MIT License"
    }
    public static func aboutTabPrivacy(_ lang: AppLanguage = .current) -> String { pick("Privatësia", "Privacy", lang) }
    public static func aboutTabTerms(_ lang: AppLanguage = .current) -> String { pick("Kushtet", "Terms", lang) }
    public static func aboutTabLicense(_ lang: AppLanguage = .current) -> String { pick("Licenca", "License", lang) }
    public static func aboutCloseButton(_ lang: AppLanguage = .current) -> String { pick("Mbyll", "Close", lang) }
    public static func aboutPrivacyBody(_ lang: AppLanguage = .current) -> String {
        pick(
            """
            1564 Studio është offline-first dhe nuk mbledh asnjë të dhënë personale.

            • Zero telemetri dhe zero analitikë: Aplikacioni nuk dërgon kurrë statistika përdorimi, raporte gabimesh apo të dhëna diagnostikuese në internet.
            • Zero kërkesa automatike ose në sfond në rrjet: Nuk kërkohet llogari dhe nuk kryhet asnjë lidhje automatike. Aplikacioni lidhet me GitHub Releases API vetëm kur ju klikoni manualisht “Kontrollo për Përditësime…”.
            • Ruajtje lokale në Mac-un tuaj: Të gjithë skenarët (.1564) dhe eksportet ruhen në dosjen që zgjidhni ju; shabllonet personale, kopjet e rikuperimit dhe kopjet automatike (çdo 3 minuta) ruhen lokalisht në ~/Library/Application Support/1564 Studio/ (jashtë iCloud Documents).
            • Format i hapur: Dokumentet .1564 përdorin një skemë të hapur JSON UTF-8 që mund ta lexoni dhe arkivoni lirisht pa asnjë bllokim.
            """,
            """
            1564 Studio is offline-first and collects zero personal data.

            • Zero telemetry & zero analytics: The app never sends usage metrics, crash reports, or tracking data over the network.
            • Zero automatic or background network requests: No account or cloud service is required. The app connects to the GitHub Releases API only when you explicitly click “Check for Updates…”.
            • Local-only storage: Your .1564 documents and exports stay wherever you save them; custom templates, recovery journals, and 3-minute rolling backups stay strictly local in ~/Library/Application Support/1564 Studio/ (outside iCloud Documents).
            • Open format: Every .1564 file is stored in a clean, open UTF-8 JSON schema that you can inspect, back up, and archive forever.
            """,
            lang
        )
    }
    public static func aboutTermsBody(_ lang: AppLanguage = .current) -> String {
        pick(
            """
            Pronësia e plotë e veprës suaj:
            Të gjitha të drejtat e autorit dhe pronësia intelektuale mbi çdo skenar, dramë, roman, ese apo dorëshkrim të krijuar me 1564 Studio i takojnë 100% ekskluzivisht autorit. 1564 Studio nuk pretendon asnjë të drejtë mbi përmbajtjen tuaj.

            Përdorimi i softuerit:
            1564 Studio shpërndahet si softuer me kod të hapur nën Licencën MIT, "siç është" ("AS IS"), pa garanci të shprehura apo të nënkuptuara. Ju mund ta përdorni lirisht për projekte personale, arsimore dhe komerciale.

            Përgjegjësia e kopjeve rezervë:
            Edhe pse 1564 Studio përfshin ruajtje atomike, rikuperim dhe backup automatik çdo 3 minuta në diskun lokal, rekomandohet gjithmonë ruajtja e kopjeve rezervë shtesë (p.sh. Time Machine ose disk i jashtëm) për dorëshkrimet kritike.
            """,
            """
            100% Author Ownership:
            You retain full, exclusive copyright and intellectual property ownership of every screenplay, stage play, novel, essay, and document you create or edit in 1564 Studio. 1564 Studio makes zero claim to your work.

            Software License & Distribution:
            1564 Studio is distributed freely under the MIT License on an "AS IS" basis, without warranty of any kind, express or implied. You are free to use it for personal, academic, and commercial productions.

            Backups & Local Files:
            While 1564 Studio includes atomic writes, crash recovery, and 3-minute local rolling backups, authors remain responsible for maintaining independent backups (such as Time Machine or external drives) of critical manuscripts.
            """,
            lang
        )
    }
    public static func aboutLicenseBody(_ lang: AppLanguage = .current) -> String {
        """
        MIT License

        Copyright (c) 2026 Florent Kurtalani

        Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:

        The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.

        THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

        Built natively with Swift and Apple AppKit for macOS Apple Silicon.
        """
    }
    public static func menuHideApp(_ lang: AppLanguage = .current) -> String { pick("Fshih 1564 Studio", "Hide 1564 Studio", lang) }
    public static func menuHideOthers(_ lang: AppLanguage = .current) -> String { pick("Fshih të tjerët", "Hide Others", lang) }
    public static func menuShowAll(_ lang: AppLanguage = .current) -> String { pick("Shfaq të gjitha", "Show All", lang) }
    public static func menuQuit(_ lang: AppLanguage = .current) -> String { pick("Dil nga 1564 Studio", "Quit 1564 Studio", lang) }

    public static func menuFile(_ lang: AppLanguage = .current) -> String { pick("Skedari", "File", lang) }
    public static func menuNew(_ lang: AppLanguage = .current) -> String { pick("Projekt i ri…", "New…", lang) }
    public static func menuOpen(_ lang: AppLanguage = .current) -> String { pick("Hap…", "Open…", lang) }
    public static func menuOpenRecent(_ lang: AppLanguage = .current) -> String { pick("Hap të fundit", "Open Recent", lang) }
    public static func menuClearRecent(_ lang: AppLanguage = .current) -> String { pick("Pastro listën", "Clear Menu", lang) }
    public static func menuNoRecent(_ lang: AppLanguage = .current) -> String { pick("Asnjë skedar i fundit", "No Recent Files", lang) }
    public static func menuSave(_ lang: AppLanguage = .current) -> String { pick("Ruaj", "Save", lang) }
    public static func menuSaveAs(_ lang: AppLanguage = .current) -> String { pick("Ruaj si…", "Save As…", lang) }
    public static func menuSaveAsTemplate(_ lang: AppLanguage = .current) -> String { pick("Ruaj si Shabllon…", "Save as Template…", lang) }
    public static func menuOpenBackupsFolder(_ lang: AppLanguage = .current) -> String { pick("Hap dosjen e kopjeve rezervë", "Open Backups Folder", lang) }
    public static func menuRevealLatestBackup(_ lang: AppLanguage = .current) -> String { pick("Shfaq kopjen e fundit", "Reveal Latest Backup", lang) }
    public static func menuTitlePage(_ lang: AppLanguage = .current) -> String { pick("Faqja e titullit & Paketa…", "Title Page & Packet…", lang) }
    public static func menuPrint(_ lang: AppLanguage = .current) -> String { pick("Printo…", "Print…", lang) }
    public static func menuCloseWindow(_ lang: AppLanguage = .current) -> String { pick("Mbyll dritaren", "Close Window", lang) }

    public static func menuEdit(_ lang: AppLanguage = .current) -> String { pick("Redakto", "Edit", lang) }
    public static func menuUndo(_ lang: AppLanguage = .current) -> String { pick("Zhbëj", "Undo", lang) }
    public static func menuRedo(_ lang: AppLanguage = .current) -> String { pick("Ribëj", "Redo", lang) }
    public static func menuCut(_ lang: AppLanguage = .current) -> String { pick("Prit", "Cut", lang) }
    public static func menuCopy(_ lang: AppLanguage = .current) -> String { pick("Kopjo", "Copy", lang) }
    public static func menuPaste(_ lang: AppLanguage = .current) -> String { pick("Ngjit", "Paste", lang) }
    public static func menuPasteAsPlainText(_ lang: AppLanguage = .current) -> String { pick("Ngjit si Tekst i Thjeshtë", "Paste as Plain Text", lang) }
    public static func menuSelectAll(_ lang: AppLanguage = .current) -> String { pick("Përzgjidh të gjitha", "Select All", lang) }
    public static func menuFind(_ lang: AppLanguage = .current) -> String { pick("Gjej…", "Find…", lang) }
    public static func menuFindAndReplace(_ lang: AppLanguage = .current) -> String { pick("Gjej dhe Zëvendëso…", "Find and Replace…", lang) }
    public static func menuFindNext(_ lang: AppLanguage = .current) -> String { pick("Gjej tjetrin", "Find Next", lang) }
    public static func menuFindPrevious(_ lang: AppLanguage = .current) -> String { pick("Gjej paraardhësin", "Find Previous", lang) }

    public static func menuFormat(_ lang: AppLanguage = .current) -> String { pick("Formati", "Format", lang) }
    public static func formatElements(_ lang: AppLanguage = .current, layoutMode: LayoutMode = .screenplayA4) -> [String] {
        switch layoutMode {
        case .screenplayA4:
            return lang == .sq
                ? ["Koka e skenës", "Veprim", "Personazh", "Didaskali", "Dialog", "Kalim"]
                : ["Scene Heading", "Action", "Character", "Parenthetical", "Dialogue", "Transition"]
        case .stagePlayModernA4, .stagePlayTraditionalA4:
            return lang == .sq
                ? ["Akt / Skenë", "Didaskali", "Personazh", "Sqarim", "Dialog", "Perde / Mbyllje"]
                : ["Act / Scene", "Stage Direction", "Character", "Parenthetical", "Dialogue", "Curtain / End"]
        case .commercialA4:
            return lang == .sq
                ? ["Plan", "Pamje", "Audio", "SFX / Muzikë", "Tekst", "Prerje / Titra"]
                : ["Shot", "Visual", "Audio", "SFX / Music", "Copy", "Cut / Super"]
        case .documentaryA4:
            return lang == .sq
                ? ["Sekuencë", "Pamje", "Folës", "Shënim", "Rrëfim", "Kalim"]
                : ["Sequence", "Footage", "Speaker", "Note", "Narration", "Transition"]
        case .proseA4:
            return lang == .sq
                ? ["Titull Kapitulli", "Paragraf", "Nëntitull", "Epigraf / Shënim", "Citat", "Ndarje Seksioni"]
                : ["Chapter Heading", "Body Paragraph", "Subheading", "Epigraph / Note", "Blockquote", "Section Break"]
        case .poetryA4:
            return lang == .sq
                ? ["Titull Poezie", "Varg / Strofë", "Kushtim", "Epigraf", "Refren", "Ndarje Strofe"]
                : ["Poem Title", "Verse / Stanza", "Dedication", "Epigraph", "Refrain", "Stanza Break"]
        case .essayA4:
            return lang == .sq
                ? ["Titull", "Paragraf", "Nëntitull", "Shënim", "Citat", "Ndarës"]
                : ["Heading", "Paragraph", "Subheading", "Note / Caption", "Blockquote", "Divider"]
        }
    }

    public static func menuView(_ lang: AppLanguage = .current) -> String { pick("Pamja", "View", lang) }
    public static func menuToggleNavigator(_ lang: AppLanguage = .current) -> String { pick("Shfaq/Fshih Projektin", "Show/Hide Project", lang) }
    public static func menuAppearance(_ lang: AppLanguage = .current) -> String { pick("Tema", "Appearance", lang) }
    public static func menuAppearanceDay(_ lang: AppLanguage = .current) -> String { pick("Ditë (Milk)", "Day (Milk)", lang) }
    public static func menuAppearanceNight(_ lang: AppLanguage = .current) -> String { pick("Natë (Obsidian)", "Night (Obsidian)", lang) }
    public static func menuTogglePaper(_ lang: AppLanguage = .current) -> String { pick("Ndërro fletën (E bardhë/E errët)", "Toggle Paper (White/Dark)", lang) }
    public static func menuZoomIn(_ lang: AppLanguage = .current) -> String { pick("Zmadho", "Zoom In", lang) }
    public static func menuZoomOut(_ lang: AppLanguage = .current) -> String { pick("Zvogëlo", "Zoom Out", lang) }
    public static func menuZoomActual(_ lang: AppLanguage = .current) -> String { pick("Madhësia aktuale (100%)", "Actual Size (100%)", lang) }
    public static func menuFullScreen(_ lang: AppLanguage = .current) -> String { pick("Ekran i plotë", "Toggle Full Screen", lang) }

    public static func menuWindow(_ lang: AppLanguage = .current) -> String { pick("Dritarja", "Window", lang) }
    public static func menuMinimize(_ lang: AppLanguage = .current) -> String { pick("Minimizo", "Minimize", lang) }
    public static func menuZoomWindow(_ lang: AppLanguage = .current) -> String { pick("Zmadho dritaren", "Zoom", lang) }

    // MARK: - Navigator & Context Menus
    public static func navigatorRoot(_ lang: AppLanguage = .current) -> String { pick("Projekti", "Project", lang) }
    public static func navigatorScenesHeader(_ lang: AppLanguage = .current) -> String { pick("SKENAT", "SCENES", lang) }
    public static func navigatorSeriesHeader(_ lang: AppLanguage = .current) -> String { pick("EPISODET", "EPISODES", lang) }
    public static func navigatorChaptersHeader(_ lang: AppLanguage = .current) -> String { pick("KAPITUJT", "CHAPTERS", lang) }
    public static func navigatorSectionsHeader(_ lang: AppLanguage = .current) -> String { pick("SEKSIONET", "SECTIONS", lang) }
    public static func navigatorNewEpisodeTooltip(_ lang: AppLanguage = .current) -> String { pick("Episod i ri", "New Episode", lang) }
    public static func navigatorNewChapterTooltip(_ lang: AppLanguage = .current) -> String { pick("Kapitull i ri", "New Chapter", lang) }
    public static func contextShowInFinder(_ lang: AppLanguage = .current) -> String { pick("Shfaq në Finder", "Show in Finder", lang) }
    public static func contextRename(_ lang: AppLanguage = .current) -> String { pick("Riemërto…", "Rename…", lang) }
    public static func contextDuplicate(_ lang: AppLanguage = .current) -> String { pick("Dupliko", "Duplicate", lang) }
    public static func contextCopyPath(_ lang: AppLanguage = .current) -> String { pick("Kopjo shtegun", "Copy Path", lang) }
    public static func contextNewEpisode(_ lang: AppLanguage = .current) -> String { pick("Episod i ri", "New Episode", lang) }
    public static func contextNewChapter(_ lang: AppLanguage = .current) -> String { pick("Kapitull i ri", "New Chapter", lang) }
    public static func contextDelete(_ lang: AppLanguage = .current) -> String { pick("Fshij", "Delete", lang) }
    public static func episodeDefault(_ number: Int, _ lang: AppLanguage = .current) -> String {
        lang == .sq ? "Episodi \(number)" : "Episode \(number)"
    }
    public static func chapterDefault(_ number: Int, _ lang: AppLanguage = .current) -> String {
        lang == .sq ? "Kapitulli \(number)" : "Chapter \(number)"
    }
    public static func actDefault(_ number: Int, _ lang: AppLanguage = .current) -> String {
        lang == .sq ? "Akti \(number)" : "Act \(number)"
    }
    public static func sceneDefault(_ number: Int, _ lang: AppLanguage = .current) -> String {
        lang == .sq ? "Skena \(number)" : "Scene \(number)"
    }

    // MARK: - Welcome Hub, Templates & Document Dialogs
    public static func welcomeHubTitle(_ lang: AppLanguage = .current) -> String { "1564 Studio" }
    public static func welcomeRecentHeader(_ lang: AppLanguage = .current) -> String { pick("PROJEKTET E FUNDIT", "RECENT PROJECTS", lang) }
    public static func welcomeNoRecent(_ lang: AppLanguage = .current) -> String { pick("Asnjë projekt i fundit", "No recent projects", lang) }
    public static func welcomeOpenFileButton(_ lang: AppLanguage = .current) -> String { pick("Hap skedar…", "Open File…", lang) }
    public static func templateCategoryFilmTVStage(_ lang: AppLanguage = .current) -> String { pick("Film, TV & Teatër", "Film, TV & Stage", lang) }
    public static func templateCategoryLiterary(_ lang: AppLanguage = .current) -> String { pick("Vepra Letrare", "Literary Works", lang) }
    public static func customizeYourOwnButton(_ lang: AppLanguage = .current) -> String { pick("Krijo Shabllonin Tënd…", "Customize Your Own…", lang) }
    public static func starterGuideLabel(_ lang: AppLanguage = .current) -> String { pick("Udhëzues Fillestar", "Starter Guide", lang) }
    public static func starterGuideTooltip(_ lang: AppLanguage = .current) -> String {
        pick(
            "Mbush dokumentin e ri me një udhëzues të shkurtër praktik për këtë format.",
            "Pre-populate new documents with a brief format-specific how-to guide.",
            lang
        )
    }

    public static func customBuilderTitle(_ lang: AppLanguage = .current) -> String { pick("Krijo Shabllonin Tënd", "Customize Your Own", lang) }
    public static func customBuilderNameLabel(_ lang: AppLanguage = .current) -> String { pick("Emri i shabllonit", "Template Name", lang) }
    public static func customBuilderNamePlaceholder(_ lang: AppLanguage = .current) -> String { pick("Shablloni im A4", "My Custom Template", lang) }
    public static func customBuilderBaseLayoutLabel(_ lang: AppLanguage = .current) -> String { pick("Formati bazë", "Base Layout", lang) }
    public static func customBuilderLayoutScreenplay(_ lang: AppLanguage = .current) -> String { pick("Skenar", "Screenplay", lang) }
    public static func customBuilderLayoutStage(_ lang: AppLanguage = .current) -> String { pick("Teatër", "Stage", lang) }
    public static func customBuilderLayoutProse(_ lang: AppLanguage = .current) -> String { pick("Prozë", "Prose", lang) }
    public static func customBuilderLayoutPoetry(_ lang: AppLanguage = .current) -> String { pick("Poezi", "Poetry", lang) }
    public static func customBuilderFontLabel(_ lang: AppLanguage = .current) -> String { pick("Fonti", "Font", lang) }
    public static func customBuilderStructureLabel(_ lang: AppLanguage = .current) -> String { pick("Struktura", "Structure", lang) }
    public static func customBuilderSingle(_ lang: AppLanguage = .current) -> String { pick("Dokument i vetëm", "Single Document", lang) }
    public static func customBuilderMultiEpisode(_ lang: AppLanguage = .current) -> String { pick("Shumë Episode", "Multi-Episode", lang) }
    public static func customBuilderMultiChapter(_ lang: AppLanguage = .current) -> String { pick("Shumë Kapituj", "Multi-Chapter", lang) }
    public static func customBuilderSaveOnly(_ lang: AppLanguage = .current) -> String { pick("Ruaj Shabllonin", "Save Template", lang) }
    public static func customBuilderSaveAndStart(_ lang: AppLanguage = .current) -> String { pick("Ruaj dhe Fillo", "Save & Start", lang) }

    public static func newProjectTitle(_ lang: AppLanguage = .current) -> String { pick("Projekt i ri", "New Project", lang) }
    public static func newProjectSingleTitle(_ lang: AppLanguage = .current) -> String { pick("Skenar i Vetëm", "Single Script", lang) }
    public static func newProjectSingleSubtitle(_ lang: AppLanguage = .current) -> String { pick("Film / Dramë / Episod i Vetëm", "Film / Drama / Single Episode", lang) }
    public static func newProjectSeriesTitle(_ lang: AppLanguage = .current) -> String { pick("Serial", "Series", lang) }
    public static func newProjectSeriesSubtitle(_ lang: AppLanguage = .current) -> String { pick("Projekt me Shumë Episode", "Multi-Episode Project", lang) }
    public static func newProjectNameLabel(_ lang: AppLanguage = .current) -> String { pick("Emri i projektit", "Project Name", lang) }
    public static func newProjectNamePlaceholder(_ lang: AppLanguage = .current) -> String { pick("Pa titull", "Untitled", lang) }
    public static func newProjectChooseLocation(_ lang: AppLanguage = .current) -> String { pick("Ruaj dhe Krijo…", "Choose Location…", lang) }
    public static func newProjectStartNow(_ lang: AppLanguage = .current) -> String { pick("Fillo menjëherë", "Start Immediately", lang) }
    public static func templateBuiltInHeader(_ lang: AppLanguage = .current) -> String { pick("SHABLLONET BAZË", "BUILT-IN", lang) }
    public static func templateCustomHeader(_ lang: AppLanguage = .current) -> String { pick("SHABLLONET E MIA", "MY TEMPLATES", lang) }
    public static func templateScreenplayTitle(_ lang: AppLanguage = .current) -> String { pick("Skenar Filmi", "Screenplay", lang) }
    public static func templateScreenplaySubtitle(_ lang: AppLanguage = .current) -> String { pick("Film A4 · Courier Prime 12pt", "Film A4 · Courier Prime 12pt", lang) }
    public static func templateTVSeriesTitle(_ lang: AppLanguage = .current) -> String { pick("Serial TV", "TV Series", lang) }
    public static func templateTVSeriesSubtitle(_ lang: AppLanguage = .current) -> String { pick("Shumë Episode A4 · Courier Prime 12pt", "Multi-Episode A4 · Courier Prime 12pt", lang) }
    public static func templateStagePlayModernTitle(_ lang: AppLanguage = .current) -> String { pick("Dramë — Moderne", "Stage Play — Modern", lang) }
    public static func templateStagePlayModernSubtitle(_ lang: AppLanguage = .current) -> String { pick("Teatër A4 · Times New Roman 12pt · Didaskali të pjerrëta", "Stage A4 · Times New Roman 12pt · Italic directions", lang) }
    public static func templateStagePlayTraditionalTitle(_ lang: AppLanguage = .current) -> String { pick("Dramë — Tradicionale", "Stage Play — Traditional", lang) }
    public static func templateStagePlayTraditionalSubtitle(_ lang: AppLanguage = .current) -> String { pick("Teatër A4 · Times New Roman 12pt · Didaskali të drejta", "Stage A4 · Times New Roman 12pt · Upright directions", lang) }
    public static func templateCommercialTitle(_ lang: AppLanguage = .current) -> String { pick("Spot / Animacion", "Commercial / Animation", lang) }
    public static func templateCommercialSubtitle(_ lang: AppLanguage = .current) -> String { pick("Spot A4 · Rrëfim ose Tabelë AV (2–3 kolona)", "Commercial A4 · Narrative or 2/3-Column AV Table", lang) }
    public static func templateDocumentaryTitle(_ lang: AppLanguage = .current) -> String { pick("Dokumentar", "Documentary", lang) }
    public static func templateDocumentarySubtitle(_ lang: AppLanguage = .current) -> String { pick("Dokumentar A4 · Rrëfim ose Tabelë AV (2–3 kolona)", "Documentary A4 · Narrative or 2/3-Column AV Table", lang) }

    // MARK: - AV Script Table Mode
    public static func avFormatModeLabel(_ lang: AppLanguage = .current) -> String { pick("Formati", "Format", lang) }
    public static func avFormatNarrative(_ lang: AppLanguage = .current) -> String { pick("Rrëfim", "Narrative", lang) }
    public static func avFormatTabular(_ lang: AppLanguage = .current) -> String { pick("Tabelë (AV Script)", "Tabular (AV Script)", lang) }
    public static func avColumnVisuals(_ lang: AppLanguage = .current) -> String { pick("Pamjet", "Visuals", lang) }
    public static func avColumnNarration(_ lang: AppLanguage = .current) -> String { pick("Naracioni", "Narration", lang) }
    public static func avColumnSound(_ lang: AppLanguage = .current) -> String { pick("Zëri / SFX", "Sound / SFX", lang) }
    public static func avLocalizedDefaultColumns(_ lang: AppLanguage = .current) -> [AVScriptColumn] {
        AVScriptTable.defaultColumns(
            visualsTitle: avColumnVisuals(lang),
            narrationTitle: avColumnNarration(lang),
            soundTitle: avColumnSound(lang)
        )
    }
    public static func avAddRowButton(_ lang: AppLanguage = .current) -> String { pick("Shto Rresht", "Add Row", lang) }
    public static func avDeleteRowButton(_ lang: AppLanguage = .current) -> String { pick("Fshij Rreshtin", "Delete Row", lang) }
    public static func avAddColumnButton(_ lang: AppLanguage = .current) -> String { pick("Shto Kolonë", "Add Column", lang) }
    public static func avDeleteColumnButton(_ lang: AppLanguage = .current) -> String { pick("Fshij Kolonën", "Delete Column", lang) }
    public static func avNewColumnDefaultTitle(_ number: Int, _ lang: AppLanguage = .current) -> String {
        lang == .sq ? "Kolona \(number)" : "Column \(number)"
    }
    public static func avMoveRowUpTooltip(_ lang: AppLanguage = .current) -> String { pick("Ngjit rreshtin lart", "Move Row Up", lang) }
    public static func avMoveRowDownTooltip(_ lang: AppLanguage = .current) -> String { pick("Zbrit rreshtin poshtë", "Move Row Down", lang) }
    public static func avThreeColumnsOption(_ lang: AppLanguage = .current) -> String { pick("3 Kolona", "3 Columns", lang) }
    public static func avTwoColumnsOption(_ lang: AppLanguage = .current) -> String { pick("2 Kolona", "2 Columns", lang) }
    public static func avRenameColumnMenuItem(_ lang: AppLanguage = .current) -> String { pick("Riemërto Kolonën…", "Rename Column…", lang) }
    public static func avRenameColumnHint(_ lang: AppLanguage = .current) -> String { pick("Kliko dy herë për ta riemërtuar", "Double-click to rename", lang) }
    public static func avRowCount(_ count: Int, _ lang: AppLanguage = .current) -> String {
        if lang == .sq {
            return count == 1 ? "1 rresht" : "\(count) rreshta"
        }
        return count == 1 ? "1 row" : "\(count) rows"
    }
    public static func avTablePDFTitle(_ lang: AppLanguage = .current) -> String { pick("SKENAR AV (TABELË)", "AV SCRIPT TABLE", lang) }
    public static func templateNovelTitle(_ lang: AppLanguage = .current) -> String { pick("Roman / Novelë", "Novel / Novella", lang) }
    public static func templateNovelSubtitle(_ lang: AppLanguage = .current) -> String {
        let font = TypographyFontCatalog.defaultProseFontFamily
        return pick("Shumë Kapituj A4 · \(font) 12pt · Margjina 1\" · 1.35×", "Multi-Chapter A4 · \(font) 12pt · 1\" margins · 1.35×", lang)
    }
    public static func templateShortStoryTitle(_ lang: AppLanguage = .current) -> String { pick("Tregim", "Short Story", lang) }
    public static func templateShortStorySubtitle(_ lang: AppLanguage = .current) -> String {
        let font = TypographyFontCatalog.defaultShortStoryFontFamily
        return pick("Dokument i vetëm A4 · \(font) 12pt · Paragrafë me kryeradhë", "Single document A4 · \(font) 12pt · Prose indent", lang)
    }
    public static func templatePoetryTitle(_ lang: AppLanguage = .current) -> String { pick("Poezi", "Poetry", lang) }
    public static func templatePoetrySubtitle(_ lang: AppLanguage = .current) -> String {
        let font = TypographyFontCatalog.defaultPoetryFontFamily
        return pick("Poezi A4 · \(font) 12pt · Margjina të gjera · Hapësira strofash", "Poetry A4 · \(font) 12pt · Generous margins · Stanza spacing", lang)
    }
    public static func templateEssayTitle(_ lang: AppLanguage = .current) -> String { pick("Ese / Artikull", "Essay / Article", lang) }
    public static func templateEssaySubtitle(_ lang: AppLanguage = .current) -> String {
        let font = TypographyFontCatalog.defaultEssayFontFamily
        return pick("Ese A4 · \(font) 11.5pt · Tituj të pastër & Citate", "Essay A4 · \(font) 11.5pt · Clean headings & blockquotes", lang)
    }
    public static func templateBadgeScreenplay(_ lang: AppLanguage = .current) -> String { pick("Skenar A4", "Screenplay A4", lang) }
    public static func templateBadgeSeries(_ lang: AppLanguage = .current) -> String { pick("Serial A4", "TV Series A4", lang) }
    public static func templateBadgeStagePlay(_ lang: AppLanguage = .current) -> String { pick("Teatër A4", "Stage Play A4", lang) }
    public static func templateBadgeCommercial(_ lang: AppLanguage = .current) -> String { pick("Spot A4", "Commercial A4", lang) }
    public static func templateBadgeDocumentary(_ lang: AppLanguage = .current) -> String { pick("Dokumentar A4", "Documentary A4", lang) }
    public static func templateBadgeNovel(_ lang: AppLanguage = .current) -> String { pick("Roman A4", "Novel A4", lang) }
    public static func templateBadgeProse(_ lang: AppLanguage = .current) -> String { pick("Prozë A4", "Prose A4", lang) }
    public static func templateBadgePoetry(_ lang: AppLanguage = .current) -> String { pick("Poezi A4", "Poetry A4", lang) }
    public static func templateBadgeEssay(_ lang: AppLanguage = .current) -> String { pick("Ese A4", "Essay A4", lang) }
    public static func saveAsTemplateTitle(_ lang: AppLanguage = .current) -> String { pick("Ruaj si Shabllon", "Save as Template", lang) }
    public static func saveAsTemplateMessage(_ lang: AppLanguage = .current) -> String { pick("Ruan formatin e faqes, fontet, numërimin e skenave dhe strukturën për projekte të reja.", "Saves layout, typography, scene numbering, and structure for new projects.", lang) }
    public static func saveAsTemplatePlaceholder(_ lang: AppLanguage = .current) -> String { pick("Emri i shabllonit", "Template Name", lang) }
    public static func renameDocumentTitle(_ lang: AppLanguage = .current) -> String { pick("Riemërto dokumentin", "Rename Document", lang) }
    public static func renameEpisodeTitle(_ lang: AppLanguage = .current) -> String { pick("Riemërto episodin", "Rename Episode", lang) }
    public static func renameChapterTitle(_ lang: AppLanguage = .current) -> String { pick("Riemërto kapitullin", "Rename Chapter", lang) }
    public static func renameButton(_ lang: AppLanguage = .current) -> String { pick("Riemërto", "Rename", lang) }
    public static func duplicateSuffix(_ lang: AppLanguage = .current) -> String { pick("kopje", "copy", lang) }
    public static func unsavedChangesTitle(_ lang: AppLanguage = .current) -> String { pick("Ruaj ndryshimet?", "Save changes?", lang) }
    public static func unsavedChangesMessage(_ lang: AppLanguage = .current) -> String { pick("Ky dokument nuk është ruajtur ende në disk.", "This document has not been saved to disk yet.", lang) }
    public static func dontSaveButton(_ lang: AppLanguage = .current) -> String { pick("Mos ruaj", "Don’t Save", lang) }
    public static func fileExistsError(_ lang: AppLanguage = .current) -> String { pick("Një skedar me këtë emër ekziston tashmë.", "A file with this name already exists.", lang) }
    public static func fileOpenInAnotherWindowTitle(_ lang: AppLanguage = .current) -> String {
        pick("Skedari është i hapur në një dritare tjetër", "File Is Open in Another Window", lang)
    }
    public static func fileOpenInAnotherWindowMessage(_ fileName: String, _ lang: AppLanguage = .current) -> String {
        lang == .sq
            ? "“\(fileName)” është i hapur në një dritare tjetër. Zgjidhni një emër tjetër skedari."
            : "“\(fileName)” is open in another window. Please choose a different filename."
    }

    // MARK: - Title Page, Development Packet & Character Stats Hub
    public static func titlePageSheetTitle(_ lang: AppLanguage = .current) -> String { pick("Faqja e titullit", "Title Page", lang) }
    public static func hubTabTitlePage(_ lang: AppLanguage = .current) -> String { pick("Faqja e titullit", "Title Page", lang) }
    public static func hubTabDevelopmentPacket(_ lang: AppLanguage = .current) -> String { pick("Paketa e Zhvillimit", "Development Packet", lang) }
    public static func hubTabCharacterStats(_ lang: AppLanguage = .current) -> String { pick("Statistikat e Personazheve", "Character Stats", lang) }
    public static func saveButton(_ lang: AppLanguage = .current) -> String { pick("Ruaj", "Save", lang) }
    public static func cancelButton(_ lang: AppLanguage = .current) -> String { pick("Anulo", "Cancel", lang) }
    public static func titlePageFields(_ lang: AppLanguage = .current) -> [String] {
        lang == .sq
            ? ["Titulli *", "Episodi / Drafti", "Bazuar në", "Autori *", "Data", "Vendi", "Email", "Telefoni"]
            : ["Title *", "Episode / Draft", "Based on", "Author *", "Date", "Location", "Email", "Phone"]
    }
    public static func titlePageValidationHint(_ lang: AppLanguage = .current) -> String {
        pick(
            "Plotësoni Titullin dhe Autorin për të ruajtur Faqen e titullit.",
            "Enter both Title and Author to save Title Page changes.",
            lang
        )
    }
    public static func titlePageBasedOnPrefix(_ lang: AppLanguage = .current) -> String {
        pick("Bazuar në ", "Based on ", lang)
    }
    public static func titlePageWrittenBy(_ lang: AppLanguage = .current) -> String {
        pick("Shkruar nga", "Written by", lang)
    }

    public static func devSectionTitle(_ section: DevelopmentSection, _ lang: AppLanguage = .current) -> String {
        switch section {
        case .logline: return pick("Logline", "Logline", lang)
        case .synopsis: return pick("Sinopsisi", "Synopsis", lang)
        case .stepOutline: return pick("Skica e Skenave", "Step Outline", lang)
        case .treatment: return pick("Trajtimi", "Treatment", lang)
        }
    }

    public static func devSectionTargetBadge(_ section: DevelopmentSection, _ lang: AppLanguage = .current) -> String {
        switch section {
        case .logline: return pick("25–35 fjalë · Koha e tashme", "25–35 words · Present tense", lang)
        case .synopsis: return pick("300–500 fjalë · 1–2 faqe · Koha e tashme", "300–500 words · 1–2 pages · Present tense", lang)
        case .stepOutline: return pick("Skena të numëruara · Vendi, veprimi, pika kthyese", "Numbered beats · Location, action, turning point", lang)
        case .treatment: return pick("Rrëfim vizual në prozë · Me akte/sekuenca", "Visual prose narrative · By act/sequence", lang)
        }
    }

    public static func devSectionGuide(_ section: DevelopmentSection, _ lang: AppLanguage = .current) -> String {
        switch section {
        case .logline:
            return pick(
                "1–2 fjali (25–35 fjalë), koha e tashme: Kur [NGJARJA NXITËSE] ndodh, një [PROTAGONIST ME DEFEKT] duhet të [QËLLIMI] përballë [PENGESËS/ANTAGONISTIT] para se [RREZIKU/PASOJA].",
                "1–2 sentences (25–35 words), present tense: When [INCITING INCIDENT] strikes, a [FLAWED PROTAGONIST] must [GOAL] against [ANTAGONIST/OBSTACLE] before [STAKES].",
                lang
            )
        case .synopsis:
            return pick(
                "1–2 faqe (300–500 fjalë), koha e tashme, harku i plotë me 3 akte:\n\n• Akti I: Prezanto protagonistin, botën e tij, ngjarjen nxitëse dhe vendimin që nis historinë.\n• Akti II: Përshkallëzimi i konfliktit, pengesat kryesore, pika e mesit dhe kriza më e thellë.\n• Akti III: Përballja kulmore dhe zgjidhja — zbuloje qartë fundin (sinopsisi nuk është reklamë, por udhërrëfyes i plotë për producentët).",
                "1–2 pages (300–500 words), present tense, full 3-act arc:\n\n• Act I: Introduce the flawed protagonist, their world, the inciting incident, and the goal.\n• Act II: Rising obstacles, antagonist pressure, midpoint turn, and lowest point.\n• Act III: Climax and resolution — always reveal the ending (a studio synopsis is a complete blueprint, not a teaser).",
                lang
            )
        case .stepOutline:
            return pick(
                "Rëndit çdo skenë të numëruar si një hap dramatik (koha e tashme):\n\n1. INT. VENDI - DITË — Kush është në skenë, çfarë do, çfarë ndodh dhe si ndryshon drejtimi i historisë (pika kthyese).\n2. EXT. VENDI - NATË — Pasoja e drejtpërdrejtë e skenës paraardhëse dhe pengesa e re.\n\nMbaje fokusin te veprimi i dukshëm dhe shkaku–pasoja, pa dialogë të plotë.",
                "List numbered scene-by-scene beats in present tense:\n\n1. INT. LOCATION - DAY — Who enters, their immediate goal, key action, and the turning point that pushes into the next scene.\n2. EXT. LOCATION - NIGHT — Direct consequence of the previous beat and the escalating obstacle.\n\nFocus on visible action and cause-and-effect rather than full dialogue.",
                lang
            )
        case .treatment:
            return pick(
                "Rrëfim vizual në prozë, i ndarë me akte ose sekuenca, në kohën e tashme:\n\n• Shkruaj atë që kamera sheh dhe dëgjon, me tonin, atmosferën dhe ritmin emocional të filmit.\n• Shëno nën-titujt e akteve/sekuencave (p.sh. AKTI I, SEKUENCA 1) dhe lidh qartë evolucionin e personazheve.\n• Përfshij pikat kyçe dramatike dhe zbuloje plotësisht fundin e veprës.",
                "Visual prose narrative organized by act or sequence, written in present tense:\n\n• Describe what we see and hear on screen, conveying tone, atmosphere, and emotional rhythm.\n• Use clear act/sequence headings (e.g., ACT I, SEQUENCE 1) to track character arcs and stakes.\n• Deliver every major turning point and explicitly reveal the ending.",
                lang
            )
        }
    }

    public static func devWordCount(_ count: Int, targetMax: Int?, _ lang: AppLanguage = .current) -> String {
        if let targetMax {
            return lang == .sq ? "\(count) / \(targetMax) fjalë" : "\(count) / \(targetMax) words"
        }
        return lang == .sq ? "\(count) fjalë" : "\(count) words"
    }

    public static func devIncludeInPDF(_ lang: AppLanguage = .current) -> String {
        pick("Përfshi në eksportin PDF", "Include in PDF export", lang)
    }

    public static func devExportPacketPDF(_ lang: AppLanguage = .current) -> String {
        pick("Eksporto Paketën PDF…", "Export Packet PDF…", lang)
    }

    public static func devPacketPDFTitle(_ lang: AppLanguage = .current) -> String {
        pick("PAKETA E ZHVILLIMIT", "DEVELOPMENT PACKET", lang)
    }

    public static func devPacketEmptyNotice(_ lang: AppLanguage = .current) -> String {
        pick("Nuk ka ende përmbajtje në Paketën e Zhvillimit.", "No Development Packet content has been entered yet.", lang)
    }

    public static func statsIncludeInPDF(_ lang: AppLanguage = .current) -> String {
        pick("Përfshi faqen e Personazheve & Statistikave në PDF", "Include Cast & Stats page in PDF", lang)
    }

    public static func statsPDFTitle(_ lang: AppLanguage = .current) -> String {
        pick("KASTI & STATISTIKAT E PERSONAZHEVE", "CAST & CHARACTER STATISTICS", lang)
    }

    public static func statsColCharacter(_ lang: AppLanguage = .current) -> String { pick("Personazhi", "Character", lang) }
    public static func statsColScenes(_ lang: AppLanguage = .current) -> String { pick("Skena", "Scenes", lang) }
    public static func statsColBlocksLines(_ lang: AppLanguage = .current) -> String { pick("Blloqe / Rreshta", "Blocks / Lines", lang) }
    public static func statsColWords(_ lang: AppLanguage = .current) -> String { pick("Fjalë", "Words", lang) }
    public static func statsColShare(_ lang: AppLanguage = .current) -> String { pick("Pjesa %", "Dialogue %", lang) }
    public static func statsSummaryCharacters(_ count: Int, _ lang: AppLanguage = .current) -> String {
        lang == .sq ? "\(count) personazhe" : "\(count) characters"
    }
    public static func statsSummaryScenes(_ count: Int, _ lang: AppLanguage = .current) -> String {
        lang == .sq ? "\(count) skena" : "\(count) scenes"
    }
    public static func statsSummaryBlocks(_ count: Int, _ lang: AppLanguage = .current) -> String {
        lang == .sq ? "\(count) blloqe dialogu" : "\(count) dialogue blocks"
    }
    public static func statsSummaryWords(_ count: Int, _ lang: AppLanguage = .current) -> String {
        lang == .sq ? "\(count) fjalë dialogu" : "\(count) dialogue words"
    }
    public static func statsEmptyState(_ lang: AppLanguage = .current) -> String {
        pick("Nuk u gjetën ende personazhe me dialog në këtë dokument.", "No speaking characters found in this document yet.", lang)
    }

    // MARK: - Legacy Import Sheet
    public static func legacyImportTitle(_ lang: AppLanguage = .current) -> String { pick("Importo si episod", "Import as Episode", lang) }
    public static func legacyOriginal(_ lang: AppLanguage = .current) -> String { pick("Origjinali", "Original", lang) }
    public static func legacyProposed(_ lang: AppLanguage = .current) -> String { pick("Propozimi", "Proposed", lang) }
    public static func applyButton(_ lang: AppLanguage = .current) -> String { pick("Zbato", "Apply", lang) }
    public static func confidenceExact(_ lang: AppLanguage = .current) -> String { pick("E saktë", "Exact", lang) }
    public static func confidenceContextual(_ lang: AppLanguage = .current) -> String { pick("Nga konteksti", "Contextual", lang) }
    public static func confidenceAmbiguous(_ lang: AppLanguage = .current) -> String { pick("Për kontroll", "Needs review", lang) }

    // MARK: - Interchange Errors & Warnings
    public static func fdxErrorInvalidUTF8(_ lang: AppLanguage = .current) -> String {
        pick(
            "Skedari FDX nuk është i koduar në UTF-8 të vlefshëm.",
            "The FDX file is not valid UTF-8.",
            lang
        )
    }
    public static func fdxErrorInvalidXML(_ detail: String, _ lang: AppLanguage = .current) -> String {
        lang == .sq
            ? "Skedari FDX përmban XML të pavlefshëm: \(detail)"
            : "The FDX file contains invalid XML: \(detail)"
    }
    public static func fdxErrorMissingRootElement(_ lang: AppLanguage = .current) -> String {
        pick("Dokumenti nuk ka element rrënjë.", "The document has no root element.", lang)
    }
    public static func fdxErrorUnsupportedRootElement(_ name: String, _ lang: AppLanguage = .current) -> String {
        lang == .sq
            ? "Elementi rrënjë '\(name)' nuk është dokument Final Draft (<FinalDraft>)."
            : "Root element '\(name)' is not a Final Draft (<FinalDraft>) document."
    }
    public static func fdxErrorMissingContent(_ lang: AppLanguage = .current) -> String {
        pick("Dokumentit FDX i mungon nyja <Content>.", "The FDX document is missing the <Content> element.", lang)
    }
    public static func fdxWarningDualDialogue(_ lang: AppLanguage = .current) -> String {
        pick(
            "DualDialogue u konvertua në paragrafë të njëpasnjëshëm.",
            "DualDialogue was converted into sequential paragraphs.",
            lang
        )
    }
    public static func fdxWarningUnsupportedElement(_ rawType: String, _ lang: AppLanguage = .current) -> String {
        lang == .sq
            ? "Elementi FDX '\(rawType)' u hartëzua si Veprim."
            : "FDX element '\(rawType)' was mapped to Action."
    }
    public static func fountainErrorInvalidUTF8(_ lang: AppLanguage = .current) -> String {
        pick(
            "Skedari Fountain nuk është i koduar në UTF-8 të vlefshëm.",
            "The Fountain file is not valid UTF-8.",
            lang
        )
    }
    public static func fountainErrorMalformedContent(_ detail: String, _ lang: AppLanguage = .current) -> String {
        lang == .sq
            ? "Skedari Fountain përmban strukturë të pavlefshme: \(detail)"
            : "The Fountain file contains malformed content: \(detail)"
    }
    public static func fountainErrorBinaryNUL(_ lang: AppLanguage = .current) -> String {
        pick("Skedari përmban bajte binare (NUL).", "The file contains binary NUL bytes.", lang)
    }
    public static func fountainErrorEmptyDocument(_ lang: AppLanguage = .current) -> String {
        pick("Skedari Fountain është bosh.", "The Fountain file is empty.", lang)
    }
    public static func fountainWarningUnclosedBoneyard(_ lang: AppLanguage = .current) -> String {
        pick(
            "Koment /* i pambyllur u injorua në fund të dokumentit.",
            "Unclosed /* boneyard comment was ignored at the end of the document.",
            lang
        )
    }
    public static func fountainWarningUnclosedNote(_ lang: AppLanguage = .current) -> String {
        pick(
            "Shënim [[ i pambyllur u ruajt si tekst.",
            "Unclosed [[ note was preserved as plain text.",
            lang
        )
    }

    public static func closeButton(_ lang: AppLanguage = .current) -> String {
        pick("Mbyll", "Close", lang)
    }
}

public extension AVScriptTable {
    static func defaultColumns(language: AppLanguage) -> [AVScriptColumn] {
        AppStrings.avLocalizedDefaultColumns(language)
    }
}
