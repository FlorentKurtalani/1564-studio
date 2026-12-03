import CryptoKit
import Darwin
import Foundation

enum StudioFileCodec {
    static func encode(_ document: StudioDocument) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(document)
    }
    static func decode(_ data: Data) throws -> StudioDocument { try DocumentMigration.decode(data) }

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

struct DiskFileIdentity: Equatable, Sendable {
    let device: Int32
    let inode: UInt64
}

struct DiskFileRevision: Equatable, Sendable {
    var existed: Bool
    var identity: DiskFileIdentity?
    var modifiedTimestamp: TimeInterval?
    var hash: String?

    static let missing = DiskFileRevision(existed: false, identity: nil, modifiedTimestamp: nil, hash: nil)
}

enum GuardedWriteMode: Equatable, Sendable {
    case createNew
    case matchingBase(DiskFileRevision)
    case verifiedOverwrite(backupDirectory: URL?)
    case verifiedMatchingBaseOverwrite(expectedBase: DiskFileRevision, backupDirectory: URL?)
}

struct DestinationArchiveResult: Equatable, Sendable {
    let primaryBackupURL: URL?
    let recoveryBackupURL: URL?
}

struct GuardedWriteResult: Equatable, Sendable {
    let revision: DiskFileRevision
    let backupURL: URL?
    let recoveryBackupURL: URL?

    init(revision: DiskFileRevision, backupURL: URL?, recoveryBackupURL: URL? = nil) {
        self.revision = revision
        self.backupURL = backupURL
        self.recoveryBackupURL = recoveryBackupURL
    }
}

enum AtomicDocumentWriter {
    static func write(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }

    static func posixError(_ code: Int32, path: String) -> NSError {
        NSError(
            domain: NSPOSIXErrorDomain,
            code: Int(code),
            userInfo: [
                NSLocalizedDescriptionKey: String(cString: strerror(code)),
                NSFilePathErrorKey: path
            ]
        )
    }

    /// Inspects `url` via POSIX `stat` + read, returning `.missing` strictly for `ENOENT`
    /// and throwing real I/O or permission errors (`EACCES`, `EIO`, `EISDIR`, etc.).
    static func readRevision(of url: URL?, precomputedHash: String? = nil) throws -> DiskFileRevision {
        guard let url else { return .missing }
        var st = stat()
        if stat(url.path, &st) != 0 {
            let code = errno
            if code == ENOENT {
                return .missing
            }
            throw posixError(code, path: url.path)
        }
        let identity = DiskFileIdentity(device: st.st_dev, inode: st.st_ino)
        let mtime = TimeInterval(st.st_mtimespec.tv_sec) + TimeInterval(st.st_mtimespec.tv_nsec) / 1_000_000_000.0
        let hash: String
        if let precomputedHash {
            hash = precomputedHash
        } else {
            do {
                let data = try Data(contentsOf: url)
                hash = StudioFileCodec.sha256Hex(data)
            } catch {
                let nsErr = error as NSError
                if (nsErr.domain == NSCocoaErrorDomain && nsErr.code == CocoaError.fileReadNoSuchFile.rawValue)
                    || (nsErr.domain == NSPOSIXErrorDomain && nsErr.code == Int(ENOENT)) {
                    return .missing
                }
                throw error
            }
        }
        return DiskFileRevision(existed: true, identity: identity, modifiedTimestamp: mtime, hash: hash)
    }

    static func detectConflict(base: DiskFileRevision, current: DiskFileRevision) -> AutosaveConflictReason? {
        if base.existed {
            if !current.existed {
                return .externallyDeleted
            }
            if let baseID = base.identity, let currentID = current.identity, baseID != currentID {
                return .externallyReplaced
            }
            if let baseHash = base.hash, let currentHash = current.hash, baseHash != currentHash {
                return .externallyModified
            }
            if base.hash == nil,
               let baseMTime = base.modifiedTimestamp,
               let currentMTime = current.modifiedTimestamp,
               abs(currentMTime - baseMTime) > 0.001 {
                return .externallyModified
            }
            return nil
        } else {
            return current.existed ? .externallyReplaced : nil
        }
    }

    /// Creates and SHA-256-verifies a local backup copy of `sourceURL` before any destructive replacement.
    /// Returns `nil` strictly when `sourceURL` does not exist (`ENOENT`).
    static func createVerifiedBackup(
        of sourceURL: URL,
        in backupDirectory: URL? = nil,
        label: String = "pre-overwrite"
    ) throws -> URL? {
        let standardized = sourceURL.standardizedFileURL
        var st = stat()
        if stat(standardized.path, &st) != 0 {
            let code = errno
            if code == ENOENT {
                return nil
            }
            throw posixError(code, path: standardized.path)
        }

        let sourceData: Data
        do {
            sourceData = try Data(contentsOf: standardized)
        } catch {
            throw AutosaveError.backupRequiredBeforeOverwrite(
                url: standardized,
                underlyingDescription: error.localizedDescription
            )
        }
        return try archiveAndVerifyBytes(
            sourceData,
            sourceURL: standardized,
            in: backupDirectory ?? standardized.deletingLastPathComponent(),
            label: label
        )
    }

    /// Inspects `url` via POSIX `stat`, returning `false` strictly for `ENOENT`
    /// and throwing real I/O or permission errors (`EACCES`, `EIO`, etc.).
    static func fileExistsChecked(at url: URL) throws -> Bool {
        var st = stat()
        if stat(url.path, &st) == 0 {
            return true
        }
        let code = errno
        if code == ENOENT {
            return false
        }
        throw posixError(code, path: url.path)
    }

    /// Writes `bytes` atomically into `directory` and verifies SHA-256 byte-equality on readback.
    static func archiveAndVerifyBytes(
        _ bytes: Data,
        sourceURL: URL,
        in directory: URL,
        label: String,
        fileExtension: String = "1564.backup",
        stamp: Int? = nil,
        suffix: String? = nil
    ) throws -> URL {
        let expectedHash = StudioFileCodec.sha256Hex(bytes)
        let stem = sourceURL.deletingPathExtension().lastPathComponent
        let resolvedStamp = stamp ?? Int(Date().timeIntervalSince1970)
        let resolvedSuffix = suffix ?? String(UUID().uuidString.prefix(8))
        let backupURL = directory
            .standardizedFileURL
            .appendingPathComponent("\(stem).\(label)-\(resolvedStamp)-\(resolvedSuffix).\(fileExtension)")
        do {
            try write(bytes, to: backupURL)
            let readback = try Data(contentsOf: backupURL)
            guard readback.count == bytes.count,
                  StudioFileCodec.sha256Hex(readback) == expectedHash else {
                try? FileManager.default.removeItem(at: backupURL)
                throw AutosaveError.backupRequiredBeforeOverwrite(
                    url: sourceURL.standardizedFileURL,
                    underlyingDescription: "Backup checksum verification mismatch."
                )
            }
            return backupURL
        } catch let error as AutosaveError {
            throw error
        } catch {
            throw AutosaveError.backupRequiredBeforeOverwrite(
                url: sourceURL.standardizedFileURL,
                underlyingDescription: error.localizedDescription
            )
        }
    }

    /// Archives and SHA-256-verifies any existing primary `.1564` file AND any sibling `.1564.recovery`
    /// journal as a paired safety archive sharing the same timestamp and suffix.
    static func archivePairedDestination(
        primaryURL: URL,
        primaryExists: Bool,
        recoveryURL: URL,
        recoveryExists: Bool,
        in backupDirectory: URL? = nil,
        label: String
    ) throws -> DestinationArchiveResult {
        guard primaryExists || recoveryExists else {
            return DestinationArchiveResult(primaryBackupURL: nil, recoveryBackupURL: nil)
        }
        let standardizedPrimary = primaryURL.standardizedFileURL
        let standardizedRecovery = recoveryURL.standardizedFileURL
        let destinationDir = (backupDirectory ?? standardizedPrimary.deletingLastPathComponent()).standardizedFileURL
        let stamp = Int(Date().timeIntervalSince1970)
        let suffix = String(UUID().uuidString.prefix(8))

        var primaryBackupURL: URL?
        var recoveryBackupURL: URL?

        if primaryExists {
            let primaryData: Data
            do {
                primaryData = try Data(contentsOf: standardizedPrimary)
            } catch {
                throw AutosaveError.backupRequiredBeforeOverwrite(
                    url: standardizedPrimary,
                    underlyingDescription: error.localizedDescription
                )
            }
            primaryBackupURL = try archiveAndVerifyBytes(
                primaryData,
                sourceURL: standardizedPrimary,
                in: destinationDir,
                label: label,
                fileExtension: "1564.backup",
                stamp: stamp,
                suffix: suffix
            )
        }

        if recoveryExists {
            do {
                let recoveryData: Data
                do {
                    recoveryData = try Data(contentsOf: standardizedRecovery)
                } catch {
                    throw AutosaveError.backupRequiredBeforeOverwrite(
                        url: standardizedRecovery,
                        underlyingDescription: error.localizedDescription
                    )
                }
                recoveryBackupURL = try archiveAndVerifyBytes(
                    recoveryData,
                    sourceURL: standardizedPrimary,
                    in: destinationDir,
                    label: label,
                    fileExtension: "1564.recovery.backup",
                    stamp: stamp,
                    suffix: suffix
                )
            } catch {
                if let primaryBackupURL {
                    try? FileManager.default.removeItem(at: primaryBackupURL)
                }
                throw error
            }
        }

        return DestinationArchiveResult(
            primaryBackupURL: primaryBackupURL,
            recoveryBackupURL: recoveryBackupURL
        )
    }

    /// Coordinated, guarded atomic write used by autosave, recovery replay, and sync.
    @discardableResult
    static func writeGuarded(
        _ data: Data,
        to url: URL,
        mode: GuardedWriteMode,
        backupLabel: String = "pre-overwrite"
    ) throws -> GuardedWriteResult {
        let standardized = url.standardizedFileURL
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordinationError: NSError?
        var operationError: Error?
        var writtenRevision: DiskFileRevision?
        var createdBackupURL: URL?

        coordinator.coordinate(writingItemAt: standardized, options: [], error: &coordinationError) { coordinatedURL in
            do {
                let current = try readRevision(of: coordinatedURL)
                switch mode {
                case .createNew:
                    if current.existed {
                        throw AutosaveError.externalConflict(url: standardized, reason: .externallyReplaced)
                    }
                case .matchingBase(let base):
                    if let reason = detectConflict(base: base, current: current) {
                        throw AutosaveError.externalConflict(url: standardized, reason: reason)
                    }
                case .verifiedOverwrite(let backupDirectory):
                    if current.existed {
                        guard let backup = try createVerifiedBackup(
                            of: coordinatedURL,
                            in: backupDirectory,
                            label: backupLabel
                        ) else {
                            throw AutosaveError.backupRequiredBeforeOverwrite(
                                url: standardized,
                                underlyingDescription: "Verified backup could not be created."
                            )
                        }
                        createdBackupURL = backup
                    }
                case .verifiedMatchingBaseOverwrite(let expectedBase, let backupDirectory):
                    if let reason = detectConflict(base: expectedBase, current: current) {
                        throw AutosaveError.externalConflict(url: standardized, reason: reason)
                    }
                    if current.existed {
                        guard let backup = try createVerifiedBackup(
                            of: coordinatedURL,
                            in: backupDirectory,
                            label: backupLabel
                        ) else {
                            throw AutosaveError.backupRequiredBeforeOverwrite(
                                url: standardized,
                                underlyingDescription: "Verified backup could not be created."
                            )
                        }
                        createdBackupURL = backup
                    }
                }
                try write(data, to: coordinatedURL)
                let hash = StudioFileCodec.sha256Hex(data)
                writtenRevision = try readRevision(of: coordinatedURL, precomputedHash: hash)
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

        let resolvedRevision = try writtenRevision ?? readRevision(of: standardized, precomputedHash: StudioFileCodec.sha256Hex(data))
        return GuardedWriteResult(revision: resolvedRevision, backupURL: createdBackupURL)
    }

    /// Single persistence helper for acquiring or overwriting a destination `.1564` URL (`Save As`, `New`, `Duplicate`).
    /// Archives and SHA-256-verifies BOTH existing primary bytes and any existing (including orphaned) `.recovery` journal
    /// as a paired safety archive before writing the destination and removing its old `.recovery` journal.
    @discardableResult
    static func acquireDestination(
        _ data: Data,
        to url: URL,
        allowOverwrite: Bool,
        backupDirectory: URL? = nil,
        backupLabel: String = "pre-overwrite"
    ) throws -> GuardedWriteResult {
        let standardized = url.standardizedFileURL
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordinationError: NSError?
        var operationError: Error?
        var writtenRevision: DiskFileRevision?
        var archiveResult = DestinationArchiveResult(primaryBackupURL: nil, recoveryBackupURL: nil)

        coordinator.coordinate(writingItemAt: standardized, options: [], error: &coordinationError) { coordinatedURL in
            do {
                let current = try readRevision(of: coordinatedURL)
                if !allowOverwrite && current.existed {
                    throw AutosaveError.externalConflict(url: standardized, reason: .externallyReplaced)
                }

                let recoveryURL = coordinatedURL.standardizedFileURL.appendingPathExtension("recovery")
                let recoveryExists = try fileExistsChecked(at: recoveryURL)

                if current.existed || recoveryExists {
                    archiveResult = try archivePairedDestination(
                        primaryURL: coordinatedURL,
                        primaryExists: current.existed,
                        recoveryURL: recoveryURL,
                        recoveryExists: recoveryExists,
                        in: backupDirectory,
                        label: backupLabel
                    )
                }

                try write(data, to: coordinatedURL)
                let hash = StudioFileCodec.sha256Hex(data)
                writtenRevision = try readRevision(of: coordinatedURL, precomputedHash: hash)

                // Only remove the destination recovery journal AFTER its backup was SHA-256 verified and the write succeeded.
                if recoveryExists {
                    try RecoveryJournal(url: recoveryURL).clear()
                }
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

        let resolvedRevision = try writtenRevision ?? readRevision(of: standardized, precomputedHash: StudioFileCodec.sha256Hex(data))
        return GuardedWriteResult(
            revision: resolvedRevision,
            backupURL: archiveResult.primaryBackupURL,
            recoveryBackupURL: archiveResult.recoveryBackupURL
        )
    }

    /// Single persistence helper for moving an existing `.1564` file to a new destination URL (`Rename`).
    /// Archives and SHA-256-verifies any orphaned destination `.recovery` journal before moving and clearing it.
    @discardableResult
    static func moveDestination(
        from sourceURL: URL,
        to targetURL: URL,
        backupDirectory: URL? = nil,
        backupLabel: String = "pre-rename",
        existingTargetError: (() -> Error)? = nil
    ) throws -> GuardedWriteResult {
        let standardizedSource = sourceURL.standardizedFileURL
        let standardizedTarget = targetURL.standardizedFileURL
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordinationError: NSError?
        var operationError: Error?
        var movedRevision: DiskFileRevision?
        var archiveResult = DestinationArchiveResult(primaryBackupURL: nil, recoveryBackupURL: nil)

        coordinator.coordinate(
            writingItemAt: standardizedSource,
            options: .forMoving,
            writingItemAt: standardizedTarget,
            options: .forReplacing,
            error: &coordinationError
        ) { coordinatedSource, coordinatedTarget in
            do {
                let targetCurrent = try readRevision(of: coordinatedTarget)
                if targetCurrent.existed {
                    throw existingTargetError?() ?? AutosaveError.externalConflict(url: standardizedTarget, reason: .externallyReplaced)
                }

                let targetRecoveryURL = coordinatedTarget.standardizedFileURL.appendingPathExtension("recovery")
                let recoveryExists = try fileExistsChecked(at: targetRecoveryURL)

                if recoveryExists {
                    archiveResult = try archivePairedDestination(
                        primaryURL: coordinatedTarget,
                        primaryExists: false,
                        recoveryURL: targetRecoveryURL,
                        recoveryExists: true,
                        in: backupDirectory,
                        label: backupLabel
                    )
                }

                try FileManager.default.moveItem(at: coordinatedSource, to: coordinatedTarget)
                movedRevision = try readRevision(of: coordinatedTarget)

                // Only remove the destination recovery journal AFTER its backup was SHA-256 verified and the move succeeded.
                if recoveryExists {
                    try RecoveryJournal(url: targetRecoveryURL).clear()
                }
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

        let resolvedRevision = try movedRevision ?? readRevision(of: standardizedTarget)
        return GuardedWriteResult(
            revision: resolvedRevision,
            backupURL: archiveResult.primaryBackupURL,
            recoveryBackupURL: archiveResult.recoveryBackupURL
        )
    }
}

enum RecoveryJournalError: Error {
    case corruptPayload(Error?)
}

struct RecoveryEnvelope: Codable {
    static let currentFormatVersion = 1

    var recoveryFormatVersion: Int = Self.currentFormatVersion
    var documentID: UUID
    var baseModifiedTimestamp: TimeInterval?
    var baseHash: String?
    var recordedAt: TimeInterval
    var payload: Data
}

struct RecoveredJournalEntry {
    let document: StudioDocument
    let documentID: UUID
    let baseModifiedTimestamp: TimeInterval?
    let baseHash: String?
    let recordedAt: TimeInterval?
    let isLegacy: Bool
}

struct RecoveryJournal {
    let url: URL

    func record(_ data: Data) throws {
        try AtomicDocumentWriter.write(data, to: url)
    }

    func record(
        document: StudioDocument,
        baseModifiedTimestamp: TimeInterval?,
        baseHash: String?
    ) throws {
        let payload = try StudioFileCodec.encode(document)
        let envelope = RecoveryEnvelope(
            documentID: document.documentID,
            baseModifiedTimestamp: baseModifiedTimestamp,
            baseHash: baseHash,
            recordedAt: Date().timeIntervalSince1970,
            payload: payload
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let encoded = try encoder.encode(envelope)
        try AtomicDocumentWriter.write(encoded, to: url)
    }

    func recoverEntry() throws -> RecoveredJournalEntry? {
        var st = stat()
        if stat(url.path, &st) != 0 {
            let code = errno
            if code == ENOENT { return nil }
            throw AtomicDocumentWriter.posixError(code, path: url.path)
        }
        // Keep file-read I/O errors distinct from decode/corruption errors.
        let data = try Data(contentsOf: url)

        if let envelope = try? JSONDecoder().decode(RecoveryEnvelope.self, from: data) {
            guard envelope.recoveryFormatVersion == RecoveryEnvelope.currentFormatVersion else {
                throw RecoveryJournalError.corruptPayload(nil)
            }
            let document: StudioDocument
            do {
                document = try StudioFileCodec.decode(envelope.payload)
            } catch {
                throw RecoveryJournalError.corruptPayload(error)
            }
            guard envelope.documentID == document.documentID else {
                throw RecoveryJournalError.corruptPayload(nil)
            }
            return RecoveredJournalEntry(
                document: document,
                documentID: envelope.documentID,
                baseModifiedTimestamp: envelope.baseModifiedTimestamp,
                baseHash: envelope.baseHash,
                recordedAt: envelope.recordedAt,
                isLegacy: false
            )
        }

        // Backward-compatible decode for legacy raw StudioDocument .recovery files.
        let document: StudioDocument
        do {
            document = try StudioFileCodec.decode(data)
        } catch {
            throw RecoveryJournalError.corruptPayload(error)
        }
        let mtime = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate?.timeIntervalSince1970
        return RecoveredJournalEntry(
            document: document,
            documentID: document.documentID,
            baseModifiedTimestamp: nil,
            baseHash: nil,
            recordedAt: mtime,
            isLegacy: true
        )
    }

    func recover() throws -> StudioDocument? {
        try recoverEntry()?.document
    }

    func clear() throws {
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }
}
