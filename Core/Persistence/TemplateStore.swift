import Foundation

public extension Notification.Name {
    static let studioTemplatesDidChange = Notification.Name("studio.1564.templatesDidChange")
    static let studioLayoutModeDidChange = Notification.Name("studio.1564.layoutModeDidChange")
}

public final class TemplateStore: @unchecked Sendable {
    public static let shared = TemplateStore()

    public static var defaultDirectoryURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return base
            .appendingPathComponent("1564 Studio", isDirectory: true)
            .appendingPathComponent("Templates", isDirectory: true)
    }

    public let directoryURL: URL
    private let postNotifications: Bool
    private let lock = NSLock()

    public init(directoryURL: URL = TemplateStore.defaultDirectoryURL, postNotifications: Bool = true) {
        self.directoryURL = directoryURL.standardizedFileURL
        self.postNotifications = postNotifications
    }

    public func fileURL(for id: String) -> URL {
        let safe = sanitizeFilename(id)
        return directoryURL.appendingPathComponent(safe).appendingPathExtension("json")
    }

    public func loadAll() -> [DocumentTemplate] {
        lock.lock()
        defer { lock.unlock() }

        guard FileManager.default.fileExists(atPath: directoryURL.path),
              let entries = try? FileManager.default.contentsOfDirectory(
                  at: directoryURL,
                  includingPropertiesForKeys: nil,
                  options: [.skipsHiddenFiles]
              ) else {
            return []
        }

        let decoder = JSONDecoder()
        var loaded: [DocumentTemplate] = []
        for url in entries where url.pathExtension.lowercased() == "json" {
            guard let data = try? Data(contentsOf: url),
                  let template = try? decoder.decode(DocumentTemplate.self, from: data) else {
                continue
            }
            loaded.append(template)
        }
        return loaded.sorted {
            let cmp = $0.name.localizedCaseInsensitiveCompare($1.name)
            if cmp != .orderedSame { return cmp == .orderedAscending }
            return $0.id < $1.id
        }
    }

    @discardableResult
    public func save(_ template: DocumentTemplate) throws -> URL {
        lock.lock()
        let targetURL = fileURL(for: template.id)
        do {
            try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(template)
            try AtomicDocumentWriter.write(data, to: targetURL)
            lock.unlock()
        } catch {
            lock.unlock()
            throw error
        }
        notifyChange()
        return targetURL
    }

    public func delete(id: String) throws {
        lock.lock()
        var removed = false
        let direct = fileURL(for: id)
        do {
            if FileManager.default.fileExists(atPath: direct.path) {
                try FileManager.default.removeItem(at: direct)
                removed = true
            } else if FileManager.default.fileExists(atPath: directoryURL.path) {
                let entries = try FileManager.default.contentsOfDirectory(
                    at: directoryURL,
                    includingPropertiesForKeys: nil,
                    options: [.skipsHiddenFiles]
                )
                let decoder = JSONDecoder()
                for url in entries where url.pathExtension.lowercased() == "json" {
                    if let data = try? Data(contentsOf: url),
                       let decoded = try? decoder.decode(DocumentTemplate.self, from: data),
                       decoded.id == id {
                        try FileManager.default.removeItem(at: url)
                        removed = true
                        break
                    }
                }
            }
            lock.unlock()
        } catch {
            lock.unlock()
            throw error
        }
        if removed {
            notifyChange()
        }
    }

    private func sanitizeFilename(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._-"))
        let scalars = raw.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }
        let cleaned = String(scalars).trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return cleaned.isEmpty ? UUID().uuidString : cleaned
    }

    private func notifyChange() {
        guard postNotifications else { return }
        if Thread.isMainThread {
            NotificationCenter.default.post(name: .studioTemplatesDidChange, object: self)
        } else {
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .studioTemplatesDidChange, object: self)
            }
        }
    }
}
