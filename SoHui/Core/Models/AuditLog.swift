import Foundation
import GRDB

public struct AuditLog: Codable, Identifiable, Equatable, Hashable, Sendable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "audit_logs"

    public var id: String
    public var entityType: String
    public var entityId: String
    public var action: AuditAction
    public var oldValue: String?
    public var newValue: String?
    public var createdAt: String

    public init(
        id: String = UUID().uuidString,
        entityType: String,
        entityId: String,
        action: AuditAction,
        oldValue: String? = nil,
        newValue: String? = nil,
        createdAt: String = VietnamCalendar.nowISOTimestamp()
    ) {
        self.id = id
        self.entityType = entityType
        self.entityId = entityId
        self.action = action
        self.oldValue = oldValue
        self.newValue = newValue
        self.createdAt = createdAt
    }

    public enum CodingKeys: String, CodingKey {
        case id
        case entityType = "entity_type"
        case entityId = "entity_id"
        case action
        case oldValue = "old_value"
        case newValue = "new_value"
        case createdAt = "created_at"
    }
}
