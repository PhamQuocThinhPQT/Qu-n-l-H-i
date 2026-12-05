import Foundation
import GRDB

public struct AppSetting: Codable, Equatable, Sendable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "app_settings"

    public var key: String
    public var value: String
    public var updatedAt: String

    public init(
        key: String,
        value: String,
        updatedAt: String = VietnamCalendar.nowISOTimestamp()
    ) {
        self.key = key
        self.value = value
        self.updatedAt = updatedAt
    }

    public enum CodingKeys: String, CodingKey {
        case key
        case value
        case updatedAt = "updated_at"
    }
}
