import AppKit
import ImageIO

public extension Notification.Name {
    static let studioThemeDidChange = Notification.Name("studio.1564.themeDidChange")
}

/// System-wide UI chrome appearance mode (strictly independent of Page Paper mode).
public enum AppThemeMode: String, Codable, CaseIterable, Equatable, Sendable {
    case day
    case night

    public static let defaultsKey = "studio.1564.themeMode"

    public static func load(from defaults: UserDefaults = .standard) -> AppThemeMode {
        guard let raw = defaults.string(forKey: defaultsKey),
              let mode = AppThemeMode(rawValue: raw) else {
            return .night
        }
        return mode
    }

    public static func save(_ mode: AppThemeMode, to defaults: UserDefaults = .standard) {
        defaults.set(mode.rawValue, forKey: defaultsKey)
    }

    public static var current: AppThemeMode {
        get { load() }
        set {
            let previous = load()
            save(newValue)
            if previous != newValue {
                NotificationCenter.default.post(name: .studioThemeDidChange, object: nil)
            }
        }
    }

    public var isDay: Bool { self == .day }

    @MainActor
    public var nsAppearance: NSAppearance? {
        NSAppearance(named: self == .day ? .aqua : .darkAqua)
    }
}

/// Official 1564 Studio Creative-Director Design System tokens.
/// Dynamically resolves Day (Warm Milk — Editorial Monochrome) vs. Night (Warm Obsidian),
/// while keeping Paper tokens (White Paper #FAF8F4 vs. Dark Paper #1B1B19) strictly independent.
public enum StudioBrand {
    // MARK: - Dynamic Chrome Hierarchy (resolved via AppThemeMode.current)

    public static var currentPalette: StudioSheetPalette { .forTheme(AppThemeMode.current) }

    public static var windowBackground: NSColor { currentPalette.windowBg }
    public static var bgDesk: NSColor { currentPalette.windowBg }
    public static var surface: NSColor { currentPalette.surfaceBg }
    public static var bgSidebar: NSColor { currentPalette.surfaceBg }
    public static var bgBar: NSColor { currentPalette.surfaceBg }
    public static var topBar: NSColor { currentPalette.surfaceBg }
    public static var bgSurface: NSColor { currentPalette.cardBg }
    public static var card: NSColor { currentPalette.cardBg }
    public static var inputBackground: NSColor { currentPalette.inputBg }
    public static var bgElevated: NSColor { currentPalette.cardHoverBg }
    public static var cardHover: NSColor { currentPalette.cardHoverBg }
    public static var borderSubtle: NSColor { currentPalette.borderColor }
    public static var border: NSColor { currentPalette.borderColor }
    public static var divider: NSColor { currentPalette.borderColor }

    // MARK: - Dynamic Text & Editorial Pill Hierarchy

    public static var textPrimary: NSColor { currentPalette.primaryText }
    public static var textSecondary: NSColor { currentPalette.secondaryText }
    public static var textMuted: NSColor { currentPalette.mutedText }
    public static var textSubtle: NSColor { currentPalette.guideText }
    public static var pillPrimaryBg: NSColor { currentPalette.pillPrimaryBg }
    public static var pillPrimaryText: NSColor { currentPalette.pillPrimaryText }
    public static var pillSecondaryBg: NSColor { currentPalette.pillSecondaryBg }
    public static var pillSecondaryText: NSColor { currentPalette.pillSecondaryText }

    // MARK: - Functional Brand Accents (used surgically)

    public static var accent: NSColor { currentPalette.accent }
    public static var green: NSColor { currentPalette.success }
    public static var pink: NSColor { currentPalette.critical }

    // MARK: - Independent Paper Theme Tokens (NEVER coupled to Day/Night UI Chrome)

    /// Warm Milk White Paper (#FAF8F4) with Deep Ink (#181715).
    public static let paperWhite = NSColor(rgb: 0xFAF8F4)
    public static let inkLightPaper = NSColor(rgb: 0x181715)

    /// Matte Charcoal Dark Paper (#1B1B19) with Warm Milk Ink (#EAE6DE).
    public static let paperDark = NSColor(rgb: 0x1B1B19)
    public static let inkDarkPaper = NSColor(rgb: 0xEAE6DE)

    public static func paperBackground(warmPaper: Bool) -> NSColor {
        warmPaper ? paperWhite : paperDark
    }

    public static func paperInk(warmPaper: Bool) -> NSColor {
        warmPaper ? inkLightPaper : inkDarkPaper
    }

    public static func paperAccent(warmPaper: Bool) -> NSColor {
        warmPaper ? NSColor(rgb: 0xC96A1B) : NSColor(rgb: 0xEA7600)
    }

    public struct PaperBackdropStyle: Sendable {
        public let borderColor: NSColor
        public let shadowColor: NSColor
        public let shadowOpacity: Float
        public let shadowRadius: CGFloat
        public let shadowOffset: CGSize
    }

    /// Brandbook v3.1 paper card border & shadow treatment for every Desk × Paper combination.
    public static func paperBackdropStyle(appMode: AppThemeMode, warmPaper: Bool) -> PaperBackdropStyle {
        let palette = StudioSheetPalette.forTheme(appMode)
        switch appMode {
        case .day:
            return PaperBackdropStyle(
                borderColor: warmPaper ? palette.borderColor : StudioSheetPalette.night.borderColor,
                shadowColor: palette.primaryText,
                shadowOpacity: warmPaper ? 0.08 : 0.16,
                shadowRadius: 10,
                shadowOffset: CGSize(width: 0, height: -2)
            )
        case .night:
            return PaperBackdropStyle(
                borderColor: palette.borderColor,
                shadowColor: .black,
                shadowOpacity: warmPaper ? 0.30 : 0.22,
                shadowRadius: warmPaper ? 12 : 8,
                shadowOffset: CGSize(width: 0, height: -2)
            )
        }
    }

    // MARK: - Geometry & Spacing

    public static let radiusCard: CGFloat = 10
    public static let radiusControl: CGFloat = 8
    public static let radiusCompact: CGFloat = 6
    public static let buttonHeight: CGFloat = 32
    public static let buttonHorizontalPadding: CGFloat = 14
    public static let buttonIconGap: CGFloat = 8

    // MARK: - WCAG 2.1 Relative Luminance & Contrast Verification

    public static func relativeLuminance(of color: NSColor) -> Double {
        let srgb = color.usingColorSpace(.sRGB) ?? color
        func linearize(_ channel: CGFloat) -> Double {
            let c = Double(max(0, min(1, channel)))
            return c <= 0.03928 ? (c / 12.92) : pow((c + 0.055) / 1.055, 2.4)
        }
        let r = linearize(srgb.redComponent)
        let g = linearize(srgb.greenComponent)
        let b = linearize(srgb.blueComponent)
        return 0.2126 * r + 0.7152 * g + 0.0722 * b
    }

    public static func contrastRatio(between foreground: NSColor, and background: NSColor) -> Double {
        let l1 = relativeLuminance(of: foreground)
        let l2 = relativeLuminance(of: background)
        let lighter = max(l1, l2)
        let darker = min(l1, l2)
        return (lighter + 0.05) / (darker + 0.05)
    }

    @MainActor
    static func makeDivider(color: NSColor = StudioBrand.borderSubtle) -> NSView {
        let line = NSView()
        line.wantsLayer = true
        line.layer?.backgroundColor = color.cgColor
        line.translatesAutoresizingMaskIntoConstraints = false
        line.heightAnchor.constraint(equalToConstant: 1).isActive = true
        return line
    }

    // MARK: - Adaptive Day/Night Shakespeare Emblem

    public static func logoBackingColor(for mode: AppThemeMode) -> NSColor {
        mode == .day ? NSColor(rgb: 0xFAF8F4) : NSColor(rgb: 0x141413)
    }

    public static func logoBorderColor(for mode: AppThemeMode) -> NSColor {
        mode == .day ? NSColor(rgb: 0xDCD6CC) : NSColor(rgb: 0x2E2E2B)
    }

    @MainActor
    private static var cachedDaySourceCG: CGImage?
    @MainActor
    private static var cachedNightSourceCG: CGImage?
    @MainActor
    private static var cachedDayGravureCG: CGImage?
    @MainActor
    private static var didLoadLogoSources = false
    @MainActor
    private static var renderedLogoCache: [String: NSImage] = [:]

    @MainActor
    private static func loadBundledLogoSourcesIfNeeded() {
        guard !didLoadLogoSources else { return }
        didLoadLogoSources = true
        if let nightURL = Bundle.main.url(forResource: "Shakespeare", withExtension: "png") {
            cachedNightSourceCG = loadCGImage(at: nightURL)
        }
        if let dayURL = Bundle.main.url(forResource: "ShakespeareDay", withExtension: "png") {
            cachedDaySourceCG = loadCGImage(at: dayURL)
        }
        if let daySrc = cachedDaySourceCG {
            cachedDayGravureCG = makeDayGravureCGImage(from: daySrc, fromDarkSource: false)
        } else if let nightSrc = cachedNightSourceCG {
            cachedDayGravureCG = makeDayGravureCGImage(from: nightSrc, fromDarkSource: true)
        }
    }

    private static func loadCGImage(at url: URL) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }

    /// Transforms the Shakespeare artwork into a Warm Ivory (#FAF8F4) & Deep Ink (#181715)
    /// editorial gravure seal while preserving crisp anti-aliased edges and brand accents.
    static func makeDayGravureCGImage(from source: CGImage, fromDarkSource: Bool) -> CGImage? {
        let width = source.width
        let height = source.height
        guard width > 0, height > 0 else { return nil }
        let bytesPerRow = width * 4
        var pixels = [UInt8](repeating: 0, count: height * bytesPerRow)
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        ctx.interpolationQuality = .high
        ctx.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))

        // Warm Ivory (#FAF8F4) and Deep Ink (#181715) in normalized sRGB [0, 1]
        let ivoryR: Float = 250.0 / 255.0
        let ivoryG: Float = 248.0 / 255.0
        let ivoryB: Float = 244.0 / 255.0
        let inkR: Float = 24.0 / 255.0
        let inkG: Float = 23.0 / 255.0
        let inkB: Float = 21.0 / 255.0

        let count = width * height
        for idx in 0..<count {
            let offset = idx * 4
            let a = pixels[offset + 3]
            if a == 0 { continue }
            let r = Float(pixels[offset]) / 255.0
            let g = Float(pixels[offset + 1]) / 255.0
            let b = Float(pixels[offset + 2]) / 255.0

            let cMax = max(r, max(g, b))
            let cMin = min(r, min(g, b))
            let chroma = cMax - cMin
            let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b

            // Map neutral tones smoothly onto Deep Ink (#181715) -> Warm Ivory (#FAF8F4)
            let normalized: Float
            if fromDarkSource {
                // Dark background (~0.04) -> 1.0 (Warm Ivory), bright strokes (~0.95) -> 0.0 (Deep Ink)
                normalized = 1.0 - max(0, min(1, (lum - 0.05) / 0.88))
            } else {
                // Dark ink (~0.03) -> 0.0 (Deep Ink), light background (#F2F1F5, ~0.947) -> 1.0 (Warm Ivory)
                normalized = max(0, min(1, (lum - 0.03) / 0.91))
            }
            let gravR = inkR + (ivoryR - inkR) * normalized
            let gravG = inkG + (ivoryG - inkG) * normalized
            let gravB = inkB + (ivoryB - inkB) * normalized

            // Preserve saturated editorial accents (amber earring, forest green & crimson piping)
            let satWeight = max(0, min(1, (chroma - 0.05) / 0.12))
            let outR = gravR + (r - gravR) * satWeight
            let outG = gravG + (g - gravG) * satWeight
            let outB = gravB + (b - gravB) * satWeight

            pixels[offset] = UInt8(max(0, min(255, Int((outR * 255.0).rounded()))))
            pixels[offset + 1] = UInt8(max(0, min(255, Int((outG * 255.0).rounded()))))
            pixels[offset + 2] = UInt8(max(0, min(255, Int((outB * 255.0).rounded()))))
        }

        return ctx.makeImage()
    }

    /// Renders a crisp, Retina-ready circular Shakespeare emblem adapted to Day (Warm Ivory)
    /// or Night (Warm Obsidian) chrome.
    @MainActor
    public static func logoImage(
        for mode: AppThemeMode,
        size: CGFloat,
        includeBorder: Bool = true
    ) -> NSImage {
        let clampedSize = max(12, size)
        let scale = max(2.0, NSScreen.main?.backingScaleFactor ?? 2.0)
        let pixelSize = Int((clampedSize * scale).rounded())
        let cacheKey = "\(mode.rawValue)-\(pixelSize)-\(includeBorder ? 1 : 0)"
        if let cached = renderedLogoCache[cacheKey] {
            return cached
        }
        loadBundledLogoSourcesIfNeeded()
        let source = (mode == .day) ? cachedDayGravureCG : cachedNightSourceCG
        let rendered = renderLogoBadge(
            portrait: source,
            mode: mode,
            size: clampedSize,
            scale: scale,
            includeBorder: includeBorder
        )
        renderedLogoCache[cacheKey] = rendered
        return rendered
    }

    static func renderLogoBadge(
        portrait: CGImage?,
        mode: AppThemeMode,
        size: CGFloat,
        scale: CGFloat = 2.0,
        includeBorder: Bool = true
    ) -> NSImage {
        let effectiveScale = max(2.0, scale)
        let pixelSize = max(16, Int((size * effectiveScale).rounded()))
        let px = CGFloat(pixelSize)
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(
            data: nil,
            width: pixelSize,
            height: pixelSize,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return NSImage(size: NSSize(width: size, height: size))
        }

        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)
        ctx.interpolationQuality = .high

        let fullRect = CGRect(x: 0, y: 0, width: px, height: px)
        ctx.clear(fullRect)

        let circlePath = CGPath(ellipseIn: fullRect, transform: nil)
        let backing = logoBackingColor(for: mode).usingColorSpace(.sRGB) ?? logoBackingColor(for: mode)

        // 1. Circular editorial backing (#FAF8F4 Day / #141413 Night)
        ctx.saveGState()
        ctx.addPath(circlePath)
        ctx.clip()
        ctx.setFillColor(backing.cgColor)
        ctx.fill(fullRect)

        // 2. Crisp 2x Retina Shakespeare portrait composited seamlessly onto backing
        if let portrait {
            let bleed = px * 0.015
            let drawRect = fullRect.insetBy(dx: -bleed, dy: -bleed)
            if mode == .night {
                // Lighten lifts #080C0D source corners cleanly into #141413 Warm Obsidian
                ctx.setBlendMode(.lighten)
            } else {
                ctx.setBlendMode(.normal)
            }
            ctx.draw(portrait, in: drawRect)
        }
        ctx.restoreGState()

        // 3. Optional 1pt hairline border (#DCD6CC Day / #2E2E2B Night)
        if includeBorder {
            let border = logoBorderColor(for: mode).usingColorSpace(.sRGB) ?? logoBorderColor(for: mode)
            let lineWidth = effectiveScale
            let strokeRect = fullRect.insetBy(dx: lineWidth / 2.0, dy: lineWidth / 2.0)
            ctx.setStrokeColor(border.cgColor)
            ctx.setLineWidth(lineWidth)
            ctx.strokeEllipse(in: strokeRect)
        }

        guard let cgImage = ctx.makeImage() else {
            return NSImage(size: NSSize(width: size, height: size))
        }
        return NSImage(cgImage: cgImage, size: NSSize(width: size, height: size))
    }
}

/// Reusable circular Shakespeare emblem badge that adapts live between Day (Warm Ivory gravure seal)
/// and Night (Warm Obsidian high-contrast medallion) on `Notification.Name.studioThemeDidChange`.
@MainActor
public final class StudioLogoBadgeView: NSView {
    public let badgeSize: CGFloat
    public private(set) var currentThemeMode: AppThemeMode
    public var tracksGlobalTheme: Bool

    private let imageView = NSImageView()

    public var renderedImage: NSImage? {
        imageView.image
    }

    public init(size: CGFloat, themeMode: AppThemeMode? = nil) {
        self.badgeSize = max(16, size)
        self.currentThemeMode = themeMode ?? AppThemeMode.current
        self.tracksGlobalTheme = (themeMode == nil)
        super.init(frame: NSRect(x: 0, y: 0, width: self.badgeSize, height: self.badgeSize))

        wantsLayer = true
        layer?.cornerRadius = self.badgeSize / 2.0
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        translatesAutoresizingMaskIntoConstraints = false

        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(imageView)

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: self.badgeSize),
            heightAnchor.constraint(equalToConstant: self.badgeSize),
            imageView.topAnchor.constraint(equalTo: topAnchor),
            imageView.bottomAnchor.constraint(equalTo: bottomAnchor),
            imageView.leadingAnchor.constraint(equalTo: leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: trailingAnchor)
        ])

        setAccessibilityRole(.image)
        setAccessibilityLabel("1564 Studio")
        applyTheme(self.currentThemeMode)

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleThemeDidChange),
            name: .studioThemeDidChange,
            object: nil
        )
    }

    required init?(coder: NSCoder) { fatalError() }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    public func applyTheme(_ mode: AppThemeMode = AppThemeMode.current) {
        currentThemeMode = mode
        layer?.backgroundColor = StudioBrand.logoBackingColor(for: mode).cgColor
        layer?.borderColor = StudioBrand.logoBorderColor(for: mode).cgColor
        imageView.image = StudioBrand.logoImage(for: mode, size: badgeSize, includeBorder: false)
    }

    @objc private func handleThemeDidChange() {
        guard tracksGlobalTheme else { return }
        applyTheme(AppThemeMode.current)
    }
}

/// Complete semantic palette for Day (Warm Milk) and Night (Warm Obsidian) chrome,
/// plus paper-scoped surface helpers where independent paper cards are rendered.
public struct StudioSheetPalette: Sendable {
    public let mode: AppThemeMode
    public var isLight: Bool { mode == .day }

    public let windowBg: NSColor
    public let surfaceBg: NSColor
    public let cardBg: NSColor
    public let cardHoverBg: NSColor
    public let elevatedBg: NSColor
    public let inputBg: NSColor
    public let editorBg: NSColor
    public let primaryText: NSColor
    public let secondaryText: NSColor
    public let mutedText: NSColor
    public let guideText: NSColor
    public let borderColor: NSColor
    public let subtleHover: NSColor
    public let barTrack: NSColor
    public let pillPrimaryBg: NSColor
    public let pillPrimaryText: NSColor
    public let pillSecondaryBg: NSColor
    public let pillSecondaryText: NSColor
    public let accent: NSColor
    public let success: NSColor
    public let critical: NSColor

    public static var current: StudioSheetPalette { .forTheme(AppThemeMode.current) }
    public static let day = StudioSheetPalette.forTheme(.day)
    public static let night = StudioSheetPalette.forTheme(.night)
    public static let dark = StudioSheetPalette.night
    public static let light = StudioSheetPalette.day

    public static func forTheme(_ mode: AppThemeMode) -> StudioSheetPalette {
        switch mode {
        case .day:
            // Day — Warm Milk & Deep Ink (Editorial Monochrome, zero harsh #FFFFFF glare)
            return StudioSheetPalette(
                mode: .day,
                windowBg: NSColor(rgb: 0xF2EFE9),          // Linen Milk
                surfaceBg: NSColor(rgb: 0xEAE6DE),         // Soft Cream (sidebar / topBar)
                cardBg: NSColor(rgb: 0xFAF8F4),            // Warm Ivory (cards / inputs)
                cardHoverBg: NSColor(rgb: 0xF4F0E8),       // Soft Ivory Hover
                elevatedBg: NSColor(rgb: 0xFAF8F4),        // Warm Ivory
                inputBg: NSColor(rgb: 0xFAF8F4),           // Warm Ivory
                editorBg: StudioBrand.paperWhite,          // #FAF8F4
                primaryText: NSColor(rgb: 0x181715),       // Deep Ink
                secondaryText: NSColor(rgb: 0x6B665E),     // Warm Graphite
                mutedText: NSColor(rgb: 0x6B665E),         // Warm Graphite (WCAG AA on surface & card)
                guideText: NSColor(rgb: 0x7A756C),         // Subtle Placeholder
                borderColor: NSColor(rgb: 0xDCD6CC),       // Warm Stone Hairline
                subtleHover: NSColor(rgb: 0x181715).withAlphaComponent(0.06),
                barTrack: NSColor(rgb: 0x181715).withAlphaComponent(0.10),
                pillPrimaryBg: NSColor(rgb: 0x181715),     // Deep Ink Pill
                pillPrimaryText: NSColor(rgb: 0xFAF8F4),   // Warm Ivory Ink
                pillSecondaryBg: NSColor(rgb: 0xE6E1D8),   // Soft Linen Pill
                pillSecondaryText: NSColor(rgb: 0x181715), // Deep Ink
                accent: NSColor(rgb: 0xC96A1B),            // Subtle Burnt Amber
                success: NSColor(rgb: 0x1F7A3E),           // Editorial Forest Green
                critical: NSColor(rgb: 0xC91858)           // Editorial Crimson
            )
        case .night:
            // Night — Warm Obsidian & Milk Ink
            return StudioSheetPalette(
                mode: .night,
                windowBg: NSColor(rgb: 0x141413),          // Warm Obsidian Desk
                surfaceBg: NSColor(rgb: 0x1C1C1A),         // Obsidian Surface (sidebar / topBar)
                cardBg: NSColor(rgb: 0x242422),            // Elevated Charcoal Card / Input
                cardHoverBg: NSColor(rgb: 0x2C2C29),       // Charcoal Hover
                elevatedBg: NSColor(rgb: 0x242422),        // Elevated Charcoal
                inputBg: NSColor(rgb: 0x242422),           // Input Charcoal
                editorBg: StudioBrand.paperDark,           // #1B1B19
                primaryText: NSColor(rgb: 0xF2EFE9),       // Warm Milk Ink
                secondaryText: NSColor(rgb: 0x9A958C),     // Warm Ash
                mutedText: NSColor(rgb: 0x9A958C),         // Warm Ash (WCAG AA on surface & card)
                guideText: NSColor(rgb: 0x7D786F),         // Subtle Placeholder
                borderColor: NSColor(rgb: 0x2E2E2B),       // Warm Obsidian Hairline
                subtleHover: NSColor(rgb: 0xF2EFE9).withAlphaComponent(0.08),
                barTrack: NSColor(rgb: 0xF2EFE9).withAlphaComponent(0.10),
                pillPrimaryBg: NSColor(rgb: 0xF2EFE9),     // Warm Milk Pill
                pillPrimaryText: NSColor(rgb: 0x141413),   // Obsidian Ink
                pillSecondaryBg: NSColor(rgb: 0x262624),   // Matte Charcoal Pill
                pillSecondaryText: NSColor(rgb: 0xF2EFE9), // Warm Milk Ink
                accent: NSColor(rgb: 0xEA7600),            // Warm Amber
                success: NSColor(rgb: 0x3DBB68),           // Crisp Studio Green
                critical: NSColor(rgb: 0xFF4D8D)           // Crisp Warning Rose
            )
        }
    }

    /// Paper-matched surface palette for independent paper cards (e.g. AV Script Table paper card).
    public static func forPaper(warm: Bool) -> StudioSheetPalette {
        .forTheme(warm ? .day : .night)
    }
}

/// Reusable, optically balanced pill button aligned with the 1564 Studio Design System.
/// Provides consistent horizontal padding (14pt), icon-to-label gap (8pt), optional muted
/// right-aligned shortcut badge (e.g. "⌘O"), crisp 1px hairlines, hover/press states,
/// full-bounds hit testing, and `.pointingHand` cursor.
@MainActor
final class StudioPillButton: NSControl {
    enum Style {
        case neutral
        case accent
        case primary
        case subtle
        case green
    }

    var onClick: (() -> Void)?

    var style: Style {
        didSet { updateStyle() }
    }

    var palette: StudioSheetPalette {
        didSet { updateStyle() }
    }

    var title: String {
        didSet {
            titleLabel.stringValue = title
            setAccessibilityLabel(title)
            invalidateIntrinsicContentSize()
        }
    }

    var shortcut: String? {
        didSet {
            let clean = shortcut?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            shortcutLabel.stringValue = clean
            shortcutLabel.isHidden = clean.isEmpty
            invalidateIntrinsicContentSize()
        }
    }

    override var isEnabled: Bool {
        didSet {
            alphaValue = isEnabled ? 1.0 : 0.42
            if !isEnabled {
                hovered = false
                pressed = false
                keyboardFocused = false
                if window?.firstResponder === self {
                    window?.makeFirstResponder(nil)
                }
            }
            window?.invalidateCursorRects(for: self)
            updateStyle()
        }
    }

    override var acceptsFirstResponder: Bool { isEnabled }

    private var hovered = false
    private var pressed = false
    private var keyboardFocused = false
    private var tracking: NSTrackingArea?
    private let contentStack = NSStackView()
    private let iconView = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let spacerView = NSView()
    private let shortcutLabel = NSTextField(labelWithString: "")
    private let buttonHeight: CGFloat
    private let horizontalPadding: CGFloat
    private let hasIcon: Bool
    private let expandsContent: Bool

    init(
        title: String,
        symbolName: String? = nil,
        shortcut: String? = nil,
        style: Style = .neutral,
        palette: StudioSheetPalette = .current,
        height: CGFloat = StudioBrand.buttonHeight,
        horizontalPadding: CGFloat = StudioBrand.buttonHorizontalPadding,
        iconGap: CGFloat = StudioBrand.buttonIconGap,
        cornerRadius: CGFloat = StudioBrand.radiusControl,
        fontSize: CGFloat = 12.5,
        symbolPointSize: CGFloat = 12.5,
        expandsContent: Bool = false,
        centered: Bool = false
    ) {
        self.title = title
        self.shortcut = shortcut
        self.style = style
        self.palette = palette
        self.buttonHeight = height
        self.horizontalPadding = horizontalPadding
        self.hasIcon = symbolName != nil
        self.expandsContent = expandsContent
        super.init(frame: .zero)

        wantsLayer = true
        focusRingType = .none
        layer?.cornerRadius = cornerRadius
        layer?.borderWidth = 1
        translatesAutoresizingMaskIntoConstraints = false

        contentStack.orientation = .horizontal
        contentStack.alignment = .centerY
        contentStack.spacing = iconGap
        contentStack.translatesAutoresizingMaskIntoConstraints = false

        if let symbolName {
            let config = NSImage.SymbolConfiguration(pointSize: symbolPointSize, weight: .medium)
            iconView.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: title)?
                .withSymbolConfiguration(config)
            iconView.imageScaling = .scaleProportionallyDown
            iconView.setContentHuggingPriority(.required, for: .horizontal)
            iconView.setContentCompressionResistancePriority(.required, for: .horizontal)
            iconView.translatesAutoresizingMaskIntoConstraints = false
            contentStack.addArrangedSubview(iconView)
        }

        titleLabel.stringValue = title
        titleLabel.font = .systemFont(ofSize: fontSize, weight: style == .primary ? .semibold : .medium)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.isEditable = false
        titleLabel.isSelectable = false
        titleLabel.allowsEditingTextAttributes = false
        titleLabel.refusesFirstResponder = true
        titleLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        titleLabel.setContentHuggingPriority(expandsContent ? .defaultLow : .required, for: .horizontal)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        contentStack.addArrangedSubview(titleLabel)

        let cleanShortcut = shortcut?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if expandsContent {
            spacerView.translatesAutoresizingMaskIntoConstraints = false
            spacerView.setContentHuggingPriority(.defaultLow, for: .horizontal)
            spacerView.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            contentStack.addArrangedSubview(spacerView)
        } else if !cleanShortcut.isEmpty {
            spacerView.translatesAutoresizingMaskIntoConstraints = false
            spacerView.setContentHuggingPriority(.required, for: .horizontal)
            spacerView.setContentCompressionResistancePriority(.required, for: .horizontal)
            spacerView.widthAnchor.constraint(equalToConstant: 4).isActive = true
            contentStack.addArrangedSubview(spacerView)
        }

        shortcutLabel.stringValue = cleanShortcut
        shortcutLabel.font = .monospacedSystemFont(ofSize: 11, weight: .medium)
        shortcutLabel.isEditable = false
        shortcutLabel.isSelectable = false
        shortcutLabel.allowsEditingTextAttributes = false
        shortcutLabel.refusesFirstResponder = true
        shortcutLabel.isHidden = cleanShortcut.isEmpty
        shortcutLabel.setContentHuggingPriority(.required, for: .horizontal)
        shortcutLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        shortcutLabel.translatesAutoresizingMaskIntoConstraints = false
        if !cleanShortcut.isEmpty {
            contentStack.addArrangedSubview(shortcutLabel)
        }

        addSubview(contentStack)

        var constraints: [NSLayoutConstraint] = [
            heightAnchor.constraint(equalToConstant: height),
            contentStack.centerYAnchor.constraint(equalTo: centerYAnchor)
        ]

        if centered && !expandsContent && cleanShortcut.isEmpty {
            constraints.append(contentsOf: [
                contentStack.centerXAnchor.constraint(equalTo: centerXAnchor),
                contentStack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: horizontalPadding),
                contentStack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -horizontalPadding)
            ])
        } else {
            constraints.append(contentsOf: [
                contentStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: horizontalPadding),
                contentStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -horizontalPadding)
            ])
        }

        NSLayoutConstraint.activate(constraints)

        setAccessibilityRole(.button)
        setAccessibilityLabel(title)
        updateStyle()
    }

    required init?(coder: NSCoder) { fatalError() }

    override func isAccessibilityElement() -> Bool { true }

    override func becomeFirstResponder() -> Bool {
        guard isEnabled, super.becomeFirstResponder() else { return false }
        keyboardFocused = true
        updateStyle()
        return true
    }

    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        if ok {
            keyboardFocused = false
            updateStyle()
        }
        return ok
    }

    override func keyDown(with event: NSEvent) {
        let mods = event.modifierFlags.intersection([.command, .option, .control])
        if mods.isEmpty && (event.keyCode == 49 || event.keyCode == 36 || event.keyCode == 76) {
            performClick(self)
            return
        }
        super.keyDown(with: event)
    }

    override func performClick(_ sender: Any?) {
        guard isEnabled else { return }
        onClick?()
    }

    override func accessibilityPerformPress() -> Bool {
        guard isEnabled else { return false }
        performClick(self)
        return true
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, alphaValue > 0.01 else { return nil }
        if superview != nil {
            let local = convert(point, from: superview)
            return bounds.contains(local) ? self : nil
        }
        return frame.contains(point) ? self : nil
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        if isEnabled {
            addCursorRect(bounds, cursor: .pointingHand)
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        guard isEnabled else { return }
        hovered = true
        updateStyle()
    }

    override func mouseExited(with event: NSEvent) {
        hovered = false
        pressed = false
        updateStyle()
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        pressed = true
        updateStyle()
    }

    override func mouseUp(with event: NSEvent) {
        guard isEnabled else {
            pressed = false
            return
        }
        let wasPressed = pressed
        pressed = false
        let inside = bounds.contains(convert(event.locationInWindow, from: nil))
        hovered = inside
        updateStyle()
        if wasPressed && inside {
            onClick?()
        }
    }

    func triggerClick() {
        performClick(nil)
    }

    private func applyKeyboardFocusIndicator(isPrimary: Bool) {
        if keyboardFocused && isEnabled {
            layer?.borderWidth = 1.5
            layer?.borderColor = palette.accent.cgColor
            layer?.shadowColor = palette.accent.cgColor
            layer?.shadowOpacity = isPrimary ? 0.55 : 0.28
            layer?.shadowRadius = isPrimary ? 3.5 : 2.5
            layer?.shadowOffset = .zero
        } else {
            layer?.borderWidth = 1
            layer?.shadowOpacity = 0
        }
    }

    private func updateStyle() {
        switch style {
        case .neutral:
            let bg: NSColor
            let border: NSColor
            if palette.isLight {
                bg = pressed ? NSColor(rgb: 0xD5CFC4)
                    : hovered ? NSColor(rgb: 0xDDD7CC)
                    : palette.pillSecondaryBg
                border = hovered ? NSColor(rgb: 0x181715).withAlphaComponent(0.22) : palette.borderColor
            } else {
                bg = pressed ? NSColor(rgb: 0x353532)
                    : hovered ? NSColor(rgb: 0x2F2F2C)
                    : palette.pillSecondaryBg
                border = hovered ? NSColor(rgb: 0xF2EFE9).withAlphaComponent(0.20) : palette.borderColor
            }
            layer?.backgroundColor = bg.cgColor
            layer?.borderColor = border.cgColor
            titleLabel.textColor = palette.pillSecondaryText
            if hasIcon { iconView.contentTintColor = hovered ? palette.pillSecondaryText : palette.secondaryText }
            shortcutLabel.textColor = palette.mutedText
            applyKeyboardFocusIndicator(isPrimary: false)

        case .subtle:
            let bg: NSColor
            let border: NSColor
            if palette.isLight {
                bg = pressed ? NSColor(rgb: 0x181715).withAlphaComponent(0.10)
                    : hovered ? NSColor(rgb: 0x181715).withAlphaComponent(0.06)
                    : NSColor(rgb: 0x181715).withAlphaComponent(0.03)
                border = hovered ? NSColor(rgb: 0x181715).withAlphaComponent(0.18) : palette.borderColor
            } else {
                bg = pressed ? NSColor(rgb: 0xF2EFE9).withAlphaComponent(0.12)
                    : hovered ? NSColor(rgb: 0xF2EFE9).withAlphaComponent(0.09)
                    : NSColor(rgb: 0xF2EFE9).withAlphaComponent(0.045)
                border = hovered ? NSColor(rgb: 0xF2EFE9).withAlphaComponent(0.18) : palette.borderColor
            }
            layer?.backgroundColor = bg.cgColor
            layer?.borderColor = border.cgColor
            titleLabel.textColor = palette.primaryText
            if hasIcon { iconView.contentTintColor = hovered ? palette.primaryText : palette.secondaryText }
            shortcutLabel.textColor = palette.mutedText
            applyKeyboardFocusIndicator(isPrimary: false)

        case .accent:
            let accent = palette.accent
            let bg = pressed ? accent.withAlphaComponent(0.24)
                : hovered ? accent.withAlphaComponent(0.18)
                : accent.withAlphaComponent(palette.isLight ? 0.11 : 0.13)
            let border = pressed ? accent.withAlphaComponent(0.58)
                : hovered ? accent.withAlphaComponent(0.48)
                : accent.withAlphaComponent(0.34)
            layer?.backgroundColor = bg.cgColor
            layer?.borderColor = border.cgColor
            titleLabel.textColor = accent
            if hasIcon { iconView.contentTintColor = accent }
            shortcutLabel.textColor = accent.withAlphaComponent(0.80)
            applyKeyboardFocusIndicator(isPrimary: false)

        case .primary:
            let bg: NSColor
            let border: NSColor
            if palette.isLight {
                bg = pressed ? NSColor(rgb: 0x0C0B0A)
                    : hovered ? NSColor(rgb: 0x2A2825)
                    : palette.pillPrimaryBg
                border = NSColor(rgb: 0x181715).withAlphaComponent(0.18)
            } else {
                bg = pressed ? NSColor(rgb: 0xDAD6CE)
                    : hovered ? NSColor(rgb: 0xFAF8F4)
                    : palette.pillPrimaryBg
                border = NSColor(rgb: 0xF2EFE9).withAlphaComponent(0.16)
            }
            layer?.backgroundColor = bg.cgColor
            layer?.borderColor = border.cgColor
            titleLabel.textColor = palette.pillPrimaryText
            if hasIcon { iconView.contentTintColor = palette.pillPrimaryText }
            shortcutLabel.textColor = palette.pillPrimaryText.withAlphaComponent(0.75)
            applyKeyboardFocusIndicator(isPrimary: true)

        case .green:
            let green = palette.success
            let bg = pressed ? green.withAlphaComponent(0.24)
                : hovered ? green.withAlphaComponent(0.18)
                : green.withAlphaComponent(palette.isLight ? 0.11 : 0.14)
            let border = pressed ? green.withAlphaComponent(0.58)
                : hovered ? green.withAlphaComponent(0.46)
                : green.withAlphaComponent(0.34)
            layer?.backgroundColor = bg.cgColor
            layer?.borderColor = border.cgColor
            titleLabel.textColor = green
            if hasIcon { iconView.contentTintColor = green }
            shortcutLabel.textColor = green.withAlphaComponent(0.78)
            applyKeyboardFocusIndicator(isPrimary: false)
        }
    }
}

/// Vertically centered, horizontally padded NSTextFieldCell for clean focus-ring-free inputs.
final class StudioTextFieldCell: NSTextFieldCell {
    var horizontalInset: CGFloat = 9

    private func paddedRect(for rect: NSRect) -> NSRect {
        let inset = rect.insetBy(dx: horizontalInset, dy: 0)
        let textHeight = cellSize(forBounds: NSRect(x: 0, y: 0, width: inset.width, height: CGFloat.greatestFiniteMagnitude)).height
        let dy = max(0, ((inset.height - textHeight) / 2.0).rounded(.down))
        return NSRect(x: inset.origin.x, y: inset.origin.y + dy, width: inset.width, height: max(1, inset.height - dy))
    }

    override func drawingRect(forBounds rect: NSRect) -> NSRect {
        paddedRect(for: super.drawingRect(forBounds: rect))
    }

    override func edit(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText, delegate: Any?, event: NSEvent?) {
        super.edit(withFrame: paddedRect(for: rect), in: controlView, editor: textObj, delegate: delegate, event: event)
    }

    override func select(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText, delegate: Any?, start selStart: Int, length selLength: Int) {
        super.select(withFrame: paddedRect(for: rect), in: controlView, editor: textObj, delegate: delegate, start: selStart, length: selLength)
    }
}

/// Editorial text input with crisp 1px hairline border, zero system blue focus ring,
/// and subtle warm amber focus border.
@MainActor
final class StudioTextField: NSTextField {
    var palette: StudioSheetPalette = .current {
        didSet { updateBorderAndColors(focused: isFocused) }
    }

    private var isFocused = false

    init(
        palette: StudioSheetPalette = .current,
        fontSize: CGFloat = 12.5,
        horizontalInset: CGFloat = 9,
        monospaced: Bool = false,
        alignment: NSTextAlignment = .left
    ) {
        self.palette = palette
        super.init(frame: .zero)
        let customCell = StudioTextFieldCell(textCell: "")
        customCell.horizontalInset = horizontalInset
        customCell.isEditable = true
        customCell.isSelectable = true
        customCell.isScrollable = true
        customCell.wraps = false
        customCell.usesSingleLineMode = true
        customCell.lineBreakMode = .byTruncatingTail
        customCell.alignment = alignment
        self.cell = customCell

        font = monospaced
            ? .monospacedSystemFont(ofSize: fontSize, weight: .regular)
            : .systemFont(ofSize: fontSize, weight: .regular)
        isBezeled = false
        drawsBackground = false
        focusRingType = .none
        wantsLayer = true
        layer?.cornerRadius = StudioBrand.radiusCompact
        layer?.borderWidth = 1
        translatesAutoresizingMaskIntoConstraints = false
        updateBorderAndColors(focused: false)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        if ok {
            isFocused = true
            updateBorderAndColors(focused: true)
            if let tv = currentEditor() as? NSTextView {
                tv.insertionPointColor = palette.accent
            }
        }
        return ok
    }

    override func textDidEndEditing(_ notification: Notification) {
        super.textDidEndEditing(notification)
        isFocused = false
        updateBorderAndColors(focused: false)
    }

    private func updateBorderAndColors(focused: Bool) {
        textColor = palette.primaryText
        layer?.backgroundColor = palette.inputBg.cgColor
        layer?.borderColor = (focused ? palette.accent.withAlphaComponent(0.75) : palette.borderColor).cgColor
        if let tv = currentEditor() as? NSTextView {
            tv.insertionPointColor = palette.accent
            tv.textColor = palette.primaryText
        }
    }
}

/// Subtle borderless SF Symbol icon button with adaptive hover background pill and `.pointingHand` cursor.
@MainActor
final class StudioHoverIconButton: NSButton {
    var isActive = false {
        didSet {
            if isActive != oldValue { updateAppearance() }
        }
    }

    var palette: StudioSheetPalette {
        didSet { updateAppearance() }
    }

    private var hovered = false
    private var keyboardFocused = false
    private var tracking: NSTrackingArea?

    init(
        symbolName: String,
        pointSize: CGFloat = 12,
        weight: NSFont.Weight = .medium,
        palette: StudioSheetPalette = .current,
        cornerRadius: CGFloat = 5,
        target: AnyObject? = nil,
        action: Selector? = nil
    ) {
        self.palette = palette
        super.init(frame: .zero)
        self.target = target
        self.action = action
        title = ""
        isBordered = false
        bezelStyle = .regularSquare
        imagePosition = .imageOnly
        focusRingType = .none
        setButtonType(.momentaryChange)
        let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
        image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?.withSymbolConfiguration(config)
        wantsLayer = true
        layer?.cornerRadius = cornerRadius
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.clear.cgColor
        translatesAutoresizingMaskIntoConstraints = false
        updateAppearance()
    }

    required init?(coder: NSCoder) { fatalError() }

    func refreshTheme(_ nextPalette: StudioSheetPalette = .current) {
        self.palette = nextPalette
    }

    override func becomeFirstResponder() -> Bool {
        guard isEnabled, super.becomeFirstResponder() else { return false }
        keyboardFocused = true
        updateAppearance()
        return true
    }

    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        if ok {
            keyboardFocused = false
            updateAppearance()
        }
        return ok
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        if isEnabled {
            addCursorRect(bounds, cursor: .pointingHand)
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        guard isEnabled else { return }
        hovered = true
        updateAppearance()
    }

    override func mouseExited(with event: NSEvent) {
        hovered = false
        updateAppearance()
    }

    private func updateAppearance() {
        let highlighted = hovered || isActive || keyboardFocused
        contentTintColor = highlighted ? palette.primaryText : palette.secondaryText
        if hovered {
            layer?.backgroundColor = palette.subtleHover.cgColor
        } else if isActive {
            layer?.backgroundColor = palette.subtleHover.withAlphaComponent(palette.isLight ? 0.045 : 0.06).cgColor
        } else {
            layer?.backgroundColor = NSColor.clear.cgColor
        }
        layer?.borderColor = (keyboardFocused && isEnabled ? palette.accent : NSColor.clear).cgColor
    }
}
