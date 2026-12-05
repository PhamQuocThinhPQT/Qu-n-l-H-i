import Foundation

public struct DriveRemoteFile: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let size: Int64?
    public let createdTime: String?
    public let modifiedTime: String?

    public init(id: String, name: String, size: Int64? = nil, createdTime: String? = nil, modifiedTime: String? = nil) {
        self.id = id
        self.name = name
        self.size = size
        self.createdTime = createdTime
        self.modifiedTime = modifiedTime
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        self.name = try container.decode(String.self, forKey: .name)
        if let sizeStr = try container.decodeIfPresent(String.self, forKey: .size) {
            self.size = Int64(sizeStr)
        } else {
            self.size = try container.decodeIfPresent(Int64.self, forKey: .size)
        }
        self.createdTime = try container.decodeIfPresent(String.self, forKey: .createdTime)
        self.modifiedTime = try container.decodeIfPresent(String.self, forKey: .modifiedTime)
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, size, createdTime, modifiedTime
    }
}

public struct DriveFolderStructure: Equatable, Sendable {
    public let rootFolderId: String
    public let backupFolderId: String
    public let excelFolderId: String
    public let pdfFolderId: String
    public let imagesFolderId: String
}

public enum GoogleDriveError: LocalizedError {
    case offline
    case unauthorized
    case quotaExceeded
    case fileNotFound
    case serverError(Int, String)
    case invalidResponse

    public var errorDescription: String? {
        switch self {
        case .offline:
            return "Không có kết nối Internet."
        case .unauthorized:
            return "Phiên đăng nhập Google đã hết hạn hoặc bị thu hồi. Vui lòng kết nối lại Gmail."
        case .quotaExceeded:
            return "Google Drive của bạn đã hết dung lượng trống. Vui lòng giải phóng dung lượng rồi thử lại."
        case .fileNotFound:
            return "Không tìm thấy tệp sao lưu trên Google Drive."
        case .serverError(let code, let msg):
            return "Lỗi Google Drive (mã \(code)): \(msg)"
        case .invalidResponse:
            return "Phản hồi từ Google Drive không hợp lệ."
        }
    }

    public var isTransientRetryable: Bool {
        switch self {
        case .offline: return true
        case .serverError(let code, _): return code >= 500 || code == 429
        default: return false
        }
    }
}

public protocol GoogleDriveClientProtocol: Sendable {
    func ensureFolderStructure() async throws -> DriveFolderStructure
    func uploadBackupFile(fileName: String, data: Data, folderId: String, existingFileId: String?) async throws -> DriveRemoteFile
    func listBackupFiles(inFolder folderId: String) async throws -> [DriveRemoteFile]
    func downloadFile(fileId: String) async throws -> Data
    func deleteFile(fileId: String) async throws
}

/// Kết nối trực tiếp với Google Drive REST API v3 (không qua backend trung gian).
public final class GoogleDriveService: GoogleDriveClientProtocol, @unchecked Sendable {
    private let tokenProvider: any GoogleAccessTokenProviding
    private let settingsRepo: SettingsRepository
    private let urlSession: URLSession

    public init(
        tokenProvider: any GoogleAccessTokenProviding,
        settingsRepo: SettingsRepository,
        urlSession: URLSession = .shared
    ) {
        self.tokenProvider = tokenProvider
        self.settingsRepo = settingsRepo
        self.urlSession = urlSession
    }

    /// Tạo hoặc tái sử dụng cấu trúc thư mục:
    /// `Sổ Hụi/` -> `Backup/`, `Excel/`, `PDF/`, `Images/`
    public func ensureFolderStructure() async throws -> DriveFolderStructure {
        let token = try await tokenProvider.validAccessToken()

        let rootId = try await resolveOrCreateFolder(
            name: "Sổ Hụi",
            parentId: nil,
            cacheKey: AppSettingKey.driveRootFolderId,
            token: token
        )
        let backupId = try await resolveOrCreateFolder(
            name: "Backup",
            parentId: rootId,
            cacheKey: AppSettingKey.driveBackupFolderId,
            token: token
        )
        let excelId = try await resolveOrCreateFolder(
            name: "Excel",
            parentId: rootId,
            cacheKey: AppSettingKey.driveExcelFolderId,
            token: token
        )
        let pdfId = try await resolveOrCreateFolder(
            name: "PDF",
            parentId: rootId,
            cacheKey: AppSettingKey.drivePDFFolderId,
            token: token
        )
        let imagesId = try await resolveOrCreateFolder(
            name: "Images",
            parentId: rootId,
            cacheKey: AppSettingKey.driveImagesFolderId,
            token: token
        )

        return DriveFolderStructure(
            rootFolderId: rootId,
            backupFolderId: backupId,
            excelFolderId: excelId,
            pdfFolderId: pdfId,
            imagesFolderId: imagesId
        )
    }

    public func uploadBackupFile(
        fileName: String,
        data: Data,
        folderId: String,
        existingFileId: String? = nil
    ) async throws -> DriveRemoteFile {
        let token = try await tokenProvider.validAccessToken()
        let boundary = "SoHuiBoundary-\(UUID().uuidString)"

        var metadataDict: [String: Any] = [
            "name": fileName,
            "mimeType": "application/octet-stream"
        ]
        if existingFileId == nil {
            metadataDict["parents"] = [folderId]
        }
        let metadataJSON = try JSONSerialization.data(withJSONObject: metadataDict)

        var body = Data()
        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data("Content-Type: application/json; charset=UTF-8\r\n\r\n".utf8))
        body.append(metadataJSON)
        body.append(Data("\r\n--\(boundary)\r\n".utf8))
        body.append(Data("Content-Type: application/octet-stream\r\n\r\n".utf8))
        body.append(data)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))

        let endpoint: String
        let method: String
        if let existingFileId {
            endpoint = "https://www.googleapis.com/upload/drive/v3/files/\(existingFileId)?uploadType=multipart&fields=id,name,size,createdTime,modifiedTime"
            method = "PATCH"
        } else {
            endpoint = "https://www.googleapis.com/upload/drive/v3/files?uploadType=multipart&fields=id,name,size,createdTime,modifiedTime"
            method = "POST"
        }

        var request = URLRequest(url: URL(string: endpoint)!)
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("multipart/related; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        request.timeoutInterval = 90

        let responseData = try await performRequest(request)
        return try JSONDecoder().decode(DriveRemoteFile.self, from: responseData)
    }

    public func listBackupFiles(inFolder folderId: String) async throws -> [DriveRemoteFile] {
        let token = try await tokenProvider.validAccessToken()
        let query = "'\(folderId)' in parents and trashed = false"
        var comps = URLComponents(string: "https://www.googleapis.com/drive/v3/files")!
        comps.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "orderBy", value: "modifiedTime desc"),
            URLQueryItem(name: "pageSize", value: "200"),
            URLQueryItem(name: "fields", value: "files(id,name,size,createdTime,modifiedTime)")
        ]

        var request = URLRequest(url: comps.url!)
        request.httpMethod = "GET"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let responseData = try await performRequest(request)
        struct FileListResponse: Decodable {
            let files: [DriveRemoteFile]
        }
        return try JSONDecoder().decode(FileListResponse.self, from: responseData).files
    }

    public func downloadFile(fileId: String) async throws -> Data {
        let token = try await tokenProvider.validAccessToken()
        let url = URL(string: "https://www.googleapis.com/drive/v3/files/\(fileId)?alt=media")!
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 90
        return try await performRequest(request)
    }

    public func deleteFile(fileId: String) async throws {
        let token = try await tokenProvider.validAccessToken()
        let url = URL(string: "https://www.googleapis.com/drive/v3/files/\(fileId)")!
        var request = URLRequest(url: url)
        request.httpMethod = "DELETE"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        _ = try await performRequest(request)
    }

    // MARK: - Folder Helpers

    private func resolveOrCreateFolder(
        name: String,
        parentId: String?,
        cacheKey: String,
        token: String
    ) async throws -> String {
        if let cachedId = try? settingsRepo.getValue(forKey: cacheKey), !cachedId.isEmpty {
            if await folderExists(id: cachedId, token: token) {
                return cachedId
            }
        }

        // Tìm xem trên Drive đã có sẵn thư mục cùng tên chưa (tránh tạo trùng)
        let escapedName = name.replacingOccurrences(of: "'", with: "\\'")
        var query = "name = '\(escapedName)' and mimeType = 'application/vnd.google-apps.folder' and trashed = false"
        if let parentId {
            query += " and '\(parentId)' in parents"
        }

        var comps = URLComponents(string: "https://www.googleapis.com/drive/v3/files")!
        comps.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "pageSize", value: "5"),
            URLQueryItem(name: "fields", value: "files(id,name)")
        ]
        var findRequest = URLRequest(url: comps.url!)
        findRequest.httpMethod = "GET"
        findRequest.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        struct FolderListResponse: Decodable {
            let files: [DriveRemoteFile]
        }
        let findData = try await performRequest(findRequest)
        if let existing = try JSONDecoder().decode(FolderListResponse.self, from: findData).files.first {
            try? settingsRepo.setValue(existing.id, forKey: cacheKey)
            return existing.id
        }

        // Chưa có -> Tạo mới
        var payload: [String: Any] = [
            "name": name,
            "mimeType": "application/vnd.google-apps.folder"
        ]
        if let parentId {
            payload["parents"] = [parentId]
        }

        var createReq = URLRequest(url: URL(string: "https://www.googleapis.com/drive/v3/files?fields=id,name")!)
        createReq.httpMethod = "POST"
        createReq.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        createReq.setValue("application/json; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        createReq.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let createData = try await performRequest(createReq)
        let created = try JSONDecoder().decode(DriveRemoteFile.self, from: createData)
        try? settingsRepo.setValue(created.id, forKey: cacheKey)
        return created.id
    }

    private func folderExists(id: String, token: String) async -> Bool {
        guard let url = URL(string: "https://www.googleapis.com/drive/v3/files/\(id)?fields=id,trashed") else {
            return false
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        do {
            let data = try await performRequest(request)
            struct FolderMeta: Decodable {
                let id: String
                let trashed: Bool?
            }
            let meta = try JSONDecoder().decode(FolderMeta.self, from: data)
            return meta.trashed != true
        } catch {
            return false
        }
    }

    // MARK: - HTTP Execution & Error Mapping

    private func performRequest(_ request: URLRequest) async throws -> Data {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await urlSession.data(for: request)
        } catch let urlErr as URLError where urlErr.code == .notConnectedToInternet || urlErr.code == .networkConnectionLost || urlErr.code == .timedOut {
            throw GoogleDriveError.offline
        } catch {
            throw GoogleDriveError.offline
        }

        guard let http = response as? HTTPURLResponse else {
            throw GoogleDriveError.invalidResponse
        }

        switch http.statusCode {
        case 200...299:
            return data
        case 401:
            throw GoogleDriveError.unauthorized
        case 403:
            let bodyText = String(data: data, encoding: .utf8) ?? ""
            if bodyText.contains("storageQuotaExceeded") || bodyText.contains("quotaExceeded") {
                throw GoogleDriveError.quotaExceeded
            }
            throw GoogleDriveError.serverError(403, "Không đủ quyền truy cập tệp trên Drive.")
        case 404:
            throw GoogleDriveError.fileNotFound
        default:
            let bodyText = String(data: data, encoding: .utf8) ?? ""
            throw GoogleDriveError.serverError(http.statusCode, bodyText)
        }
    }
}
