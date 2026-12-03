import Foundation

public extension Notification.Name {
    static let studioStarterGuideDidChange = Notification.Name("studio.1564.starterGuideDidChange")
}

/// Tailored, self-referential starter guides for every built-in and custom template
/// in both English (`en`) and Albanian (`sq`), normalized to Unicode NFC.
enum TemplateStarterGuides {
    private enum Family {
        case screenplay
        case stagePlay
        case prose
        case poetry
        case essay
    }

    static func elements(for template: DocumentTemplate, language: AppLanguage = .current) -> [ScriptElement] {
        let family = resolvedFamily(for: template)
        let specs: [(ElementType, String)]
        switch family {
        case .screenplay:
            specs = screenplaySpecs(language)
        case .stagePlay:
            specs = stagePlaySpecs(language)
        case .prose:
            specs = proseSpecs(language)
        case .poetry:
            specs = poetrySpecs(language)
        case .essay:
            specs = essaySpecs(language)
        }
        return specs.map { type, text in
            ScriptElement(
                type: type,
                runs: [TextRun(text: text.precomposedStringWithCanonicalMapping)]
            )
        }
    }

    private static func resolvedFamily(for template: DocumentTemplate) -> Family {
        switch template.id {
        case DocumentTemplate.screenplay.id,
             DocumentTemplate.tvSeries.id,
             DocumentTemplate.commercial.id,
             DocumentTemplate.documentary.id:
            return .screenplay
        case DocumentTemplate.stagePlayModern.id,
             DocumentTemplate.stagePlayTraditional.id:
            return .stagePlay
        case DocumentTemplate.novel.id,
             DocumentTemplate.shortStory.id:
            return .prose
        case DocumentTemplate.poetry.id:
            return .poetry
        case DocumentTemplate.essay.id:
            return .essay
        default:
            switch template.layoutMode {
            case .screenplayA4, .commercialA4, .documentaryA4:
                return .screenplay
            case .stagePlayModernA4, .stagePlayTraditionalA4:
                return .stagePlay
            case .proseA4:
                return .prose
            case .poetryA4:
                return .poetry
            case .essayA4:
                return .essay
            }
        }
    }

    private static func screenplaySpecs(_ lang: AppLanguage) -> [(ElementType, String)] {
        if lang == .sq {
            return [
                (.sceneHeading, "INT. DHOMA E SHKRIMTARIT - DITË"),
                (.action, "Një shkrimtar ulet në një tavolinë të pastër. Meqë skena ndodh brenda, shkroi INT. në krye të faqes — 1564 Studio e njohu vetë Titullin e Skenës dhe me Enter kaloi direkt në Veprim."),
                (.character, "SHKRIMTARI"),
                (.parenthetical, "(duke shtypur Tab një herë)"),
                (.dialogue, "Një Tab e kthen rreshtin në Personazh. Enter zbret direkt në Dialog. Shtyp një kllapë të hapur për Didaskali — pa e prekur mausin."),
                (.action, "Shtyp ⌘E në çdo moment për të eksportuar PDF A4, Final Draft (.fdx) ose Fountain. Shtyp ⇧⌘R për Asistentin e Formatimit, ose ngjit çdo skenar me ⌘V që të formatohet vetë."),
                (.transition, "PRERJE NË:")
            ]
        }
        return [
            (.sceneHeading, "INT. WRITER'S ROOM - DAY"),
            (.action, "A writer sits at a clean desk. Because the scene happens indoors, they typed INT. at the top of the page — 1564 Studio detected the Scene Heading automatically and moved smoothly into Action on Enter."),
            (.character, "WRITER"),
            (.parenthetical, "(pressing Tab once)"),
            (.dialogue, "One Tab turns a line into a Character. Enter drops straight into Dialogue. Type an opening parenthesis for a Parenthetical — no mouse needed."),
            (.action, "Press ⌘E anytime to export industry-standard A4 PDF, Final Draft (.fdx), or Fountain. Press ⇧⌘R to open Format Assistant, or paste any script with ⌘V to auto-format it instantly."),
            (.transition, "CUT TO:")
        ]
    }

    private static func stagePlaySpecs(_ lang: AppLanguage) -> [(ElementType, String)] {
        if lang == .sq {
            return [
                (.sceneHeading, "AKTI I — SKENA 1"),
                (.action, "Një skenë e zbrazët e ndriçuar nga një reflektor i ngrohtë. Didaskalitë skenike ndahen vizualisht nga teksti i folur për lexim të qartë në prova."),
                (.character, "AKTORI"),
                (.parenthetical, "(duke u afruar te buza e skenës)"),
                (.dialogue, "Përdor Tab për emrin e personazhit dhe Enter për replikat. 1564 Studio e mban dramën të pastër në A4, gati për prova ose printim me ⌘P.")
            ]
        }
        return [
            (.sceneHeading, "ACT I — SCENE 1"),
            (.action, "An empty stage lit by a single warm spotlight. Stage directions appear cleanly separated from spoken text for effortless rehearsal reading."),
            (.character, "ACTOR"),
            (.parenthetical, "(stepping toward the edge of the stage)"),
            (.dialogue, "Use Tab to introduce a character and Enter to write their lines. 1564 Studio keeps your stage play clean on A4 paper, ready for rehearsal or printing with ⌘P.")
        ]
    }

    private static func proseSpecs(_ lang: AppLanguage) -> [(ElementType, String)] {
        if lang == .sq {
            return [
                (.sceneHeading, "KAPITULLI I PARË"),
                (.action, "Ky shabllon është i ndërtuar për prozë letrare pa shpërqendrime. Rregullat e skenarit fiken automatikisht që fjalitë të rrjedhin natyrshëm."),
                (.action, "Përdor shiritin lart për Faqen e Parë dhe Paketën e Zhvillimit, rregullo fontin te Menaxheri i Fonteve, ose eksporto PDF A4 me ⌘E. Puna ruhet vetë dhe bën backup çdo 3 minuta.")
            ]
        }
        return [
            (.sceneHeading, "CHAPTER ONE"),
            (.action, "This template is tailored for distraction-free literary prose. Screenplay SmartType rules stay turned off so your sentences flow naturally without interruptions."),
            (.action, "Use the top bar to open your First Page & Development Packet (logline, synopsis, notes), customize typography in Font Manager, or export a clean A4 PDF with ⌘E. Your work autosaves and backs up every 3 minutes.")
        ]
    }

    private static func poetrySpecs(_ lang: AppLanguage) -> [(ElementType, String)] {
        if lang == .sq {
            return [
                (.sceneHeading, "POEZI PA TITULL"),
                (.action, "Çdo Enter nis një varg të ri,"),
                (.action, "i pastër në faqe, i qetë dhe pa nxitim."),
                (.action, "Pa shkronja automatike, pa dritare të tepërta —"),
                (.action, "vetëm ritëm, hapësirë e bardhë dhe eksport A4 me ⌘E.")
            ]
        }
        return [
            (.sceneHeading, "UNTITLED POEM"),
            (.action, "Each Enter starts a new line of verse,"),
            (.action, "clean on the page, quiet and unhurried."),
            (.action, "No auto-caps, no screenplay popups —"),
            (.action, "just rhythm, whitespace, and A4 export with ⌘E.")
        ]
    }

    private static func essaySpecs(_ lang: AppLanguage) -> [(ElementType, String)] {
        if lang == .sq {
            return [
                (.sceneHeading, "ARTI I SHKRIMIT TË QARTË"),
                (.action, "Fillo me tezën ose argumentin kryesor. Përdor nëntituj për të strukturuar seksionet dhe mbaj fokusin te qartësia."),
                (.action, "Gjithçka mbetet 100% offline në Mac-un tënd me backup automatik. Shtyp ⌘P për printim ose ⌘E për PDF A4.")
            ]
        }
        return [
            (.sceneHeading, "THE ART OF CLEAR WRITING"),
            (.action, "Begin with your thesis or opening argument. Use headings to structure sections and keep your focus on clarity and rhythm."),
            (.action, "Everything stays 100% offline on your Mac with automatic rolling backups. Press ⌘P to print or ⌘E to export a finished A4 PDF.")
        ]
    }

    // MARK: - Tabular AV Script Starter Rows (Documentary & Commercial / Animation)

    static func avTableRows(for template: DocumentTemplate, language: AppLanguage = .current) -> [AVScriptRow] {
        let isCommercial = template.kind == .commercial || template.layoutMode == .commercialA4
        if isCommercial {
            return commercialAVRows(language)
        }
        return documentaryAVRows(language)
    }

    private static func documentaryAVRows(_ lang: AppLanguage) -> [AVScriptRow] {
        if lang == .sq {
            return [
                AVScriptRow(
                    visuals: "PG / Portret — Drita e mëngjesit hyn në një studio të qetë. Personazhi shikon nga dritarja.",
                    narration: "Kjo tabelë AV me 3 kolona ndan qartë pamjen nga naracioni dhe zëri. Shtyp Tab për të kaluar në qelizën tjetër, ose Shift+Tab për t'u kthyer.",
                    sound: "Ambjent i vazhdueshëm dhome + violonçel i lehtë hyn ngadalë."
                ),
                AVScriptRow(
                    visuals: "PM — Fotografi arkivore mbi një tavolinë druri. Afrim i ngadaltë drejt një kartoline të vjetër.",
                    narration: "Përdor shiritin lart për të kaluar me 1 klikim mes 3 kolonave (Pamjet, Naracioni, Zëri) dhe 2 kolonave — shënimet e kolonës së fshehur nuk humbasin kurrë.",
                    sound: "Fëshfërimë e lehtë letre (SFX). Violonçeli mban një notë të ngrohtë."
                ),
                AVScriptRow(
                    visuals: "PP — Duar që kthejnë faqen e një blloku shënimesh. Prerje në errësirë.",
                    narration: "Shtyp ⌘↩ për rresht të ri, ⌘P për printim ose ⌘E për të eksportuar tabelën në PDF A4. Gjithçka ruhet automatikisht.",
                    sound: "Muzika mbyllet pastër; ambjenti shuhet ngadalë."
                )
            ]
        }
        return [
            AVScriptRow(
                visuals: "WS / Portrait — Morning light enters a quiet studio. The subject looks out the window.",
                narration: "This 3-column AV table separates what we see from what we hear. Press Tab to move across cells, or Shift+Tab to go back.",
                sound: "Continuous room ambiance + soft solo cello fades in."
            ),
            AVScriptRow(
                visuals: "MS — Archival photographs spread across a wooden table. Slow push-in on a dated postcard.",
                narration: "Use the top bar to switch between 3 Columns (Visuals, Narration, Sound) and 2 Columns anytime — hidden column notes are never lost.",
                sound: "Subtle paper rustle (SFX). Cello holds a warm low note."
            ),
            AVScriptRow(
                visuals: "CU — Hands turning a page in a field notebook. Cut to black.",
                narration: "Press ⌘↩ to add a new row, ⌘P to print, or ⌘E to export a bordered multi-column A4 PDF. Everything autosaves locally.",
                sound: "Music resolves cleanly; ambiance fades out."
            )
        ]
    }

    private static func commercialAVRows(_ lang: AppLanguage) -> [AVScriptRow] {
        if lang == .sq {
            return [
                AVScriptRow(
                    visuals: "PP — Produkti kryesor ose personazhi i animuar në dritë të pastër. Lëvizje dinamike drejt skenës.",
                    narration: "ZËRI (V.O.): Çdo histori e madhe nis me një kuadër. Shtyp Tab mes qelizave për të sinkronizuar pamjen, tekstin dhe zërin.",
                    sound: "Efekt kalimi i shpejtë (SFX) + ritëm dinamik muzikor."
                ),
                AVScriptRow(
                    visuals: "PM — Kartela e animuar shfaqet pastër krahas demonstrimit kryesor.",
                    narration: "PERSONAZHI: Të duhet tabelë më e thjeshtë me 2 kolona? Ndërro kolonat lart — shënimet te Zëri/SFX ruhen të sigurta.",
                    sound: "Efekt delikat (SFX) + akord i ngrohtë sinti."
                ),
                AVScriptRow(
                    visuals: "PG — Logoja dhe slogani në qendër të kuadrit.",
                    narration: "ZËRI (V.O.): Shtyp ⌘↩ për rresht të ri, ose ⌘E për të eksportuar tabelën A4 në PDF për klientin.",
                    sound: "Akord final (music sting) + mbyllje e pastër."
                )
            ]
        }
        return [
            AVScriptRow(
                visuals: "CU — Hero product or animated character catches the morning light. Dynamic whip-pan into the main scene.",
                narration: "VOICEOVER: Every great story starts with a single frame. Press Tab across cells to time visuals against copy and sound.",
                sound: "Crisp whoosh (SFX) + upbeat percussive rhythm starts."
            ),
            AVScriptRow(
                visuals: "MS — Animated title card pops in cleanly alongside key feature demonstration.",
                narration: "CHARACTER: Need a simpler 2-column layout? Toggle 2 Columns above — your Sound/SFX notes stay safely preserved.",
                sound: "Playful pop (SFX) + warm synth chord builds."
            ),
            AVScriptRow(
                visuals: "WIDE — Brand lockup & tagline centered on a clean canvas.",
                narration: "VOICEOVER: Press ⌘↩ for a new beat, or ⌘E to export a client-ready A4 AV Script PDF.",
                sound: "Signature music sting + crisp fade out."
            )
        ]
    }
}
