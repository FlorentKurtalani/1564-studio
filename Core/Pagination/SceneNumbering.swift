import Foundation

public struct SceneNumberingConfig: Equatable, Codable, Sendable {
    public enum Mode: String, CaseIterable, Codable, Equatable, Sendable {
        case off
        case left
        case both
    }

    public var mode: Mode
    public var startNumber: Int

    public static let `default` = SceneNumberingConfig(mode: .off, startNumber: 1)

    public init(mode: Mode = .off, startNumber: Int = 1) {
        self.mode = mode
        self.startNumber = Self.clampStartNumber(startNumber)
    }

    public static func clampStartNumber(_ value: Int) -> Int {
        Swift.max(1, Swift.min(9999, value))
    }

    func toJSONValue() -> JSONValue {
        .object([
            "mode": .string(mode.rawValue),
            "startNumber": .number(Decimal(startNumber))
        ])
    }

    init(jsonValue: JSONValue?) {
        guard case .object(let dict) = jsonValue else {
            self = .default
            return
        }
        let parsedMode: Mode
        if case .string(let raw) = dict["mode"], let m = Mode(rawValue: raw) {
            parsedMode = m
        } else {
            parsedMode = .off
        }
        let parsedStart: Int
        if case .number(let num) = dict["startNumber"] {
            parsedStart = Self.clampStartNumber(NSDecimalNumber(decimal: num).intValue)
        } else {
            parsedStart = 1
        }
        self.init(mode: parsedMode, startNumber: parsedStart)
    }
}

enum SceneNumbering {
    /// Resolves non-destructive scene number strings keyed by each `.sceneHeading` element's UUID.
    /// When `config.mode == .off`, returns an empty dictionary.
    static func resolveNumbers(in episode: Episode, config: SceneNumberingConfig) -> [UUID: String] {
        guard config.mode != .off else { return [:] }
        var map: [UUID: String] = [:]
        var nextNumber = SceneNumberingConfig.clampStartNumber(config.startNumber)

        for act in episode.acts {
            for scene in act.scenes {
                var usedSceneExplicit = false
                for element in scene.elements where element.type == .sceneHeading {
                    let trimmedHeading = element.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmedHeading.isEmpty else { continue }
                    if !usedSceneExplicit,
                       let explicit = scene.number?.trimmingCharacters(in: .whitespacesAndNewlines),
                       !explicit.isEmpty {
                        map[element.id] = explicit
                        usedSceneExplicit = true
                        if let numeric = Int(explicit) {
                            nextNumber = max(nextNumber, numeric + 1)
                        }
                    } else {
                        map[element.id] = "\(nextNumber)"
                        nextNumber += 1
                    }
                }
            }
        }
        return map
    }

    /// Resolves scene numbers for FDX export:
    /// - When `config.mode != .off`, emits resolved numbers for every non-empty scene heading.
    /// - When `config.mode == .off`, preserves explicit `scene.number` values already stored on scenes.
    static func resolveNumbersForFDX(in episode: Episode, config: SceneNumberingConfig) -> [UUID: String] {
        if config.mode != .off {
            return resolveNumbers(in: episode, config: config)
        }
        var map: [UUID: String] = [:]
        for act in episode.acts {
            for scene in act.scenes {
                guard let explicit = scene.number?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !explicit.isEmpty else { continue }
                if let firstHeading = scene.elements.first(where: { $0.type == .sceneHeading }) {
                    map[firstHeading.id] = explicit
                }
            }
        }
        return map
    }
}

extension StudioDocument {
    static let sceneNumbersCustomDataKey = "sceneNumbers"

    var sceneNumbering: SceneNumberingConfig {
        get {
            SceneNumberingConfig(jsonValue: customData[Self.sceneNumbersCustomDataKey])
        }
        set {
            let normalized = SceneNumberingConfig(mode: newValue.mode, startNumber: newValue.startNumber)
            if normalized == .default {
                customData.removeValue(forKey: Self.sceneNumbersCustomDataKey)
            } else {
                customData[Self.sceneNumbersCustomDataKey] = normalized.toJSONValue()
            }
        }
    }
}
