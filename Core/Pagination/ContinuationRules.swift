import Foundation

enum ContinuationRules {
    static let more = "(MORE)"
    static let continued = "(CONT'D)"

    static func splitCount(_ block: MeasuredBlock, from start: Int, capacity: Int) -> Int {
        guard capacity > 0 else { return 0 }
        let end = min(start + capacity, block.lineFragments.count)
        if block.splitPolicy == .sentence,
           let boundary = (start..<end).last(where: { block.lineFragments[$0].endsSentence }) {
            return boundary - start + 1
        }
        return end - start
    }

    static func cue(_ text: String) -> String {
        let speaker = text.prefix { $0 != "(" }.trimmingCharacters(in: .whitespaces)
        return speaker.isEmpty ? continued : speaker + " " + continued
    }
}
