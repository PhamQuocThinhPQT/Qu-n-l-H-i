import Foundation
import GRDB

public struct HuiGroup: Codable, Identifiable, Equatable, Hashable, Sendable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "hui_groups"

    public var id: String
    public var name: String
    public var amount: Int64
    public var frequencyType: HuiFrequencyType
    public var frequencyValue: Int
    public var startDate: String
    public var endDate: String
    public var totalShares: Int
    public var totalPeriods: Int
    public var status: HuiGroupStatus
    public var allowMultipleDrawsPerShare: Bool
    public var allowMultipleDrawsPerPeriod: Bool
    public var reminderEnabled: Bool
    public var reminderDaysBefore: Int
    public var notes: String?
    public var createdAt: String
    public var updatedAt: String
    public var deletedAt: String?

    public init(
        id: String = UUID().uuidString,
        name: String,
        amount: Int64,
        frequencyType: HuiFrequencyType,
        frequencyValue: Int = 1,
        startDate: String,
        endDate: String,
        totalShares: Int,
        totalPeriods: Int,
        status: HuiGroupStatus = .active,
        allowMultipleDrawsPerShare: Bool = false,
        allowMultipleDrawsPerPeriod: Bool = false,
        reminderEnabled: Bool = true,
        reminderDaysBefore: Int = 1,
        notes: String? = nil,
        createdAt: String = VietnamCalendar.nowISOTimestamp(),
        updatedAt: String = VietnamCalendar.nowISOTimestamp(),
        deletedAt: String? = nil
    ) {
        self.id = id
        self.name = name
        self.amount = amount
        self.frequencyType = frequencyType
        self.frequencyValue = frequencyValue
        self.startDate = startDate
        self.endDate = endDate
        self.totalShares = totalShares
        self.totalPeriods = totalPeriods
        self.status = status
        self.allowMultipleDrawsPerShare = allowMultipleDrawsPerShare
        self.allowMultipleDrawsPerPeriod = allowMultipleDrawsPerPeriod
        self.reminderEnabled = reminderEnabled
        self.reminderDaysBefore = reminderDaysBefore
        self.notes = notes
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
    }

    public enum CodingKeys: String, CodingKey {
        case id
        case name
        case amount
        case frequencyType = "frequency_type"
        case frequencyValue = "frequency_value"
        case startDate = "start_date"
        case endDate = "end_date"
        case totalShares = "total_shares"
        case totalPeriods = "total_periods"
        case status
        case allowMultipleDrawsPerShare = "allow_multiple_draws_per_share"
        case allowMultipleDrawsPerPeriod = "allow_multiple_draws_per_period"
        case reminderEnabled = "reminder_enabled"
        case reminderDaysBefore = "reminder_days_before"
        case notes
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case deletedAt = "deleted_at"
    }

    public var frequencyDescription: String {
        switch frequencyType {
        case .custom:
            return "Mỗi \(frequencyValue) ngày"
        default:
            return frequencyType.displayName
        }
    }
}
