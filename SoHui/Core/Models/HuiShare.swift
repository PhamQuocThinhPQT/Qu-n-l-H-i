import Foundation
import GRDB

public struct HuiShare: Codable, Identifiable, Equatable, Hashable, Sendable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "hui_shares"

    public var id: String
    public var groupId: String
    public var memberId: String
    public var shareNumber: Int
    public var displayOrder: Int
    public var notes: String?
    public var createdAt: String
    public var updatedAt: String

    public init(
        id: String = UUID().uuidString,
        groupId: String,
        memberId: String,
        shareNumber: Int,
        displayOrder: Int,
        notes: String? = nil,
        createdAt: String = VietnamCalendar.nowISOTimestamp(),
        updatedAt: String = VietnamCalendar.nowISOTimestamp()
    ) {
        self.id = id
        self.groupId = groupId
        self.memberId = memberId
        self.shareNumber = shareNumber
        self.displayOrder = displayOrder
        self.notes = notes
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public enum CodingKeys: String, CodingKey {
        case id
        case groupId = "group_id"
        case memberId = "member_id"
        case shareNumber = "share_number"
        case displayOrder = "display_order"
        case notes
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }
}
