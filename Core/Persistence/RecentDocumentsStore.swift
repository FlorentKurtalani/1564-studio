import Foundation
import UniformTypeIdentifiers

public extension Notification.Name {
    static let studioRecentDocumentsDidChange = Notification.Name("studio.1564.recentDocumentsDidChange")
}

public extension UTType {
    static let studio1564: UTType = UTType("studio.1564.document")
        ?? UTType(filenameExtension: "1564", conformingTo: .data)
        ?? .data
}

public final class RecentDocumentsStore {
    public static let maxItems = 10
    private static let recentKey = "studio.1564.recentFiles"
    private static let lastActiveKey = "studio.1564.lastActiveFile"

    private let defaults: UserDefaults
    private let postNotifications: Bool

    public init(defaults: UserDefaults = .standard, postNotifications: Bool = true) {
        self.defaults = defaults
        self.postNotifications = postNotifications
    }

    public func recentURLs() -> [URL] {
        let paths = defaults.stringArray(forKey: Self.recentKey) ?? []
        return paths.prefix(Self.maxItems).map { URL(fileURLWithPath: $0).standardizedFileURL }
    }

    public func record(_ url: URL) {
        let path = url.standardizedFileURL.path
        var paths = defaults.stringArray(forKey: Self.recentKey) ?? []
        paths.removeAll { $0 == path }
        paths.insert(path, at: 0)
        if paths.count > Self.maxItems {
            paths = Array(paths.prefix(Self.maxItems))
        }
        defaults.set(paths, forKey: Self.recentKey)
        defaults.set(path, forKey: Self.lastActiveKey)
        notify()
    }

    public func setLastActive(_ url: URL?) {
        if let url {
            defaults.set(url.standardizedFileURL.path, forKey: Self.lastActiveKey)
        } else {
            defaults.removeObject(forKey: Self.lastActiveKey)
        }
    }

    public func lastActiveURL() -> URL? {
        guard let path = defaults.string(forKey: Self.lastActiveKey), !path.isEmpty else { return nil }
        guard FileManager.default.fileExists(atPath: path) else { return nil }
        return URL(fileURLWithPath: path).standardizedFileURL
    }

    public func replace(oldURL: URL, with newURL: URL) {
        let oldPath = oldURL.standardizedFileURL.path
        let newPath = newURL.standardizedFileURL.path
        var paths = defaults.stringArray(forKey: Self.recentKey) ?? []
        paths.removeAll { $0 == newPath }
        if let idx = paths.firstIndex(of: oldPath) {
            paths[idx] = newPath
        } else {
            paths.insert(newPath, at: 0)
        }
        if paths.count > Self.maxItems {
            paths = Array(paths.prefix(Self.maxItems))
        }
        defaults.set(paths, forKey: Self.recentKey)
        if defaults.string(forKey: Self.lastActiveKey) == oldPath {
            defaults.set(newPath, forKey: Self.lastActiveKey)
        }
        notify()
    }

    public func remove(_ url: URL) {
        let path = url.standardizedFileURL.path
        var paths = defaults.stringArray(forKey: Self.recentKey) ?? []
        paths.removeAll { $0 == path }
        defaults.set(paths, forKey: Self.recentKey)
        if defaults.string(forKey: Self.lastActiveKey) == path {
            defaults.removeObject(forKey: Self.lastActiveKey)
        }
        notify()
    }

    public func clear() {
        defaults.removeObject(forKey: Self.recentKey)
        notify()
    }

    private func notify() {
        guard postNotifications else { return }
        NotificationCenter.default.post(name: .studioRecentDocumentsDidChange, object: self)
    }
}
