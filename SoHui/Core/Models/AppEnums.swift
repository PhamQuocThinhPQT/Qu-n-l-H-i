import Foundation
import SwiftUI

public enum HuiFrequencyType: String, Codable, CaseIterable, Identifiable, Sendable {
    case daily = "daily"
    case weekly = "weekly"
    case biweekly = "biweekly"
    case monthly = "monthly"
    case custom = "custom"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .daily: return "Hụi ngày"
        case .weekly: return "Hụi tuần"
        case .biweekly: return "Hụi nửa tháng"
        case .monthly: return "Hụi tháng"
        case .custom: return "Chu kỳ tùy chỉnh"
        }
    }

    public var defaultFrequencyValue: Int {
        switch self {
        case .daily: return 1
        case .weekly: return 7
        case .biweekly: return 15
        case .monthly: return 1
        case .custom: return 10
        }
    }

    public var shortLabel: String {
        switch self {
        case .daily: return "Hằng ngày"
        case .weekly: return "Hằng tuần"
        case .biweekly: return "Nửa tháng"
        case .monthly: return "Hằng tháng"
        case .custom: return "Tùy chỉnh"
        }
    }
}

public enum HuiGroupStatus: String, Codable, CaseIterable, Identifiable, Sendable {
    case active = "active"
    case completed = "completed"
    case archived = "archived"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .active: return "Đang hoạt động"
        case .completed: return "Đã kết thúc"
        case .archived: return "Đã lưu trữ"
        }
    }
}

public enum HuiPeriodStatus: String, Codable, CaseIterable, Sendable {
    case upcoming = "upcoming"
    case open = "open"
    case completed = "completed"

    public var displayName: String {
        switch self {
        case .upcoming: return "Sắp khui"
        case .open: return "Đang khui"
        case .completed: return "Đã khui"
        }
    }
}

public enum AmountDisplayStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case compact = "compact"
    case full = "full"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .compact: return "850k"
        case .full: return "850.000 đồng"
        }
    }
}

public enum AppThemeMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case system = "system"
    case light = "light"
    case dark = "dark"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .system: return "Theo hệ thống"
        case .light: return "Sáng"
        case .dark: return "Tối"
        }
    }

    public var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

public enum BackupRetentionPolicy: Int, Codable, CaseIterable, Identifiable, Sendable {
    case seven = 7
    case fifteen = 15
    case thirty = 30
    case ninety = 90

    public var id: Int { rawValue }

    public var displayName: String {
        "\(rawValue) bản"
    }
}

public enum AutoLockTimeout: Int, Codable, CaseIterable, Identifiable, Sendable {
    case immediate = 0
    case oneMinute = 60
    case fiveMinutes = 300
    case fifteenMinutes = 900

    public var id: Int { rawValue }

    public var displayName: String {
        switch self {
        case .immediate: return "Ngay khi thoát ứng dụng"
        case .oneMinute: return "Sau 1 phút"
        case .fiveMinutes: return "Sau 5 phút"
        case .fifteenMinutes: return "Sau 15 phút"
        }
    }
}

public enum BackupStatus: String, Codable, Sendable {
    case pending = "pending"
    case uploading = "uploading"
    case success = "success"
    case failed = "failed"

    public var displayName: String {
        switch self {
        case .pending: return "Chờ sao lưu"
        case .uploading: return "Đang tải lên"
        case .success: return "Đã sao lưu"
        case .failed: return "Sao lưu lỗi"
        }
    }
}

public enum AuditAction: String, Codable, Sendable {
    case create = "create"
    case update = "update"
    case delete = "delete"
    case restore = "restore"

    public var displayName: String {
        switch self {
        case .create: return "Thêm mới"
        case .update: return "Cập nhật"
        case .delete: return "Xóa"
        case .restore: return "Khôi phục"
        }
    }
}

public enum AppSettingKey {
    public static let themeMode = "theme_mode"
    public static let amountDisplayStyle = "amount_display_style"
    public static let demoDataEnabled = "demo_data_enabled"
    public static let autoBackupEnabled = "auto_backup_enabled"
    public static let wifiOnlyBackup = "wifi_only_backup"
    public static let backupRetentionCount = "backup_retention_count"
    public static let hasPendingBackup = "has_pending_backup"
    public static let lastBackupTimestamp = "last_backup_timestamp"
    public static let driveRootFolderId = "drive_root_folder_id"
    public static let driveBackupFolderId = "drive_backup_folder_id"
    public static let driveExcelFolderId = "drive_excel_folder_id"
    public static let drivePDFFolderId = "drive_pdf_folder_id"
    public static let driveImagesFolderId = "drive_images_folder_id"
    public static let faceIDEnabled = "face_id_enabled"
    public static let pinLockEnabled = "pin_lock_enabled"
    public static let autoLockTimeoutSeconds = "auto_lock_timeout_seconds"
    public static let reminderHour = "reminder_hour"
    public static let reminderMinute = "reminder_minute"
}
