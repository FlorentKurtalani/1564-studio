import AppKit

/// UTF-16 offsets use the same coordinate system as NSTextInputClient.
struct ParagraphLocation {
    var episode: Int
    var act: Int
    var scene: Int
    var index: Int
    var start: Int
    var length: Int
    var end: Int { start + length }
}

struct TextStorageProjection {
    private(set) var rows: [ParagraphLocation] = []

    init(_ document: StudioDocument, episode active: Int = 0) {
        var start = 0
        for (e, episode) in document.episodes.enumerated() where e == active {
            for (a, act) in episode.acts.enumerated() {
                for (s, scene) in act.scenes.enumerated() {
                    for (i, element) in scene.elements.enumerated() {
                        let length = element.text.utf16.count
                        rows.append(.init(episode: e, act: a, scene: s, index: i, start: start, length: length))
                        start += length + 1
                    }
                }
            }
        }
    }

    func row(at offset: Int) -> Int {
        var low = 0
        var high = rows.count
        while low < high {
            let mid = (low + high) / 2
            if rows[mid].end < offset { low = mid + 1 } else { high = mid }
        }
        return min(low, rows.count - 1)
    }

    mutating func replace(_ range: ClosedRange<Int>, lengths: [Int]) {
        let first = rows[range.lowerBound]
        let last = rows[range.upperBound]
        var start = first.start
        let replacement = lengths.enumerated().map { i, length in
            var row = first
            row.index += i
            row.length = length
            row.start = start
            start += length + 1
            return row
        }
        let shift = start - last.end - 1
        let sameScene = (first.episode, first.act, first.scene) == (last.episode, last.act, last.scene)
        rows.replaceSubrange(range, with: replacement)
        for i in (range.lowerBound + lengths.count)..<rows.count {
            rows[i].start += shift
            if (rows[i].episode, rows[i].act, rows[i].scene) == (last.episode, last.act, last.scene) {
                rows[i].index += sameScene ? lengths.count - range.count : -(last.index + 1)
            }
        }
    }
}

extension StudioDocument {
    subscript(_ row: ParagraphLocation) -> ScriptElement {
        episodes[row.episode].acts[row.act].scenes[row.scene].elements[row.index]
    }

    @discardableResult
    mutating func replace(_ rows: ArraySlice<ParagraphLocation>, with elements: [ScriptElement]) -> Bool {
        guard let first = rows.first else { return false }
        let episodeIndex = first.episode
        var pruned = false
        // Work backwards so removals cannot invalidate subsequent scene-local indices.
        var end = rows.endIndex
        while end > rows.startIndex {
            let last = rows[end - 1]
            var begin = end - 1
            while begin > rows.startIndex {
                let previous = rows[begin - 1]
                guard (previous.episode, previous.act, previous.scene) == (last.episode, last.act, last.scene) else { break }
                begin -= 1
            }
            episodes[last.episode].acts[last.act].scenes[last.scene].elements.replaceSubrange(
                rows[begin].index...last.index, with: begin == rows.startIndex ? elements : [])
            end = begin
        }
        // Prune empty scenes and acts while guaranteeing at least one act and one non-empty scene.
        for a in episodes[episodeIndex].acts.indices.reversed() {
            let beforeCount = episodes[episodeIndex].acts[a].scenes.count
            episodes[episodeIndex].acts[a].scenes.removeAll { $0.elements.isEmpty }
            if episodes[episodeIndex].acts[a].scenes.count != beforeCount { pruned = true }
            if episodes[episodeIndex].acts[a].scenes.isEmpty {
                episodes[episodeIndex].acts.remove(at: a)
                pruned = true
            }
        }
        if episodes[episodeIndex].acts.isEmpty {
            let fallback = elements.isEmpty ? [ScriptElement()] : elements
            episodes[episodeIndex].acts = [Act(scenes: [Scene(elements: fallback)])]
            pruned = true
        }
        return pruned
    }
}
