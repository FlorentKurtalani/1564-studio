import CoreGraphics

enum A4Geometry {
    static let width: CGFloat = 595.276
    static let height: CGFloat = 841.890
    static let top: CGFloat = 72
    static let bottom: CGFloat = 72
    static let left: CGFloat = 108
    static let right: CGFloat = 523.276
    static let containerInset: CGFloat = 72
    static let bodyHeight = height - top - bottom
    static let mediaBox = CGRect(x: 0, y: 0, width: width, height: height)

    static func pageNumber(_ number: Int) -> String? { number > 1 ? "\(number)." : nil }
}
