import Foundation
import GRDB

public struct HuiPeriod: Codable, Identifiable, Equatable, Hashable, Sendable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "hui_periods"

    public var id: String
    public var groupId: String
    public var periodNumber: Int
    public var openingDate: String
    public var status: HuiPeriodStatus
    public var notes: String?
    public var createdAt: String
    public var updatedAt: String

    public init(
        id: String = UUID().uuidString,
        groupId: String,
        periodNumber: Int,
        openingDate: String,
        status: HuiPeriodStatus = .upcoming,
        notes: String? = nil,
        createdAt: String = VietnamCalendar.nowISOTimestamp(),
        updatedAt: String = VietnamCalendar.nowISOTimestamp()
    ) {
        self.id = id
        self.groupId = groupId
        self.periodNumber = periodNumber
        self.openingDate = openingDate
        self.status = status
        self.notes = notes
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public enum CodingKeys: String, CodingKey {
        case id
        case groupId = "group_id"
        case periodNumber = "period_number"
        case openingDate = "opening_date"
        case status
        case notes
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }
}
