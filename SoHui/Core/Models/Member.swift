import Foundation
import GRDB

public struct Member: Codable, Identifiable, Equatable, Hashable, Sendable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "members"

    public var id: String
    public var name: String
    public var nickname: String?
    public var phone: String?
    public var notes: String?
    public var createdAt: String
    public var updatedAt: String
    public var deletedAt: String?

    public init(
        id: String = UUID().uuidString,
        name: String,
        nickname: String? = nil,
        phone: String? = nil,
        notes: String? = nil,
        createdAt: String = VietnamCalendar.nowISOTimestamp(),
        updatedAt: String = VietnamCalendar.nowISOTimestamp(),
        deletedAt: String? = nil
    ) {
        self.id = id
        self.name = name
        self.nickname = nickname
        self.phone = phone
        self.notes = notes
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
    }

    public enum CodingKeys: String, CodingKey {
        case id
        case name
        case nickname
        case phone
        case notes
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case deletedAt = "deleted_at"
    }

    /// Tên hiển thị ưu tiên tên thường gọi nếu người dùng có nhập, ngược lại dùng họ tên.
    public var displayName: String {
        if let nickname = nickname?.trimmingCharacters(in: .whitespacesAndNewlines), !nickname.isEmpty {
            return nickname
        }
        return name
    }
}
