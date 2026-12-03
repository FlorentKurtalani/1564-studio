import Darwin
import Foundation
import os

public enum RecoveryVariantReason: Equatable, Sendable {
    case corrupt
    case stale
    case foreign
}

public enum AutosaveConflictReason: Equatable, Sendable {
    case externallyModified
    case externallyReplaced
    case externallyDeleted
}

public enum AutosaveError: LocalizedError, Equatable, Sendable {
    case externalConflict(url: URL, reason: AutosaveConflictReason)
    case conflictJournalWriteFailed(url: URL, reason: AutosaveConflictReason, underlyingDescription: String)
    case backupRequiredBeforeOverwrite(url: URL, underlyingDescription: String)

    public var errorDescription: String? {
        switch self {
        case .externalConflict(let url, let reason):
            let name = url.lastPathComponent
            switch reason {
            case .externallyModified:
                return AppStrings.autosaveConflictModified(name)
            case .externallyReplaced:
                return AppStrings.autosaveConflictReplaced(name)
            case .externallyDeleted:
                return AppStrings.autosaveConflictDeleted(name)
            }
        case .conflictJournalWriteFailed(let url, _, let detail):
            return AppStrings.autosaveConflictJournalFailed(url.lastPathComponent, detail)
        case .backupRequiredBeforeOverwrite(let url, let detail):
            return AppStrings.autosaveBackupRequiredBeforeOverwrite(url.lastPathComponent, detail)
        }
    }
}

/// Serialize journal and primary-file writes. A crash between them replays the same snapshot.
final class AutosaveCoordinator {
    typealias FileIdentity = DiskFileIdentity
    typealias BaseRevision = DiskFileRevision

    private struct State {
        var latest: StudioDocument?
        var generation: UInt64 = 0
        var journaledGeneration: UInt64 = 0
        var journalJob: DispatchWorkItem?
        var maxAgeJournalJob: DispatchWorkItem?
        var commitJob: DispatchWorkItem?
        var baseRevision: BaseRevision
        var initialBaseInspectionError: Error?
        var lastConflict: AutosaveError?
    }

    static let defaultJournalDebounce: TimeInterval = 0.25
    static let defaultCommitDebounce: TimeInterval = 0.45
    static let defaultMaxJournalAge: TimeInterval = 2.0

    static var defaultUntitledRecoveryDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return base
            .appendingPathComponent("1564 Studio", isDirectory: true)
            .appendingPathComponent("Recovery", isDirectory: true)
    }

    struct UntitledRecoveryCandidate {
        let url: URL
        let entry: RecoveredJournalEntry
    }

    static func untitledRecoveryURL(for documentID: UUID, directory: URL = defaultUntitledRecoveryDirectory) -> URL {
        directory.appendingPathComponent("\(documentID.uuidString).recovery")
    }

    static func discoverUntitledRecoveries(
        in directory: URL = defaultUntitledRecoveryDirectory
    ) -> [UntitledRecoveryCandidate] {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var candidates: [UntitledRecoveryCandidate] = []
        for url in urls where url.pathExtension.lowercased() == "recovery" {
            let isFile = (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile ?? true
            guard isFile else { continue }
            do {
                if let entry = try RecoveryJournal(url: url).recoverEntry() {
                    candidates.append(UntitledRecoveryCandidate(url: url, entry: entry))
                }
            } catch RecoveryJournalError.corruptPayload {
                _ = moveRecoveryAside(at: url, label: "corrupt")
            } catch {
                continue
            }
        }

        return candidates.sorted { lhs, rhs in
            let lTime = lhs.entry.recordedAt
                ?? (try? lhs.url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate?.timeIntervalSince1970
                ?? 0
            let rTime = rhs.entry.recordedAt
                ?? (try? rhs.url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate?.timeIntervalSince1970
                ?? 0
            if lTime != rTime { return lTime < rTime }
            return lhs.url.lastPathComponent.compare(rhs.url.lastPathComponent, options: .literal) == .orderedAscending
        }
    }

    private static func moveRecoveryAside(at url: URL, label: String) -> URL? {
        let stamp = Int(Date().timeIntervalSince1970)
        var target = url.appendingPathExtension("\(label)-\(stamp)")
        if FileManager.default.fileExists(atPath: target.path) {
            target = url.appendingPathExtension("\(label)-\(stamp)-\(UUID().uuidString.prefix(8))")
        }
        do {
            try FileManager.default.moveItem(at: url, to: target)
            return target
        } catch {
            return nil
        }
    }

    static func clearRecovery(forPrimaryFile url: URL) {
        let recoveryURL = url.standardizedFileURL.appendingPathExtension("recovery")
        try? RecoveryJournal(url: recoveryURL).clear()
    }

    static func readBaseRevision(of url: URL?, precomputedHash: String? = nil) throws -> BaseRevision {
        try AtomicDocumentWriter.readRevision(of: url, precomputedHash: precomputedHash)
    }

    private static func detectConflict(base: BaseRevision, current: BaseRevision) -> AutosaveConflictReason? {
        AtomicDocumentWriter.detectConflict(base: base, current: current)
    }

    let file: URL?
    let journal: RecoveryJournal
    let journalDebounce: TimeInterval
    let commitDebounce: TimeInterval
    let maxJournalAge: TimeInterval
    private let queue = DispatchQueue(label: "studio.1564.persistence", qos: .utility)
    private let state: OSAllocatedUnfairLock<State>
    private(set) var quarantinedRecoveryURL: URL?
    private(set) var ignoredRecoveryURL: URL?
    private(set) var ignoredRecoveryReason: RecoveryVariantReason?
    private(set) var lastOverrideBackupURL: URL?
    private(set) var recoveredFromCorruptPrimary = false
    var status: ((Result<Void, Error>) -> Void)?

    var recoveryVariantNotice: (url: URL, reason: RecoveryVariantReason)? {
        if let url = quarantinedRecoveryURL {
            return (url, .corrupt)
        }
        if let url = ignoredRecoveryURL {
            return (url, ignoredRecoveryReason ?? .stale)
        }
        return nil
    }

    var writesPrimaryFile: Bool { file != nil }
    var lastConflict: AutosaveError? { state.withLock { $0.lastConflict } }
    var currentBaseRevision: BaseRevision { state.withLock { $0.baseRevision } }
    var currentGeneration: UInt64 { state.withLock { $0.generation } }
    var currentJournaledGeneration: UInt64 { state.withLock { $0.journaledGeneration } }

    init(
        file: URL,
        initialBaseRevision: BaseRevision? = nil,
        journalDebounce: TimeInterval = AutosaveCoordinator.defaultJournalDebounce,
        commitDebounce: TimeInterval = AutosaveCoordinator.defaultCommitDebounce,
        maxJournalAge: TimeInterval = AutosaveCoordinator.defaultMaxJournalAge
    ) {
        let standardized = file.standardizedFileURL
        self.file = standardized
        self.journal = RecoveryJournal(url: standardized.appendingPathExtension("recovery"))
        self.journalDebounce = journalDebounce
        self.commitDebounce = commitDebounce
        self.maxJournalAge = maxJournalAge
        let initialRev: BaseRevision
        let initialErr: Error?
        if let initialBaseRevision {
            initialRev = initialBaseRevision
            initialErr = nil
        } else {
            do {
                initialRev = try Self.readBaseRevision(of: standardized)
                initialErr = nil
            } catch {
                initialRev = .missing
                initialErr = error
            }
        }
        self.state = OSAllocatedUnfairLock(initialState: State(
            baseRevision: initialRev,
            initialBaseInspectionError: initialErr
        ))
    }

    init(
        untitledDocumentID: UUID,
        recoveryDirectory: URL = AutosaveCoordinator.defaultUntitledRecoveryDirectory,
        journalDebounce: TimeInterval = AutosaveCoordinator.defaultJournalDebounce,
        maxJournalAge: TimeInterval = AutosaveCoordinator.defaultMaxJournalAge
    ) {
        self.file = nil
        self.journal = RecoveryJournal(url: Self.untitledRecoveryURL(for: untitledDocumentID, directory: recoveryDirectory))
        self.journalDebounce = journalDebounce
        self.commitDebounce = Self.defaultCommitDebounce
        self.maxJournalAge = maxJournalAge
        self.state = OSAllocatedUnfairLock(initialState: State(baseRevision: .missing))
    }

    /// Optional test/diagnostics hook invoked right before recovery replay writes to the primary file.
    var onBeforeRecoveryReplayWrite: (() -> Void)?

    func reopen() throws -> StudioDocument {
        guard let file else {
            if let entry = try journal.recoverEntry() {
                return entry.document
            }
            return StudioDocument()
        }

        // Distinguish missing primary file (ENOENT) from real I/O or permission errors (e.g. EACCES).
        var primaryStat = stat()
        let primaryExists: Bool
        if stat(file.path, &primaryStat) == 0 {
            primaryExists = true
        } else {
            let code = errno
            if code == ENOENT {
                primaryExists = false
            } else {
                throw AtomicDocumentWriter.posixError(code, path: file.path)
            }
        }

        var primaryDoc: StudioDocument?
        var primaryMTime: TimeInterval?
        var primaryHash: String?
        var primaryError: Error?
        var observedBaseRevision: BaseRevision = .missing

        if primaryExists {
            let primaryData = try Data(contentsOf: file)
            let hash = StudioFileCodec.sha256Hex(primaryData)
            let rev = try Self.readBaseRevision(of: file, precomputedHash: hash)
            observedBaseRevision = rev
            primaryMTime = rev.modifiedTimestamp
            primaryHash = rev.hash
            do {
                primaryDoc = try StudioFileCodec.decode(primaryData)
                state.withLock { s in
                    s.baseRevision = rev
                    s.initialBaseInspectionError = nil
                }
            } catch let error as DocumentError {
                if case .unsupportedVersion = error {
                    throw error
                }
                primaryError = error
            } catch {
                primaryError = error
            }
        } else {
            state.withLock { s in
                s.baseRevision = .missing
                s.initialBaseInspectionError = nil
            }
        }

        var journalStat = stat()
        let journalExists: Bool
        if stat(journal.url.path, &journalStat) == 0 {
            journalExists = true
        } else {
            let code = errno
            if code == ENOENT {
                journalExists = false
            } else {
                throw AtomicDocumentWriter.posixError(code, path: journal.url.path)
            }
        }

        if journalExists {
            let entry: RecoveredJournalEntry?
            do {
                entry = try journal.recoverEntry()
            } catch RecoveryJournalError.corruptPayload {
                // Only corrupt/undecodable recovery payloads are quarantined as corrupt.
                quarantinedRecoveryURL = moveRecoveryAside(label: "corrupt")
                if let primaryError {
                    throw primaryError
                }
                return primaryDoc ?? StudioDocument()
            }
            // Any non-corrupt I/O read error propagates without quarantining the recovery file.

            if let entry {
                var isCorruptPrimaryRecovery = false
                if let primaryDoc {
                    let identityMatches = (entry.documentID == primaryDoc.documentID)
                    let primaryIsNewer = isPrimaryFileNewer(
                        primaryMTime: primaryMTime,
                        primaryHash: primaryHash,
                        than: entry
                    )
                    if !identityMatches || primaryIsNewer {
                        // Reject foreign or stale recovery without overwriting the newer primary file.
                        let reason: RecoveryVariantReason = identityMatches ? .stale : .foreign
                        ignoredRecoveryReason = reason
                        ignoredRecoveryURL = moveRecoveryAside(label: reason == .stale ? "stale" : "foreign")
                        return primaryDoc
                    }
                } else if primaryError != nil {
                    isCorruptPrimaryRecovery = true
                }

                // Route recovery replay through the coordinated/guarded writer so concurrent external
                // modifications (including an externally repaired primary) are never silently overwritten
                // and corrupt primaries are backed up first.
                let encoded = try StudioFileCodec.encode(entry.document)
                onBeforeRecoveryReplayWrite?()
                let writeMode: GuardedWriteMode = isCorruptPrimaryRecovery
                    ? .verifiedMatchingBaseOverwrite(expectedBase: observedBaseRevision, backupDirectory: nil)
                    : .matchingBase(observedBaseRevision)
                let result = try AtomicDocumentWriter.writeGuarded(
                    encoded,
                    to: file,
                    mode: writeMode,
                    backupLabel: isCorruptPrimaryRecovery ? "corrupt-primary" : "pre-overwrite"
                )
                recoveredFromCorruptPrimary = isCorruptPrimaryRecovery
                if let backupURL = result.backupURL {
                    lastOverrideBackupURL = backupURL
                }
                state.withLock { s in
                    s.baseRevision = result.revision
                    s.initialBaseInspectionError = nil
                }
                try journal.clear()
                return entry.document
            }
        }

        if let primaryError {
            throw primaryError
        }

        return primaryDoc ?? StudioDocument()
    }

    private func isPrimaryFileNewer(
        primaryMTime: TimeInterval?,
        primaryHash: String?,
        than entry: RecoveredJournalEntry
    ) -> Bool {
        let tolerance: TimeInterval = 0.001
        if !entry.isLegacy {
            if let baseHash = entry.baseHash, let primaryHash, baseHash != primaryHash {
                return true
            }
            if let baseMTime = entry.baseModifiedTimestamp, let primaryMTime, primaryMTime > baseMTime + tolerance {
                return true
            }
            if entry.baseHash == nil, entry.baseModifiedTimestamp == nil,
               let recordedAt = entry.recordedAt, let primaryMTime, primaryMTime > recordedAt + tolerance {
                return true
            }
            return false
        } else {
            if let recordedAt = entry.recordedAt, let primaryMTime, primaryMTime > recordedAt + tolerance {
                return true
            }
            return false
        }
    }

    private func moveRecoveryAside(label: String) -> URL? {
        Self.moveRecoveryAside(at: journal.url, label: label)
    }

    func changed(_ document: StudioDocument) {
        let (journalJob, maxAgeJob, commitJob): (DispatchWorkItem, DispatchWorkItem?, DispatchWorkItem?) = state.withLock { s in
            s.generation &+= 1
            s.latest = document
            s.journalJob?.cancel()
            s.commitJob?.cancel()

            let jJob = DispatchWorkItem { [weak self] in self?.writeJournal(fromMaxAge: false) }
            s.journalJob = jJob

            // Max-age recovery deadline is NOT reset on subsequent keystrokes so continuous typing still flushes.
            var newMaxAgeJob: DispatchWorkItem?
            if s.maxAgeJournalJob == nil {
                let mJob = DispatchWorkItem { [weak self] in self?.writeJournal(fromMaxAge: true) }
                s.maxAgeJournalJob = mJob
                newMaxAgeJob = mJob
            }

            var cJob: DispatchWorkItem?
            if writesPrimaryFile {
                let job = DispatchWorkItem { [weak self] in self?.runCommit() }
                s.commitJob = job
                cJob = job
            } else {
                s.commitJob = nil
            }
            return (jJob, newMaxAgeJob, cJob)
        }
        queue.asyncAfter(deadline: .now() + journalDebounce, execute: journalJob)
        if let maxAgeJob {
            queue.asyncAfter(deadline: .now() + maxJournalAge, execute: maxAgeJob)
        }
        if let commitJob {
            queue.asyncAfter(deadline: .now() + commitDebounce, execute: commitJob)
        }
    }

    private func writeJournal(fromMaxAge: Bool) {
        let snapshot: (StudioDocument, UInt64, BaseRevision)? = state.withLock { s in
            if fromMaxAge {
                s.maxAgeJournalJob = nil
            }
            guard let doc = s.latest else { return nil }
            if s.journaledGeneration == s.generation {
                s.maxAgeJournalJob?.cancel()
                s.maxAgeJournalJob = nil
                return nil
            }
            return (doc, s.generation, s.baseRevision)
        }
        guard let (doc, gen, base) = snapshot else { return }
        do {
            try journal.record(
                document: doc,
                baseModifiedTimestamp: base.modifiedTimestamp,
                baseHash: base.hash
            )
            let rescheduleMaxAge: DispatchWorkItem? = state.withLock { s in
                if gen > s.journaledGeneration {
                    s.journaledGeneration = gen
                }
                if s.generation == gen {
                    s.maxAgeJournalJob?.cancel()
                    s.maxAgeJournalJob = nil
                    return nil
                } else if s.maxAgeJournalJob == nil {
                    let mJob = DispatchWorkItem { [weak self] in self?.writeJournal(fromMaxAge: true) }
                    s.maxAgeJournalJob = mJob
                    return mJob
                }
                return nil
            }
            if let rescheduleMaxAge {
                queue.asyncAfter(deadline: .now() + maxJournalAge, execute: rescheduleMaxAge)
            }
            if !writesPrimaryFile {
                publish(.success(()), generation: gen)
            }
        } catch {
            publish(.failure(error), generation: gen)
        }
    }

    private func runCommit() {
        guard writesPrimaryFile else { return }
        let snapshot: (StudioDocument, UInt64)? = state.withLock { s in
            guard let doc = s.latest else { return nil }
            return (doc, s.generation)
        }
        guard let (doc, gen) = snapshot else { return }
        let result = Result<Void, Error> { _ = try commit(doc, generation: gen) }
        publish(result, generation: gen)
    }

    private func publish(_ result: Result<Void, Error>, generation: UInt64) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let current = self.state.withLock { $0.generation }
            guard current == generation else { return }
            self.status?(result)
        }
    }

    @discardableResult
    private func commit(
        _ document: StudioDocument,
        generation: UInt64,
        allowExternalOverwrite: Bool = false,
        backupDirectory: URL? = nil
    ) throws -> URL? {
        guard let file else { return nil }
        let encoded = try StudioFileCodec.encode(document)
        let (base, initialInspectionError) = state.withLock { ($0.baseRevision, $0.initialBaseInspectionError) }

        if allowExternalOverwrite {
            // Explicit override always requires a verified local backup copy before replacing an existing primary file.
            let result = try AtomicDocumentWriter.writeGuarded(
                encoded,
                to: file,
                mode: .verifiedOverwrite(backupDirectory: backupDirectory),
                backupLabel: "pre-overwrite"
            )
            lastOverrideBackupURL = result.backupURL
            let stillLatest = state.withLock { s -> Bool in
                s.baseRevision = result.revision
                s.initialBaseInspectionError = nil
                s.lastConflict = nil
                guard s.generation == generation else { return false }
                s.latest = nil
                s.journaledGeneration = generation
                s.maxAgeJournalJob?.cancel()
                s.maxAgeJournalJob = nil
                return true
            }
            if stillLatest { try journal.clear() }
            return result.backupURL
        }

        if let initialInspectionError {
            throw initialInspectionError
        }

        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordinationError: NSError?
        var operationError: Error?
        var updatedRevision: BaseRevision?

        coordinator.coordinate(writingItemAt: file, options: [], error: &coordinationError) { coordinatedURL in
            do {
                let current = try Self.readBaseRevision(of: coordinatedURL)
                if let reason = Self.detectConflict(base: base, current: current) {
                    // Preserve local edits safely in the recovery journal; surface errors explicitly on journal failure.
                    do {
                        try journal.record(
                            document: document,
                            baseModifiedTimestamp: base.modifiedTimestamp,
                            baseHash: base.hash
                        )
                    } catch {
                        let journalFailure = AutosaveError.conflictJournalWriteFailed(
                            url: file,
                            reason: reason,
                            underlyingDescription: error.localizedDescription
                        )
                        state.withLock { s in
                            if s.latest == nil {
                                s.latest = document
                            }
                            s.lastConflict = journalFailure
                        }
                        throw journalFailure
                    }
                    let conflict = AutosaveError.externalConflict(url: file, reason: reason)
                    state.withLock { s in
                        if generation > s.journaledGeneration {
                            s.journaledGeneration = generation
                        }
                        if s.latest == nil {
                            s.latest = document
                        }
                        s.lastConflict = conflict
                    }
                    throw conflict
                }
                try AtomicDocumentWriter.write(encoded, to: coordinatedURL)
                let updatedHash = StudioFileCodec.sha256Hex(encoded)
                updatedRevision = try Self.readBaseRevision(of: coordinatedURL, precomputedHash: updatedHash)
            } catch {
                operationError = error
            }
        }

        if let operationError {
            throw operationError
        }
        if let coordinationError {
            throw coordinationError
        }

        let resolvedRevision = try updatedRevision ?? Self.readBaseRevision(of: file, precomputedHash: StudioFileCodec.sha256Hex(encoded))
        let stillLatest = state.withLock { s -> Bool in
            s.baseRevision = resolvedRevision
            s.initialBaseInspectionError = nil
            s.lastConflict = nil
            guard s.generation == generation else { return false }
            s.latest = nil
            s.journaledGeneration = generation
            s.maxAgeJournalJob?.cancel()
            s.maxAgeJournalJob = nil
            return true
        }
        if stillLatest { try journal.clear() }
        return nil
    }

    /// Explicit user conflict resolution: creates a verified local backup if a primary file exists,
    /// overwrites the primary file with `document`, and resets `baseRevision`.
    @discardableResult
    func forceOverwritePrimary(_ document: StudioDocument, backupDirectory: URL? = nil) throws -> URL? {
        guard writesPrimaryFile else { return nil }
        return try queue.sync {
            let gen: UInt64 = state.withLock { s in
                s.generation &+= 1
                s.latest = document
                s.journalJob?.cancel()
                s.maxAgeJournalJob?.cancel()
                s.commitJob?.cancel()
                s.journalJob = nil
                s.maxAgeJournalJob = nil
                s.commitJob = nil
                return s.generation
            }
            return try commit(document, generation: gen, allowExternalOverwrite: true, backupDirectory: backupDirectory)
        }
    }

    func flush() throws {
        try queue.sync {
            let pending: (StudioDocument, UInt64, BaseRevision, Bool)? = state.withLock { s in
                s.journalJob?.cancel()
                s.maxAgeJournalJob?.cancel()
                s.commitJob?.cancel()
                s.journalJob = nil
                s.maxAgeJournalJob = nil
                s.commitJob = nil
                guard let doc = s.latest else { return nil }
                return (doc, s.generation, s.baseRevision, s.journaledGeneration == s.generation)
            }
            if let (doc, gen, base, alreadyJournaled) = pending {
                if writesPrimaryFile {
                    try commit(doc, generation: gen)
                } else if !alreadyJournaled {
                    try journal.record(
                        document: doc,
                        baseModifiedTimestamp: base.modifiedTimestamp,
                        baseHash: base.hash
                    )
                    state.withLock { s in
                        if gen > s.journaledGeneration {
                            s.journaledGeneration = gen
                        }
                    }
                }
            }
        }
    }

    func cancelPending() {
        queue.sync {
            state.withLock { s in
                s.generation &+= 1
                s.journalJob?.cancel()
                s.maxAgeJournalJob?.cancel()
                s.commitJob?.cancel()
                s.journalJob = nil
                s.maxAgeJournalJob = nil
                s.commitJob = nil
                s.latest = nil
            }
        }
    }

    func clearRecovery() throws {
        try queue.sync {
            try journal.clear()
        }
    }
}
