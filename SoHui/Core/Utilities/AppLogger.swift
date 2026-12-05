import Foundation
import os

/// Logger nội bộ an toàn:
/// - Tuyệt đối không ghi tên hụi viên, số điện thoại, token hay số tiền nhạy cảm vào console/log.
/// - Giữ bộ đệm chẩn đoán ngắn chỉ ở bản `#if DEBUG` để hỗ trợ kiểm tra từ thiết bị thật.
public final class AppLogger: @unchecked Sendable {
    public static let shared = AppLogger()

    private let logger = Logger(subsystem: "com.personal.sohui", category: "SoHui")
    private let lock = NSLock()
    private var debugEntries: [String] = []

    private init() {}

    public func info(_ message: String) {
        #if DEBUG
        logger.info("\(message, privacy: .public)")
        appendDebugEntry(level: "INFO", message: message)
        #endif
    }

    public func warning(_ message: String) {
        #if DEBUG
        logger.warning("\(message, privacy: .public)")
        appendDebugEntry(level: "WARN", message: message)
        #else
        logger.warning("SoHui warning event")
        #endif
    }

    public func error(_ message: String) {
        #if DEBUG
        logger.error("\(message, privacy: .public)")
        appendDebugEntry(level: "ERROR", message: message)
        #else
        logger.error("SoHui error event")
        #endif
    }

    public func recentDebugLogs() -> [String] {
        #if DEBUG
        lock.lock()
        defer { lock.unlock() }
        return debugEntries
        #else
        return []
        #endif
    }

    public func clearDebugLogs() {
        #if DEBUG
        lock.lock()
        debugEntries.removeAll()
        lock.unlock()
        #endif
    }

    private func appendDebugEntry(level: String, message: String) {
        lock.lock()
        defer { lock.unlock() }
        let ts = VietnamCalendar.nowISOTimestamp()
        debugEntries.append("[\(ts)] [\(level)] \(message)")
        if debugEntries.count > 200 {
            debugEntries.removeFirst(debugEntries.count - 200)
        }
    }
}
