import AppKit
import CoreText
import Foundation

public extension ResolvedTypographyStyle {
    var ctFont: CTFont {
        TypographyFontCatalog.resolveCTFont(
            family: fontFamily,
            size: fontSize,
            bold: isBold,
            italic: isItalic
        )
    }

    var nsFont: NSFont {
        ctFont as NSFont
    }
}

public extension TypographyFontCatalog {
    static func resolveCTFont(family: String, size: CGFloat, bold: Bool, italic: Bool) -> CTFont {
        let clampedSize = TypographyProfile.clampSize(size)
        let resolvedName = resolvedFamilyName(for: family)

        // Exact fast-path matching ElementMetrics.font for default A4 Courier Prime / Courier 12pt regular.
        if !bold && !italic && abs(clampedSize - 12) < 0.001 && resolvedName == defaultFontFamily {
            return ElementMetrics.font
        }

        var base: CTFont
        if resolvedName == "SF Pro" {
            let weight: NSFont.Weight = bold ? .bold : .regular
            base = NSFont.systemFont(ofSize: clampedSize, weight: weight) as CTFont
        } else if resolvedName == "SF Mono" {
            let weight: NSFont.Weight = bold ? .bold : .regular
            base = NSFont.monospacedSystemFont(ofSize: clampedSize, weight: weight) as CTFont
        } else {
            let attrs: [CFString: Any] = [kCTFontFamilyNameAttribute: resolvedName]
            let desc = CTFontDescriptorCreateWithAttributes(attrs as CFDictionary)
            base = CTFontCreateWithFontDescriptor(desc, clampedSize, nil)
        }

        var desiredTraits: CTFontSymbolicTraits = []
        if bold && resolvedName != "SF Pro" && resolvedName != "SF Mono" {
            desiredTraits.insert(.boldTrait)
        }
        if italic {
            desiredTraits.insert(.italicTrait)
        }

        if !desiredTraits.isEmpty {
            if let styled = CTFontCreateCopyWithSymbolicTraits(base, clampedSize, nil, desiredTraits, desiredTraits) {
                return styled
            }
            // Fallback: try applying bold first, then italic (or synthetic oblique matrix if no italic face exists).
            var working = base
            if desiredTraits.contains(.boldTrait),
               let boldFont = CTFontCreateCopyWithSymbolicTraits(working, clampedSize, nil, .boldTrait, .boldTrait) {
                working = boldFont
            }
            if desiredTraits.contains(.italicTrait) {
                if let italicFont = CTFontCreateCopyWithSymbolicTraits(working, clampedSize, nil, .italicTrait, .italicTrait) {
                    working = italicFont
                } else {
                    var oblique = CGAffineTransform(a: 1, b: 0, c: 0.21, d: 1, tx: 0, ty: 0)
                    working = CTFontCreateCopyWithAttributes(working, clampedSize, &oblique, nil)
                }
            }
            return working
        }

        return base
    }
}
