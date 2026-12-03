import Foundation
import UniformTypeIdentifiers

struct InterchangeReport: Equatable {
    var retainedFeatures: Set<String> = []
    var unsupportedFeatures: Set<String> = []
    var warnings: [String] = []

    var noticeCount: Int {
        warnings.count + unsupportedFeatures.count
    }

    var hasNotices: Bool {
        noticeCount > 0
    }

    var summaryLines: [String] {
        var lines = warnings
        for feature in unsupportedFeatures.sorted() {
            lines.append(feature)
        }
        return lines
    }
}

extension TextRun {
    var isBold: Bool {
        get { attributes["bold"] == .bool(true) }
        set {
            if newValue { attributes["bold"] = .bool(true) }
            else { attributes.removeValue(forKey: "bold") }
        }
    }

    var isItalic: Bool {
        get { attributes["italic"] == .bool(true) }
        set {
            if newValue { attributes["italic"] = .bool(true) }
            else { attributes.removeValue(forKey: "italic") }
        }
    }

    var isUnderline: Bool {
        get { attributes["underline"] == .bool(true) }
        set {
            if newValue { attributes["underline"] = .bool(true) }
            else { attributes.removeValue(forKey: "underline") }
        }
    }
}

extension UTType {
    static let fdx: UTType = UTType(filenameExtension: "fdx", conformingTo: .xml) ?? .xml
    static let fountain: UTType = UTType(filenameExtension: "fountain", conformingTo: .plainText) ?? .plainText
}
