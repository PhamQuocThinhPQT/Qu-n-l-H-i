import Foundation

/// Xử lý ngày tháng theo lịch Gregorian chuẩn múi giờ Việt Nam (Asia/Ho_Chi_Minh).
/// Toàn bộ ngày khui lưu trong SQLite dưới dạng chuỗi ISO `yyyy-MM-dd` để tránh sai lệch múi giờ.
public enum VietnamCalendar {
    public static let timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? TimeZone(secondsFromGMT: 7 * 3600)!

    public static var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        cal.locale = Locale(identifier: "vi_VN")
        return cal
    }

    private static let isoFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = timeZone
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private static let shortDayMonthFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = timeZone
        f.locale = Locale(identifier: "vi_VN")
        f.dateFormat = "dd/MM"
        return f
    }()

    private static let fullDateSlashFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = timeZone
        f.locale = Locale(identifier: "vi_VN")
        f.dateFormat = "dd/MM/yyyy"
        return f
    }()

    private static let isoTimestampFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.timeZone = timeZone
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    public static func todayISODate(now: Date = Date()) -> String {
        isoFormatter.string(from: startOfDay(for: now))
    }

    public static func nowISOTimestamp(now: Date = Date()) -> String {
        isoTimestampFormatter.string(from: now)
    }

    public static func startOfDay(for date: Date) -> Date {
        calendar.startOfDay(for: date)
    }

    public static func date(fromISODate iso: String) -> Date? {
        isoFormatter.date(from: iso)
    }

    public static func isoDate(from date: Date) -> String {
        isoFormatter.string(from: startOfDay(for: date))
    }

    public static func makeDate(year: Int, month: Int, day: Int) -> Date? {
        var comps = DateComponents()
        comps.calendar = calendar
        comps.timeZone = timeZone
        comps.year = year
        comps.month = month
        comps.day = day
        return calendar.date(from: comps)
    }

    public static func components(of date: Date) -> (year: Int, month: Int, day: Int) {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return (c.year ?? 2026, c.month ?? 1, c.day ?? 1)
    }

    public static func year(ofISODate iso: String) -> Int {
        guard let d = date(fromISODate: iso) else { return 0 }
        return calendar.component(.year, from: d)
    }

    /// Số ngày thực tế của tháng/năm (xử lý chuẩn 28, 29 năm nhuận, 30, 31 ngày).
    public static func numberOfDaysInMonth(year: Int, month: Int) -> Int {
        guard let date = makeDate(year: year, month: month, day: 1),
              let range = calendar.range(of: .day, in: .month, for: date) else {
            return 30
        }
        return range.count
    }

    public static func isLeapYear(_ year: Int) -> Bool {
        (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0)
    }

    /// Hiển thị ngắn trên header cột kỳ: "20/10"
    public static func formatDayMonth(_ isoDate: String) -> String {
        guard let d = date(fromISODate: isoDate) else { return isoDate }
        return shortDayMonthFormatter.string(from: d)
    }

    /// Hiển thị đầy đủ dạng "20/10/2026"
    public static func formatFullSlash(_ isoDate: String) -> String {
        guard let d = date(fromISODate: isoDate) else { return isoDate }
        return fullDateSlashFormatter.string(from: d)
    }

    /// Hiển thị kiểu tiếng Việt trang trọng trên tiêu đề bảng: "20 tháng 10 năm 2026"
    public static func formatVietnameseLong(_ isoDate: String) -> String {
        guard let d = date(fromISODate: isoDate) else { return isoDate }
        let c = components(of: d)
        return "\(c.day) tháng \(c.month) năm \(c.year)"
    }

    /// Hiển thị timestamp cho màn hình lịch sử / sao lưu: "05/12/2026 14:30"
    public static func formatDisplayTimestamp(_ isoTimestamp: String) -> String {
        guard let date = isoTimestampFormatter.date(from: isoTimestamp)
                ?? ISO8601DateFormatter().date(from: isoTimestamp) else {
            return isoTimestamp
        }
        let f = DateFormatter()
        f.calendar = calendar
        f.timeZone = timeZone
        f.locale = Locale(identifier: "vi_VN")
        f.dateFormat = "dd/MM/yyyy HH:mm"
        return f.string(from: date)
    }

    public static func daysBetween(fromISODate startISO: String, toISODate endISO: String) -> Int? {
        guard let s = date(fromISODate: startISO),
              let e = date(fromISODate: endISO) else { return nil }
        return calendar.dateComponents([.day], from: s, to: e).day
    }
}
