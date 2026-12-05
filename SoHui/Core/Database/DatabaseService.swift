import Foundation
import GRDB

public enum DatabaseServiceError: LocalizedError {
    case integrityCheckFailed(String)
    case snapshotFailed(String)
    case restoreFailed(String)

    public var errorDescription: String? {
        switch self {
        case .integrityCheckFailed(let msg):
            return "Kiểm tra tính toàn vẹn dữ liệu thất bại: \(msg)"
        case .snapshotFailed(let msg):
            return "Không thể tạo bản sao dữ liệu nhất quán: \(msg)"
        case .restoreFailed(let msg):
            return "Không thể khôi phục cơ sở dữ liệu: \(msg)"
        }
    }
}

/// Quản lý kết nối SQLite qua GRDB.swift (WAL mode cho app thật, in-memory cho Unit Tests).
/// Đảm bảo sao lưu an toàn bằng SQLite Online Backup API (`backup(to:)`), không copy file WAL trực tiếp.
public final class DatabaseService: @unchecked Sendable {
    public private(set) var writer: any DatabaseWriter
    public let databaseURL: URL?

    private let mutationLock = NSLock()
    private var mutationHandlers: [() -> Void] = []

    /// Khởi tạo database thật trên iPhone (Application Support/SoHui/sohui.sqlite) với Data Protection.
    public static func makePersistent(at customURL: URL? = nil) throws -> DatabaseService {
        let targetURL: URL
        if let customURL {
            targetURL = customURL
        } else {
            let appSupport = try FileManager.default.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            )
            let dir = appSupport.appendingPathComponent("SoHui", isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            targetURL = dir.appendingPathComponent("sohui.sqlite")
        }

        var config = Self.makeConfiguration()
        config.prepareDatabase { db in
            try db.execute(sql: "PRAGMA foreign_keys = ON")
        }

        let pool = try DatabasePool(path: targetURL.path, configuration: config)
        try Self.applyDataProtection(toDirectoryOf: targetURL)
        let service = DatabaseService(writer: pool, databaseURL: targetURL)
        try service.migrate()
        return service
    }

    /// Khởi tạo database trong RAM cho Unit Tests.
    public static func makeInMemory() throws -> DatabaseService {
        var config = Self.makeConfiguration()
        config.prepareDatabase { db in
            try db.execute(sql: "PRAGMA foreign_keys = ON")
        }
        let queue = try DatabaseQueue(configuration: config)
        let service = DatabaseService(writer: queue, databaseURL: nil)
        try service.migrate()
        return service
    }

    private init(writer: any DatabaseWriter, databaseURL: URL?) {
        self.writer = writer
        self.databaseURL = databaseURL
    }

    private static func makeConfiguration() -> Configuration {
        var config = Configuration()
        config.foreignKeysEnabled = true
        config.busyMode = .timeout(5.0)
        return config
    }

    private static func applyDataProtection(toDirectoryOf fileURL: URL) throws {
        #if os(iOS)
        let dir = fileURL.deletingLastPathComponent()
        try? FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.completeUnlessOpen],
            ofItemAtPath: dir.path
        )
        if FileManager.default.fileExists(atPath: fileURL.path) {
            try? FileManager.default.setAttributes(
                [.protectionKey: FileProtectionType.completeUnlessOpen],
                ofItemAtPath: fileURL.path
            )
        }
        #endif
    }

    public func migrate() throws {
        let migrator = DatabaseMigrations.makeMigrator()
        try migrator.migrate(writer)
    }

    /// Đăng ký lắng nghe mỗi khi dữ liệu nghiệp vụ thay đổi để kích hoạt auto-backup (debounce).
    public func addMutationObserver(_ handler: @escaping () -> Void) {
        mutationLock.lock()
        mutationHandlers.append(handler)
        mutationLock.unlock()
    }

    public func notifyMutation() {
        mutationLock.lock()
        let handlers = mutationHandlers
        mutationLock.unlock()
        for handler in handlers {
            handler()
        }
    }

    public func read<T>(_ block: (Database) throws -> T) throws -> T {
        try writer.read(block)
    }

    public func write<T>(notifyBackup: Bool = true, _ block: (Database) throws -> T) throws -> T {
        let result = try writer.write(block)
        if notifyBackup {
            notifyMutation()
        }
        return result
    }

    public func readAsync<T: Sendable>(_ block: @Sendable @escaping (Database) throws -> T) async throws -> T {
        try await writer.read(block)
    }

    public func writeAsync<T: Sendable>(
        notifyBackup: Bool = true,
        _ block: @Sendable @escaping (Database) throws -> T
    ) async throws -> T {
        let result = try await writer.write(block)
        if notifyBackup {
            notifyMutation()
        }
        return result
    }

    /// Kiểm tra toàn vẹn SQLite (`PRAGMA integrity_check` & `PRAGMA foreign_key_check`).
    public func verifyIntegrity() throws {
        try writer.read { db in
            let integrity = try String.fetchOne(db, sql: "PRAGMA integrity_check") ?? "unknown"
            guard integrity.lowercased() == "ok" else {
                throw DatabaseServiceError.integrityCheckFailed(integrity)
            }
            let fkViolations = try Row.fetchAll(db, sql: "PRAGMA foreign_key_check")
            if !fkViolations.isEmpty {
                throw DatabaseServiceError.integrityCheckFailed("Phát hiện \(fkViolations.count) lỗi khóa ngoại.")
            }
        }
    }

    public func currentSchemaVersion() throws -> Int {
        try writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM grdb_migrations") ?? DatabaseMigrations.currentSchemaVersion
        }
    }

    /// Tạo bản snapshot SQLite nhất quán (an toàn với WAL) bằng SQLite Online Backup API.
    public func createConsistentSnapshot(to destinationURL: URL) throws {
        if FileManager.default.fileExists(atPath: destinationURL.path) {
            try FileManager.default.removeItem(at: destinationURL)
        }
        try FileManager.default.createDirectory(
            at: destinationURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )

        var destConfig = Self.makeConfiguration()
        destConfig.prepareDatabase { db in
            try db.execute(sql: "PRAGMA foreign_keys = ON")
        }
        let destQueue = try DatabaseQueue(path: destinationURL.path, configuration: destConfig)
        try writer.backup(to: destQueue)
        // Đưa snapshot về journal_mode DELETE để tạo file đơn nhất quán không phụ thuộc WAL
        try destQueue.writeWithoutTransaction { db in
            try db.execute(sql: "PRAGMA journal_mode = DELETE")
        }
    }

    /// Kiểm tra file snapshot đầu vào và khôi phục an toàn vào database hiện tại bằng SQLite Online Backup API.
    public func restoreFromSnapshot(at sourceURL: URL) throws {
        guard FileManager.default.fileExists(atPath: sourceURL.path) else {
            throw DatabaseServiceError.restoreFailed("Không tìm thấy file cơ sở dữ liệu nguồn.")
        }

        var sourceConfig = Self.makeConfiguration()
        sourceConfig.readonly = true
        let sourceQueue = try DatabaseQueue(path: sourceURL.path, configuration: sourceConfig)

        try sourceQueue.read { db in
            let integrity = try String.fetchOne(db, sql: "PRAGMA integrity_check") ?? "unknown"
            guard integrity.lowercased() == "ok" else {
                throw DatabaseServiceError.restoreFailed("File sao lưu bị lỗi cấu trúc SQLite (\(integrity)).")
            }
            let hasGroups = try Bool.fetchOne(
                db,
                sql: "SELECT EXISTS(SELECT 1 FROM sqlite_master WHERE type='table' AND name='hui_groups')"
            ) ?? false
            guard hasGroups else {
                throw DatabaseServiceError.restoreFailed("File không đúng định dạng cơ sở dữ liệu Sổ Hụi.")
            }
        }

        try sourceQueue.backup(to: writer)
        try migrate()
        try verifyIntegrity()
        AppLogger.shared.info("Database restored successfully from snapshot")
    }

    /// Xóa toàn bộ dữ liệu nghiệp vụ (khi người dùng xác nhận "Xóa toàn bộ dữ liệu" trong Cài đặt).
    public func wipeAllUserData() throws {
        try write(notifyBackup: false) { db in
            try db.execute(sql: "DELETE FROM hui_draws")
            try db.execute(sql: "DELETE FROM hui_periods")
            try db.execute(sql: "DELETE FROM hui_shares")
            try db.execute(sql: "DELETE FROM hui_groups")
            try db.execute(sql: "DELETE FROM members")
            try db.execute(sql: "DELETE FROM audit_logs")
            try db.execute(sql: "DELETE FROM backup_history")
        }
    }
}
