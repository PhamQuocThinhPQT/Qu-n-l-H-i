import Foundation

/// Sinh tên file xuất báo cáo an toàn theo quy chuẩn:
/// `SoHui_1000000_2026-12-05.xlsx` / `.pdf` / `.png`
public enum SafeFileNamer {
    public static func makeExportFileName(
        amount: Int64,
        date: Date = Date(),
        fileExtension: String,
        suffix: String? = nil
    ) -> String {
        let isoDate = VietnamCalendar.todayISODate(now: date)
        let ext = sanitizeComponent(fileExtension.lowercased().replacingOccurrences(of: ".", with: ""))
        if let suffix, !suffix.isEmpty {
            let cleanSuffix = sanitizeComponent(suffix)
            return "SoHui_\(amount)_\(isoDate)_\(cleanSuffix).\(ext)"
        }
        return "SoHui_\(amount)_\(isoDate).\(ext)"
    }

    public static func sanitizeComponent(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let scalars = raw.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }
        let cleaned = String(scalars)
            .replacingOccurrences(of: "__", with: "_")
            .trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        return cleaned.isEmpty ? "file" : cleaned
    }

    /// Đảm bảo không ghi đè file đã tồn tại nếu chưa có xác nhận: tự tăng hậu tố `_2`, `_3`...
    public static func uniqueFileURL(in directory: URL, fileName: String) -> URL {
        let baseURL = directory.appendingPathComponent(fileName)
        if !FileManager.default.fileExists(atPath: baseURL.path) {
            return baseURL
        }
        let stem = baseURL.deletingPathExtension().lastPathComponent
        let ext = baseURL.pathExtension
        var index = 2
        while true {
            let candidateName = ext.isEmpty ? "\(stem)_\(index)" : "\(stem)_\(index).\(ext)"
            let candidate = directory.appendingPathComponent(candidateName)
            if !FileManager.default.fileExists(atPath: candidate.path) {
                return candidate
            }
            index += 1
        }
    }
}
