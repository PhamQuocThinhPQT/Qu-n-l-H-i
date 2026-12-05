import XCTest
import GRDB
@testable import SoHui

/// Mock Google Drive client phục vụ kiểm thử đơn vị cho BackupService & RestoreService
/// (kiểm thử tình huống mất mạng, hết dung lượng Drive, lưu nhiều phiên bản, khôi phục thiết bị mới).
final class StubGoogleDriveClient: GoogleDriveClientProtocol, @unchecked Sendable {
    private let lock = NSLock()
    var filesById: [String: (meta: DriveRemoteFile, data: Data)] = [:]
    var simulatedError: GoogleDriveError?
    var deletedIds: [String] = []

    func ensureFolderStructure() async throws -> DriveFolderStructure {
        if let err = simulatedError { throw err }
        return DriveFolderStructure(
            rootFolderId: "root",
            backupFolderId: "backup",
            excelFolderId: "excel",
            pdfFolderId: "pdf",
            imagesFolderId: "images"
        )
    }

    func uploadBackupFile(fileName: String, data: Data, folderId: String, existingFileId: String?) async throws -> DriveRemoteFile {
        if let err = simulatedError { throw err }
        lock.lock()
        defer { lock.unlock() }
        let id = existingFileId ?? UUID().uuidString
        let now = VietnamCalendar.nowISOTimestamp()
        let meta = DriveRemoteFile(id: id, name: fileName, size: Int64(data.count), createdTime: now, modifiedTime: now)
        filesById[id] = (meta, data)
        return meta
    }

    func listBackupFiles(inFolder folderId: String) async throws -> [DriveRemoteFile] {
        if let err = simulatedError { throw err }
        lock.lock()
        defer { lock.unlock() }
        return filesById.values.map(\.meta).sorted { ($0.modifiedTime ?? "") > ($1.modifiedTime ?? "") }
    }

    func downloadFile(fileId: String) async throws -> Data {
        if let err = simulatedError { throw err }
        lock.lock()
        defer { lock.unlock() }
        guard let item = filesById[fileId] else {
            throw GoogleDriveError.fileNotFound
        }
        return item.data
    }

    func deleteFile(fileId: String) async throws {
        if let err = simulatedError { throw err }
        lock.lock()
        defer { lock.unlock() }
        filesById.removeValue(forKey: fileId)
        deletedIds.append(fileId)
    }
}

@MainActor
final class Phase5And6Tests: XCTestCase {
    private var stubDrive: StubGoogleDriveClient!
    private var keychain: InMemoryKeychainStore!
    private var deps: AppDependencies!

    override func setUp() async throws {
        stubDrive = StubGoogleDriveClient()
        keychain = InMemoryKeychainStore()
        deps = AppDependencies.makeInMemoryForTesting(driveClient: stubDrive, keychain: keychain)
    }

    override func tearDown() async throws {
        deps = nil
        keychain = nil
        stubDrive = nil
    }

    // MARK: - Encryption & Security Tests

    func testEncryptionRoundtripWrongPasswordAndCorruptedFile() throws {
        let enc = EncryptionService()
        let raw = Data("SQLiteBackupPayloadTest12345".utf8)

        let (encrypted, metadata) = try enc.encrypt(
            databaseData: raw,
            password: "MatKhauManh@2026",
            schemaVersion: 1,
            groupCount: 3,
            memberCount: 30
        )

        let preview = try enc.inspectMetadata(from: encrypted)
        XCTAssertEqual(preview, metadata)
        XCTAssertEqual(preview.groupCount, 3)
        XCTAssertEqual(preview.memberCount, 30)

        let decrypted = try enc.decrypt(encryptedData: encrypted, password: "MatKhauManh@2026")
        XCTAssertEqual(decrypted.databaseData, raw)

        // Mật khẩu sai
        XCTAssertThrowsError(try enc.decrypt(encryptedData: encrypted, password: "SaiMatKhau")) { err in
            XCTAssertTrue(err is EncryptionServiceError)
        }

        // File bị hỏng (đổi 1 byte ở phần ciphertext)
        var corrupted = encrypted
        corrupted[corrupted.count - 5] ^= 0xFF
        XCTAssertThrowsError(try enc.decrypt(encryptedData: corrupted, password: "MatKhauManh@2026"))
    }

    func testAppLockPINSetupAndVerification() throws {
        XCTAssertFalse(deps.appLockService.isPINEnabled)
        try deps.appLockService.setPIN("123456")
        XCTAssertTrue(deps.appLockService.isPINEnabled)

        deps.appLockService.lockNow()
        XCTAssertTrue(deps.appLockService.isLocked)

        XCTAssertFalse(deps.appLockService.verifyPIN("000000"))
        XCTAssertTrue(deps.appLockService.isLocked)

        XCTAssertTrue(deps.appLockService.verifyPIN("123456"))
        XCTAssertFalse(deps.appLockService.isLocked)
    }

    // MARK: - Backup & Restore Tests

    func testBackupAndRestoreToNewDevice() async throws {
        try deps.demoDataSeeder.enableDemoData()
        try deps.backupService.setBackupPassword("KhoiPhuc2026")

        let record = try await deps.backupService.performBackup(isAutomatic: false)
        XCTAssertEqual(record.status, .success)
        XCTAssertFalse(deps.preferences.hasPendingBackup)

        let remoteFiles = try await deps.restoreService.listDriveBackups()
        XCTAssertTrue(remoteFiles.contains(where: { $0.name == "sohui_latest.backup" }))

        // Giả lập iPhone mới: tạo DB trống kết nối tới cùng StubGoogleDriveClient nhưng Keychain rỗng
        let newDeviceDeps = AppDependencies.makeInMemoryForTesting(
            driveClient: stubDrive,
            keychain: InMemoryKeychainStore()
        )
        XCTAssertEqual(try newDeviceDeps.huiGroupRepository.count(status: .active), 0)

        let listOnNewPhone = try await newDeviceDeps.restoreService.listDriveBackups()
        let latest = try XCTUnwrap(listOnNewPhone.first(where: { $0.name == "sohui_latest.backup" }))
        let preview = try await newDeviceDeps.restoreService.downloadAndInspectDriveBackup(latest)
        XCTAssertEqual(preview.metadata.groupCount, 1)

        try await newDeviceDeps.restoreService.restore(
            preview: preview,
            password: "KhoiPhuc2026",
            allowOverwriteLocalData: false
        )

        XCTAssertEqual(try newDeviceDeps.huiGroupRepository.count(status: .active), 1)
        let restoredReport = try newDeviceDeps.huiGroupService.buildReportModel(groupId: DemoDataSeeder.demoGroupId)
        XCTAssertEqual(restoredReport.rows.count, 30)
        XCTAssertEqual(restoredReport.periods.count, 30)
    }

    func testBackupHandlesDriveQuotaExceededAndOffline() async throws {
        try deps.demoDataSeeder.enableDemoData()
        try deps.backupService.setBackupPassword("Pass@123")

        // Mô phỏng Google Drive hết dung lượng
        stubDrive.simulatedError = .quotaExceeded
        do {
            _ = try await deps.backupService.performBackup(isAutomatic: false)
            XCTFail("Expected quotaExceeded")
        } catch let err as GoogleDriveError {
            guard case .quotaExceeded = err else {
                return XCTFail("Unexpected error: \(err)")
            }
        }
        // Không được đánh dấu đã đồng bộ khi upload lỗi
        let latestHistory = try deps.backupHistoryRepository.fetchAll().first
        XCTAssertEqual(latestHistory?.status, .failed)

        // Mô phỏng mất mạng
        stubDrive.simulatedError = .offline
        do {
            _ = try await deps.backupService.performBackup(isAutomatic: true)
            XCTFail("Expected offline error")
        } catch let err as GoogleDriveError {
            guard case .offline = err else {
                return XCTFail("Unexpected error: \(err)")
            }
        }
    }

    func testRestoreBlocksSilentOverwriteWhenLocalDataExists() async throws {
        try deps.demoDataSeeder.enableDemoData()
        try deps.backupService.setBackupPassword("Pass@123")
        _ = try await deps.backupService.performBackup(isAutomatic: false)

        let files = try await deps.restoreService.listDriveBackups()
        let latest = try XCTUnwrap(files.first)
        let preview = try await deps.restoreService.downloadAndInspectDriveBackup(latest)

        do {
            _ = try await deps.restoreService.restore(
                preview: preview,
                password: "Pass@123",
                allowOverwriteLocalData: false
            )
            XCTFail("Expected conflict error when local DB is non-empty")
        } catch RestoreServiceError.localDataConflictRequiresConfirmation {
            // Đúng kỳ vọng
        }
    }

    func testDatabaseUpgradePreservesExistingData() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("SoHuiUpgrade_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dbURL = tempDir.appendingPathComponent("upgrade.sqlite")
        let db1 = try DatabaseService.makePersistent(at: dbURL)
        let deps1 = AppDependencies(database: db1, keychain: InMemoryKeychainStore(), driveClient: stubDrive, enableNetworkMonitor: false)
        _ = try deps1.huiGroupService.createGroup(
            CreateHuiGroupInput(name: "Dây giữ lại", amount: 500_000, frequencyType: .weekly, startDateISO: "2026-12-01", totalPeriods: 5)
        )

        // Mở lại DB cùng đường dẫn để kiểm tra migration idempotent + integrity
        let db2 = try DatabaseService.makePersistent(at: dbURL)
        try db2.verifyIntegrity()
        let deps2 = AppDependencies(database: db2, keychain: InMemoryKeychainStore(), driveClient: stubDrive, enableNetworkMonitor: false)
        XCTAssertEqual(try deps2.huiGroupRepository.count(status: .active), 1)
    }

    // MARK: - Performance Tests (30x30, 50x50, 100x100 & Nhiều dây đồng thời)

    func testPerformance30x30ReportBuild() throws {
        try deps.demoDataSeeder.enableDemoData()
        measure {
            _ = try? deps.huiGroupService.buildReportModel(groupId: DemoDataSeeder.demoGroupId)
        }
    }

    func testPerformance50x50And100x100ReportBuildAndExcelExport() throws {
        let shares50 = (1...50).map { ShareCreationEntry(memberName: "Hụi viên \($0)", shareCount: 1) }
        let g50 = try deps.huiGroupService.createGroup(
            CreateHuiGroupInput(name: "Hụi 50x50", amount: 1_000_000, frequencyType: .monthly, startDateISO: "2026-01-15", totalPeriods: 50, initialShares: shares50)
        )
        let shares100 = (1...100).map { ShareCreationEntry(memberName: "Thành viên \($0)", shareCount: 1) }
        let g100 = try deps.huiGroupService.createGroup(
            CreateHuiGroupInput(name: "Hụi 100x100", amount: 2_000_000, frequencyType: .weekly, startDateISO: "2026-01-01", totalPeriods: 100, initialShares: shares100)
        )

        // Tạo 5 dây hoạt động đồng thời
        for idx in 1...5 {
            _ = try deps.huiGroupService.createGroup(
                CreateHuiGroupInput(name: "Dây song song \(idx)", amount: 500_000, frequencyType: .monthly, startDateISO: "2026-05-10", totalPeriods: 12)
            )
        }
        XCTAssertGreaterThanOrEqual(try deps.huiGroupRepository.count(status: .active), 7)

        let outDir = FileManager.default.temporaryDirectory.appendingPathComponent("SoHuiPerf_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: outDir) }

        measure {
            let r50 = try! deps.huiGroupService.buildReportModel(groupId: g50.id)
            let r100 = try! deps.huiGroupService.buildReportModel(groupId: g100.id)
            XCTAssertEqual(r50.rows.count, 50)
            XCTAssertEqual(r100.rows.count, 100)
            XCTAssertEqual(r100.periods.count, 100)
            _ = try! deps.excelExportService.exportSynchronously(
                reports: [r100],
                options: ExportOptions(format: .excel),
                outputDirectory: outDir
            )
        }
    }
}
