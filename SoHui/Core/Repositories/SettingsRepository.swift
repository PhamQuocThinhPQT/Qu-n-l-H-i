import Foundation
import GRDB

public final class SettingsRepository: @unchecked Sendable {
    private let db: DatabaseService

    public init(db: DatabaseService) {
        self.db = db
    }

    public func getValue(forKey key: String) throws -> String? {
        try db.read { dbConn in
            try AppSetting.fetchOne(dbConn, key: key)?.value
        }
    }

    public func setValue(_ value: String, forKey key: String) throws {
        let setting = AppSetting(key: key, value: value, updatedAt: VietnamCalendar.nowISOTimestamp())
        try db.write(notifyBackup: false) { dbConn in
            try setting.save(dbConn)
        }
    }

    public func getBool(forKey key: String, defaultValue: Bool = false) -> Bool {
        guard let raw = try? getValue(forKey: key) else { return defaultValue }
        return raw == "1" || raw.lowercased() == "true"
    }

    public func setBool(_ value: Bool, forKey key: String) throws {
        try setValue(value ? "true" : "false", forKey: key)
    }

    public func getInt(forKey key: String, defaultValue: Int) -> Int {
        guard let raw = try? getValue(forKey: key), let intVal = Int(raw) else { return defaultValue }
        return intVal
    }

    public func setInt(_ value: Int, forKey key: String) throws {
        try setValue(String(value), forKey: key)
    }
}
