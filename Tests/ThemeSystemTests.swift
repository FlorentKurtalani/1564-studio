import AppKit
import XCTest
@testable import Studio

@MainActor
final class ThemeSystemTests: XCTestCase {
    private var savedThemeMode: AppThemeMode = .night

    override func setUp() {
        super.setUp()
        savedThemeMode = AppThemeMode.current
    }

    override func tearDown() {
        AppThemeMode.current = savedThemeMode
        super.tearDown()
    }

    private func assertColorsEqual(_ lhs: NSColor, _ rhs: NSColor, accuracy: CGFloat = 0.004, file: StaticString = #filePath, line: UInt = #line) {
        let a = lhs.usingColorSpace(.sRGB) ?? lhs
        let b = rhs.usingColorSpace(.sRGB) ?? rhs
        XCTAssertEqual(a.redComponent, b.redComponent, accuracy: accuracy, file: file, line: line)
        XCTAssertEqual(a.greenComponent, b.greenComponent, accuracy: accuracy, file: file, line: line)
        XCTAssertEqual(a.blueComponent, b.blueComponent, accuracy: accuracy, file: file, line: line)
        XCTAssertEqual(a.alphaComponent, b.alphaComponent, accuracy: accuracy, file: file, line: line)
    }

    // MARK: - 1. AppThemeMode Persistence & Semantic Token Resolution

    func testAppThemeModePersistsAndResolvesDistinctDayVsNightTokens() throws {
        let suiteName = "studio.1564.theme.test.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        // Default when unset is Night (Warm Obsidian)
        XCTAssertEqual(AppThemeMode.load(from: defaults), .night)

        // Persists .day and .night cleanly
        AppThemeMode.save(.day, to: defaults)
        XCTAssertEqual(AppThemeMode.load(from: defaults), .day)
        AppThemeMode.save(.night, to: defaults)
        XCTAssertEqual(AppThemeMode.load(from: defaults), .night)

        // Verify live notification broadcast on current theme switch
        var notificationCount = 0
        let token = NotificationCenter.default.addObserver(
            forName: .studioThemeDidChange,
            object: nil,
            queue: nil
        ) { _ in
            notificationCount += 1
        }
        defer { NotificationCenter.default.removeObserver(token) }

        AppThemeMode.current = .night
        let baselineNotifications = notificationCount
        AppThemeMode.current = .day
        XCTAssertEqual(notificationCount, baselineNotifications + 1)
        // Setting same mode should not emit duplicate broadcast
        AppThemeMode.current = .day
        XCTAssertEqual(notificationCount, baselineNotifications + 1)

        // Verify Day (Warm Milk — Editorial Monochrome) tokens (no harsh #FFFFFF glare)
        assertColorsEqual(StudioBrand.windowBackground, NSColor(rgb: 0xF2EFE9))
        assertColorsEqual(StudioBrand.surface, NSColor(rgb: 0xEAE6DE))
        assertColorsEqual(StudioBrand.card, NSColor(rgb: 0xFAF8F4))
        assertColorsEqual(StudioBrand.cardHover, NSColor(rgb: 0xF4F0E8))
        assertColorsEqual(StudioBrand.border, NSColor(rgb: 0xDCD6CC))
        assertColorsEqual(StudioBrand.textPrimary, NSColor(rgb: 0x181715))
        assertColorsEqual(StudioBrand.textSecondary, NSColor(rgb: 0x6B665E))
        assertColorsEqual(StudioBrand.pillPrimaryBg, NSColor(rgb: 0x181715))
        assertColorsEqual(StudioBrand.pillPrimaryText, NSColor(rgb: 0xFAF8F4))
        assertColorsEqual(StudioBrand.pillSecondaryBg, NSColor(rgb: 0xE6E1D8))
        assertColorsEqual(StudioBrand.pillSecondaryText, NSColor(rgb: 0x181715))
        assertColorsEqual(StudioBrand.accent, NSColor(rgb: 0xC96A1B))

        // Switch to Night (Warm Obsidian) and verify distinct tokens
        AppThemeMode.current = .night
        XCTAssertEqual(notificationCount, baselineNotifications + 2)

        assertColorsEqual(StudioBrand.windowBackground, NSColor(rgb: 0x141413))
        assertColorsEqual(StudioBrand.surface, NSColor(rgb: 0x1C1C1A))
        assertColorsEqual(StudioBrand.card, NSColor(rgb: 0x242422))
        assertColorsEqual(StudioBrand.cardHover, NSColor(rgb: 0x2C2C29))
        assertColorsEqual(StudioBrand.border, NSColor(rgb: 0x2E2E2B))
        assertColorsEqual(StudioBrand.textPrimary, NSColor(rgb: 0xF2EFE9))
        assertColorsEqual(StudioBrand.textSecondary, NSColor(rgb: 0x9A958C))
        assertColorsEqual(StudioBrand.pillPrimaryBg, NSColor(rgb: 0xF2EFE9))
        assertColorsEqual(StudioBrand.pillPrimaryText, NSColor(rgb: 0x141413))
        assertColorsEqual(StudioBrand.pillSecondaryBg, NSColor(rgb: 0x262624))
        assertColorsEqual(StudioBrand.pillSecondaryText, NSColor(rgb: 0xF2EFE9))
        assertColorsEqual(StudioBrand.accent, NSColor(rgb: 0xEA7600))

        XCTAssertNotEqual(StudioSheetPalette.day.windowBg, StudioSheetPalette.night.windowBg)
        XCTAssertNotEqual(StudioSheetPalette.day.primaryText, StudioSheetPalette.night.primaryText)
    }

    // MARK: - 2. Strict Independence of AppThemeMode vs. Paper Mode

    func testTogglingAppThemePreservesIndependentPaperModeAndViceVersa() throws {
        _ = NSApplication.shared
        AppThemeMode.current = .night

        let recoveryDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("1564-theme-independence-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: recoveryDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: recoveryDir) }

        let workspace = Workspace(unsavedDocument: StudioDocument(), recoveryDirectory: recoveryDir)
        defer { workspace.window?.close() }

        // 1. Night chrome + Dark Paper (initial)
        XCTAssertEqual(AppThemeMode.current, .night)
        XCTAssertFalse(workspace.isWarmPaper)
        XCTAssertEqual(workspace.window?.appearance?.name, .darkAqua)
        assertColorsEqual(workspace.textView.backgroundColor, StudioBrand.paperDark)
        assertColorsEqual(workspace.textAdapter.ink, StudioBrand.inkDarkPaper)

        // 2. Toggle Paper to White Paper -> Night chrome MUST remain .night
        workspace.togglePaper()
        XCTAssertTrue(workspace.isWarmPaper)
        XCTAssertEqual(AppThemeMode.current, .night)
        XCTAssertEqual(workspace.window?.appearance?.name, .darkAqua)
        assertColorsEqual(workspace.textView.backgroundColor, StudioBrand.paperWhite)
        assertColorsEqual(workspace.textAdapter.ink, StudioBrand.inkLightPaper)

        // 3. Switch App Appearance to Day -> White Paper MUST remain White Paper
        AppThemeMode.current = .day
        XCTAssertEqual(workspace.window?.appearance?.name, .aqua)
        XCTAssertTrue(workspace.isWarmPaper)
        assertColorsEqual(workspace.textView.backgroundColor, StudioBrand.paperWhite)
        assertColorsEqual(workspace.textAdapter.ink, StudioBrand.inkLightPaper)

        // 4. Toggle Paper to Dark Paper while in Day chrome -> Day chrome MUST remain .day
        workspace.togglePaper()
        XCTAssertFalse(workspace.isWarmPaper)
        XCTAssertEqual(AppThemeMode.current, .day)
        XCTAssertEqual(workspace.window?.appearance?.name, .aqua)
        assertColorsEqual(workspace.textView.backgroundColor, StudioBrand.paperDark)
        assertColorsEqual(workspace.textAdapter.ink, StudioBrand.inkDarkPaper)

        // 5. Switch App Appearance back to Night -> Dark Paper MUST remain Dark Paper
        AppThemeMode.current = .night
        XCTAssertEqual(workspace.window?.appearance?.name, .darkAqua)
        XCTAssertFalse(workspace.isWarmPaper)
        assertColorsEqual(workspace.textView.backgroundColor, StudioBrand.paperDark)
        assertColorsEqual(workspace.textAdapter.ink, StudioBrand.inkDarkPaper)
    }

    // MARK: - 3. WCAG Contrast Verification (>= 7.0:1 Primary, >= 4.5:1 Secondary)

    func testDayAndNightPalettesMeetHighContrastStandards() {
        for palette in [StudioSheetPalette.day, StudioSheetPalette.night] {
            // Primary text against window, surface, and card backgrounds must exceed WCAG AAA (>= 7.0:1)
            XCTAssertGreaterThanOrEqual(
                StudioBrand.contrastRatio(between: palette.primaryText, and: palette.windowBg),
                7.0
            )
            XCTAssertGreaterThanOrEqual(
                StudioBrand.contrastRatio(between: palette.primaryText, and: palette.surfaceBg),
                7.0
            )
            XCTAssertGreaterThanOrEqual(
                StudioBrand.contrastRatio(between: palette.primaryText, and: palette.cardBg),
                7.0
            )

            // Editorial pills must exceed WCAG AAA (>= 7.0:1)
            XCTAssertGreaterThanOrEqual(
                StudioBrand.contrastRatio(between: palette.pillPrimaryText, and: palette.pillPrimaryBg),
                7.0
            )
            XCTAssertGreaterThanOrEqual(
                StudioBrand.contrastRatio(between: palette.pillSecondaryText, and: palette.pillSecondaryBg),
                7.0
            )

            // Secondary text against surface and card must meet WCAG AA (>= 4.5:1)
            XCTAssertGreaterThanOrEqual(
                StudioBrand.contrastRatio(between: palette.secondaryText, and: palette.surfaceBg),
                4.5
            )
            XCTAssertGreaterThanOrEqual(
                StudioBrand.contrastRatio(between: palette.secondaryText, and: palette.cardBg),
                4.5
            )
        }

        // Independent Paper ink vs paper backgrounds must exceed WCAG AAA (>= 7.0:1)
        XCTAssertGreaterThanOrEqual(
            StudioBrand.contrastRatio(between: StudioBrand.inkLightPaper, and: StudioBrand.paperWhite),
            7.0
        )
        XCTAssertGreaterThanOrEqual(
            StudioBrand.contrastRatio(between: StudioBrand.inkDarkPaper, and: StudioBrand.paperDark),
            7.0
        )
    }

    // MARK: - 4. Adaptive Day/Night Shakespeare Emblem Badge & Live Updates

    func testAdaptiveLogoBadgeUpdatesLiveAndRendersRetinaDayAndNightTreatments() throws {
        _ = NSApplication.shared
        AppThemeMode.current = .night

        // Exact badge backing & border tokens
        assertColorsEqual(StudioBrand.logoBackingColor(for: .night), NSColor(rgb: 0x141413))
        assertColorsEqual(StudioBrand.logoBorderColor(for: .night), NSColor(rgb: 0x2E2E2B))
        assertColorsEqual(StudioBrand.logoBackingColor(for: .day), NSColor(rgb: 0xFAF8F4))
        assertColorsEqual(StudioBrand.logoBorderColor(for: .day), NSColor(rgb: 0xDCD6CC))

        // Reusable badge initializes with current theme and updates live on studioThemeDidChange
        let badge = StudioLogoBadgeView(size: 34)
        XCTAssertEqual(badge.currentThemeMode, .night)
        XCTAssertEqual(badge.layer?.cornerRadius ?? 0, 17, accuracy: 0.01)
        XCTAssertNotNil(badge.renderedImage)
        XCTAssertEqual(badge.renderedImage?.size, NSSize(width: 34, height: 34))
        assertColorsEqual(try XCTUnwrap(badge.layer?.backgroundColor.flatMap(NSColor.init(cgColor:))), NSColor(rgb: 0x141413))
        assertColorsEqual(try XCTUnwrap(badge.layer?.borderColor.flatMap(NSColor.init(cgColor:))), NSColor(rgb: 0x2E2E2B))

        // Toggle live to Day (Warm Milk)
        AppThemeMode.current = .day
        XCTAssertEqual(badge.currentThemeMode, .day)
        assertColorsEqual(try XCTUnwrap(badge.layer?.backgroundColor.flatMap(NSColor.init(cgColor:))), NSColor(rgb: 0xFAF8F4))
        assertColorsEqual(try XCTUnwrap(badge.layer?.borderColor.flatMap(NSColor.init(cgColor:))), NSColor(rgb: 0xDCD6CC))

        // Verify Retina (@2x+) CGImage output from StudioBrand.logoImage(for:size:)
        let dayImg = StudioBrand.logoImage(for: .day, size: 72)
        let nightImg = StudioBrand.logoImage(for: .night, size: 72)
        XCTAssertEqual(dayImg.size, NSSize(width: 72, height: 72))
        XCTAssertEqual(nightImg.size, NSSize(width: 72, height: 72))
        let dayCG = try XCTUnwrap(dayImg.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let nightCG = try XCTUnwrap(nightImg.cgImage(forProposedRect: nil, context: nil, hints: nil))
        XCTAssertGreaterThanOrEqual(dayCG.width, 144)
        XCTAssertGreaterThanOrEqual(nightCG.width, 144)

        // Verify Day gravure tone-mapping turns cool #F2F1F5 background -> Warm Ivory #FAF8F4
        // and dark ink #08080A -> Deep Ink #181715 while preserving saturated #EA7600 accents.
        var testPixels: [UInt8] = [
            242, 241, 245, 255,   // Cool light background (#F2F1F5)
            8, 8, 10, 255,        // Dark ink (#08080A)
            234, 118, 0, 255,     // Amber earring accent (#EA7600)
            255, 255, 255, 255    // Pure white highlight
        ]
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let srcCtx = try XCTUnwrap(CGContext(
            data: &testPixels,
            width: 4,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 16,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let srcCG = try XCTUnwrap(srcCtx.makeImage())
        let gravureCG = try XCTUnwrap(StudioBrand.makeDayGravureCGImage(from: srcCG, fromDarkSource: false))
        var outPixels = [UInt8](repeating: 0, count: 16)
        let outCtx = try XCTUnwrap(CGContext(
            data: &outPixels,
            width: 4,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 16,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        outCtx.draw(gravureCG, in: CGRect(x: 0, y: 0, width: 4, height: 1))

        // Pixel 0 (#F2F1F5) -> Warm Ivory (#FAF8F4 = 250, 248, 244)
        XCTAssertEqual(Int(outPixels[0]), 250, accuracy: 2)
        XCTAssertEqual(Int(outPixels[1]), 248, accuracy: 2)
        XCTAssertEqual(Int(outPixels[2]), 244, accuracy: 2)
        // Pixel 1 (#08080A) -> Deep Ink (#181715 = 24, 23, 21)
        XCTAssertEqual(Int(outPixels[4]), 24, accuracy: 2)
        XCTAssertEqual(Int(outPixels[5]), 23, accuracy: 2)
        XCTAssertEqual(Int(outPixels[6]), 21, accuracy: 2)
        // Pixel 2 (#EA7600) -> Preserved saturated amber accent
        XCTAssertEqual(Int(outPixels[8]), 234, accuracy: 3)
        XCTAssertEqual(Int(outPixels[9]), 118, accuracy: 3)
        XCTAssertEqual(Int(outPixels[10]), 0, accuracy: 3)

        // Toggle back to Night
        AppThemeMode.current = .night
        XCTAssertEqual(badge.currentThemeMode, .night)
    }
}
