import Foundation
import GRDB

public struct HuiDraw: Codable, Identifiable, Equatable, Hashable, Sendable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "hui_draws"

    public var id: String
    public var groupId: String
    public var shareId: String
    public var periodId: String
    public var receivedAmount: Int64
    public var notes: String?
    public var createdAt: String
    public var updatedAt: String
    public var deletedAt: String?

    public init(
        id: String = UUID().uuidString,
        groupId: String,
        shareId: String,
        periodId: String,
        receivedAmount: Int64,
        notes: String? = nil,
        createdAt: String = VietnamCalendar.nowISOTimestamp(),
        updatedAt: String = VietnamCalendar.nowISOTimestamp(),
        deletedAt: String? = nil
    ) {
        self.id = id
        self.groupId = groupId
        self.shareId = shareId
        self.periodId = periodId
        self.receivedAmount = receivedAmount
        self.notes = notes
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
    }

    public enum CodingKeys: String, CodingKey {
        case id
        case groupId = "group_id"
        case shareId = "share_id"
        case periodId = "period_id"
        case receivedAmount = "received_amount"
        case notes
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case deletedAt = "deleted_at"
    }
}
