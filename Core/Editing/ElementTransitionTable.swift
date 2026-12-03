import Foundation

enum ElementTransitionTable {
    static let shortcuts: [String: ElementType] = [
        "1": .sceneHeading, "2": .action, "3": .character,
        "4": .parenthetical, "5": .dialogue, "6": .transition
    ]
    static let afterReturn: [ElementType: ElementType] = [
        .sceneHeading: .action, .action: .action, .character: .dialogue,
        .parenthetical: .dialogue, .dialogue: .action, .transition: .sceneHeading
    ]
    static func afterReturn(for type: ElementType, layoutMode: LayoutMode = .screenplayA4) -> ElementType {
        if layoutMode.isLiterary {
            return .action
        }
        return afterReturn[type] ?? .action
    }
    static func tab(_ element: ScriptElement, layoutMode: LayoutMode = .screenplayA4) -> ElementType? {
        if layoutMode.isLiterary { return nil }
        switch element.type {
        case .action where element.text.isEmpty: return .character
        case .character where element.text.isEmpty: return .transition
        case .dialogue: return .parenthetical
        case .parenthetical: return .dialogue
        default: return nil
        }
    }
}
