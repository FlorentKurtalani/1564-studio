import Foundation
import os

public extension Notification.Name {
    static let studioRollingBackupsEnabledDidChange = Notification.Name("studio.1564.rollingBackupsEnabledDidChange")
}

public enum RollingBackupPreferences {
    public static let defaultsKey = "studio.1564.rollingBackupsEnabled"
    public static let customDirectoryDefaultsKey = "studio.1564.rollingBackupCustomDirectory"

    public static func isEnabled(in defaults: UserDefaults = .standard) -> Bool {
        if defaults.object(forKey: defaultsKey) == nil {
            return true
        }
        return defaults.bool(forKey: defaultsKey)
    }

    public static func setEnabled(_ enabled: Bool, in defaults: UserDefaults = .standard, notify: Bool = true) {
        let previous = isEnabled(in: defaults)
        defaults.set(enabled, forKey: defaultsKey)
        if notify && previous != enabled {
            NotificationCenter.default.post(name: .studioRollingBackupsEnabledDidChange, object: nil)
        }
    }

    public static func customRootDirectory(in defaults: UserDefaults = .standard) -> URL? {
        guard let raw = defaults.string(forKey: customDirectoryDefaultsKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return nil
        }
        return URL(fileURLWithPath: raw, isDirectory: true).standardizedFileURL
    }

    public static func setCustomRootDirectory(_ url: URL?, in defaults: UserDefaults = .standard) {
        if let url {
            defaults.set(url.standardizedFileURL.path, forKey: customDirectoryDefaultsKey)
        } else {
            defaults.removeObject(forKey: customDirectoryDefaultsKey)
        }
    }

    public static var isEnabled: Bool {
        get { isEnabled(in: .standard) }
        set { setEnabled(newValue, in: .standard, notify: true) }
    }
}

public struct RollingBackupFailure: Equatable, Sendable {
    public let destinationURL: URL
    public let message: String
    public let date: Date

    public init(destinationURL: URL, message: String, date: Date = Date()) {
        self.destinationURL = destinationURL
        self.message = message
        self.date = date
    }
}

public enum RollingBackupResult: Equatable {
    case written(URL)
    case skippedUnchanged
    case skippedDisabled
    case skippedNoSnapshot
}

/// Hash-guarded 3-minute / 20-copy FIFO rolling backup coordinator running on a dedicated
/// low-priority background serial queue with zero main-thread stalls.
public final class RollingBackupCoordinator {
    public static let defaultInterval: TimeInterval = 180
    public static let defaultMaxCopies: Int = 20

    /// Default 100% local backup directory inside Application Support so macOS iCloud Documents sync
    /// cannot silently upload backups by default.
    public static var defaultApplicationSupportRootDirectory: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport
            .appendingPathComponent("1564 Studio", isDirectory: true)
            .appendingPathComponent("Backups", isDirectory: true)
    }

    public static var defaultPrimaryRootDirectory: URL {
        RollingBackupPreferences.customRootDirectory() ?? defaultApplicationSupportRootDirectory
    }

    public static var defaultFallbackRootDirectory: URL {
        defaultApplicationSupportRootDirectory
    }

    /// Resolves and ensures the active root backup directory, preferring any user-chosen custom folder
    /// or `~/Library/Application Support/1564 Studio/Backups/` and falling back to Application Support if needed.
    public static func resolveWritableRootDirectory(
        primary: URL = defaultPrimaryRootDirectory,
        fallback: URL = defaultFallbackRootDirectory
    ) -> URL {
        if isDirectoryWritable(primary) {
            return primary
        }
        if primary.standardizedFileURL != fallback.standardizedFileURL {
            _ = isDirectoryWritable(fallback)
        }
        return fallback
    }

    private static func isDirectoryWritable(_ directory: URL) -> Bool {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
            let probe = directory.appendingPathComponent(".probe-\(UUID().uuidString)")
            try Data().write(to: probe, options: .atomic)
            try? fm.removeItem(at: probe)
            return true
        } catch {
            return false
        }
    }

    static func sanitizeProjectName(_ raw: String) -> String {
        let normalized = raw.precomposedStringWithCanonicalMapping
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let forbidden = CharacterSet(charactersIn: "/:\\?*\"<>|\r\n\t")
        var sanitized = normalized
            .components(separatedBy: forbidden)
            .joined(separator: "-")
        while sanitized.hasPrefix(".") {
            sanitized.removeFirst()
        }
        sanitized = sanitized
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if sanitized.count > 80 {
            sanitized = String(sanitized.prefix(80)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return sanitized.isEmpty ? "Untitled" : sanitized
    }

    static func projectFolderName(projectName: String, documentID: UUID) -> String {
        let sanitized = sanitizeProjectName(projectName)
        return "\(sanitized)-\(documentID.uuidString)"
    }

    private struct SnapshotState {
        var document: StudioDocument?
        var projectName: String
        var enabled: Bool
        var lastBackedUpHash: String?
        var lastBackedUpFolderPath: String?
        var lastSuccessDate: Date?
        var lastError: RollingBackupFailure?
        var onBackupFailure: ((RollingBackupFailure) -> Void)?
        var onBackupSuccess: ((Date, URL) -> Void)?
    }

    let interval: TimeInterval
    let maxCopies: Int
    let primaryRootDirectory: URL
    let fallbackRootDirectory: URL

    public var lastBackupSuccessDate: Date? { state.withLock { $0.lastSuccessDate } }
    public var lastBackupError: RollingBackupFailure? { state.withLock { $0.lastError } }

    public var onBackupFailure: ((RollingBackupFailure) -> Void)? {
        get { state.withLock { $0.onBackupFailure } }
        set { state.withLock { $0.onBackupFailure = newValue } }
    }

    public var onBackupSuccess: ((Date, URL) -> Void)? {
        get { state.withLock { $0.onBackupSuccess } }
        set { state.withLock { $0.onBackupSuccess = newValue } }
    }

    private let queue = DispatchQueue(label: "studio.1564.rollingBackup", qos: .background)
    private let state: OSAllocatedUnfairLock<SnapshotState>
    private var timer: DispatchSourceTimer?

    private static let timestampFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone.current
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f
    }()

    init(
        projectName: String,
        initialDocument: StudioDocument? = nil,
        enabled: Bool = RollingBackupPreferences.isEnabled,
        interval: TimeInterval = RollingBackupCoordinator.defaultInterval,
        maxCopies: Int = RollingBackupCoordinator.defaultMaxCopies,
        primaryRootDirectory: URL = RollingBackupCoordinator.defaultPrimaryRootDirectory,
        fallbackRootDirectory: URL = RollingBackupCoordinator.defaultFallbackRootDirectory
    ) {
        self.interval = max(1, interval)
        self.maxCopies = max(1, maxCopies)
        self.primaryRootDirectory = primaryRootDirectory
        self.fallbackRootDirectory = fallbackRootDirectory
        self.state = OSAllocatedUnfairLock(initialState: SnapshotState(
            document: initialDocument,
            projectName: projectName,
            enabled: enabled,
            lastBackedUpHash: nil,
            lastBackedUpFolderPath: nil,
            lastSuccessDate: nil,
            lastError: nil,
            onBackupFailure: nil,
            onBackupSuccess: nil
        ))
    }

    deinit {
        timer?.cancel()
        timer = nil
    }

    /// Lock-protected O(1) snapshot update safe to call from the main thread on edits.
    func updateSnapshot(_ document: StudioDocument, projectName: String) {
        state.withLock { s in
            s.document = document
            s.projectName = projectName
        }
    }

    func updateProjectName(_ projectName: String) {
        state.withLock { s in
            s.projectName = projectName
        }
    }

    func setEnabled(_ enabled: Bool) {
        state.withLock { s in
            s.enabled = enabled
        }
        queue.async { [weak self] in
            guard let self else { return }
            if enabled {
                self.startTimerLocked()
            } else {
                self.stopTimerLocked()
            }
        }
    }

    func start() {
        let shouldRun = state.withLock { $0.enabled }
        guard shouldRun else { return }
        queue.async { [weak self] in
            self?.startTimerLocked()
        }
    }

    func stop() {
        queue.sync {
            stopTimerLocked()
        }
    }

    private func startTimerLocked() {
        guard timer == nil else { return }
        let source = DispatchSource.makeTimerSource(queue: queue)
        source.schedule(deadline: .now() + interval, repeating: interval, leeway: .seconds(5))
        source.setEventHandler { [weak self] in
            guard let self else { return }
            do {
                _ = try self.performBackupNowLocked(date: Date())
            } catch {
                // Failure is recorded in `lastBackupError` and dispatched via `onBackupFailure`.
            }
        }
        timer = source
        source.resume()
    }

    private func stopTimerLocked() {
        timer?.cancel()
        timer = nil
    }

    /// Synchronous backup trigger on the background serial queue (used by tests and explicit checkpoints).
    @discardableResult
    func backupIfChanged(date: Date = Date()) throws -> RollingBackupResult {
        try queue.sync {
            try performBackupNowLocked(date: date)
        }
    }

    /// Convenience helper for direct snapshot backup in tests.
    @discardableResult
    func backupIfChanged(_ document: StudioDocument, projectName: String, date: Date = Date()) throws -> RollingBackupResult {
        updateSnapshot(document, projectName: projectName)
        return try backupIfChanged(date: date)
    }

    /// Returns the most recent backup file URL for the active project, if one exists on disk.
    public func latestBackupURL() -> URL? {
        queue.sync {
            latestBackupURLLocked()
        }
    }

    private func latestBackupURLLocked() -> URL? {
        let info: (projectName: String, documentID: UUID, lastFolderPath: String?)? = state.withLock { s in
            guard let doc = s.document else { return nil }
            return (s.projectName, doc.documentID, s.lastBackedUpFolderPath)
        }
        guard let info else { return nil }

        let folderName = Self.projectFolderName(projectName: info.projectName, documentID: info.documentID)
        let fullSuffix = "-\(info.documentID.uuidString)"

        var candidateDirs: [URL] = []
        if let lastPath = info.lastFolderPath {
            candidateDirs.append(URL(fileURLWithPath: lastPath, isDirectory: true))
        }
        candidateDirs.append(primaryRootDirectory.appendingPathComponent(folderName, isDirectory: true))
        candidateDirs.append(fallbackRootDirectory.appendingPathComponent(folderName, isDirectory: true))

        var seenPaths = Set<String>()
        for dir in candidateDirs where seenPaths.insert(dir.path).inserted {
            if let latest = existingBackupFilesSortedOldestFirst(in: dir).last {
                return latest
            }
        }

        // If the project was renamed before a new backup ran, locate any existing folder matching this documentID suffix.
        for root in [primaryRootDirectory, fallbackRootDirectory] {
            guard let children = try? FileManager.default.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) else { continue }
            for child in children where child.lastPathComponent.hasSuffix(fullSuffix) {
                if let latest = existingBackupFilesSortedOldestFirst(in: child).last {
                    return latest
                }
            }
        }
        return nil
    }

    private func performBackupNowLocked(date: Date) throws -> RollingBackupResult {
        let snapshot: (document: StudioDocument, projectName: String, enabled: Bool, lastHash: String?, lastFolderPath: String?)? = state.withLock { s in
            guard s.enabled else { return nil }
            guard let doc = s.document else { return nil }
            return (doc, s.projectName, s.enabled, s.lastBackedUpHash, s.lastBackedUpFolderPath)
        }

        guard let snapshot else {
            let enabled = state.withLock { $0.enabled }
            return enabled ? .skippedNoSnapshot : .skippedDisabled
        }

        var failureDestination = primaryRootDirectory
        do {
            let encoded = try StudioFileCodec.encode(snapshot.document)
            let currentHash = StudioFileCodec.sha256Hex(encoded)

            let sanitizedName = Self.sanitizeProjectName(snapshot.projectName)
            let folderName = Self.projectFolderName(projectName: snapshot.projectName, documentID: snapshot.document.documentID)
            let rootDir = Self.resolveWritableRootDirectory(
                primary: primaryRootDirectory,
                fallback: fallbackRootDirectory
            )
            let projectDir = rootDir.appendingPathComponent(folderName, isDirectory: true)
            failureDestination = projectDir
            try FileManager.default.createDirectory(at: projectDir, withIntermediateDirectories: true)

            // Determine effective last backed-up hash for this folder.
            var effectiveLastHash: String? = (snapshot.lastFolderPath == projectDir.path) ? snapshot.lastHash : nil
            if effectiveLastHash == nil, let newestExisting = existingBackupFilesSortedOldestFirst(in: projectDir).last,
               let newestData = try? Data(contentsOf: newestExisting) {
                effectiveLastHash = StudioFileCodec.sha256Hex(newestData)
            }

            if effectiveLastHash == currentHash {
                state.withLock { s in
                    s.lastBackedUpHash = currentHash
                    s.lastBackedUpFolderPath = projectDir.path
                    s.lastError = nil
                }
                return .skippedUnchanged
            }

            let targetURL = uniqueBackupFileURL(in: projectDir, sanitizedName: sanitizedName, date: date)
            failureDestination = targetURL
            try AtomicDocumentWriter.write(encoded, to: targetURL)

            let onSuccess: ((Date, URL) -> Void)? = state.withLock { s in
                s.lastBackedUpHash = currentHash
                s.lastBackedUpFolderPath = projectDir.path
                s.lastSuccessDate = date
                s.lastError = nil
                return s.onBackupSuccess
            }

            pruneExcessBackups(in: projectDir)
            if let onSuccess {
                DispatchQueue.main.async {
                    onSuccess(date, targetURL)
                }
            }
            return .written(targetURL)
        } catch {
            let failure = RollingBackupFailure(
                destinationURL: failureDestination,
                message: error.localizedDescription,
                date: date
            )
            let onFailure: ((RollingBackupFailure) -> Void)? = state.withLock { s in
                s.lastError = failure
                return s.onBackupFailure
            }
            if let onFailure {
                DispatchQueue.main.async {
                    onFailure(failure)
                }
            }
            throw error
        }
    }

    private func uniqueBackupFileURL(in projectDir: URL, sanitizedName: String, date: Date) -> URL {
        let stamp = Self.timestampFormatter.string(from: date)
        let baseURL = projectDir.appendingPathComponent("\(stamp)_\(sanitizedName).1564")
        if !FileManager.default.fileExists(atPath: baseURL.path) {
            return baseURL
        }
        var sequence = 1
        while true {
            let candidate = projectDir.appendingPathComponent(
                String(format: "%@_%02d_%@.1564", stamp, sequence, sanitizedName)
            )
            if !FileManager.default.fileExists(atPath: candidate.path) {
                return candidate
            }
            sequence += 1
        }
    }

    private static func backupSortKey(for url: URL) -> (stamp: String, sequence: Int, mtime: TimeInterval, name: String) {
        let name = url.lastPathComponent
        let parts = name.split(separator: "_", maxSplits: 2, omittingEmptySubsequences: false)
        let mtime = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate?.timeIntervalSince1970 ?? 0
        if parts.count >= 2, parts[0].count == 15, parts[0].contains("-") {
            let stamp = String(parts[0])
            if parts.count == 3, let seq = Int(parts[1]) {
                return (stamp, seq, mtime, name)
            }
            return (stamp, 0, mtime, name)
        }
        return ("", 0, mtime, name)
    }

    private func existingBackupFilesSortedOldestFirst(in projectDir: URL) -> [URL] {
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: projectDir,
            includingPropertiesForKeys: [.contentModificationDateKey, .creationDateKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        let backups = urls.filter { $0.pathExtension.lowercased() == "1564" }
        return backups.sorted { lhs, rhs in
            let a = Self.backupSortKey(for: lhs)
            let b = Self.backupSortKey(for: rhs)
            if a.stamp != b.stamp { return a.stamp < b.stamp }
            if a.sequence != b.sequence { return a.sequence < b.sequence }
            if a.mtime != b.mtime { return a.mtime < b.mtime }
            return a.name.compare(b.name, options: .literal) == .orderedAscending
        }
    }

    private func pruneExcessBackups(in projectDir: URL) {
        var files = existingBackupFilesSortedOldestFirst(in: projectDir)
        while files.count > maxCopies {
            let oldest = files.removeFirst()
            try? FileManager.default.removeItem(at: oldest)
        }
    }
}
