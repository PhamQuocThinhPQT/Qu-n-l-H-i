import Foundation

/// Sinh và tính toán lịch khui hụi theo lịch Gregorian múi giờ Việt Nam.
/// Đảm bảo quy tắc hụi tháng: giữ nguyên ngày gốc (anchor day), nếu tháng ngắn hơn (28/29/30)
/// thì lùi về ngày cuối tháng đó nhưng KHÔNG làm trượt ngày gốc ở các tháng 31 ngày tiếp theo.
public final class HuiScheduleService: Sendable {
    public init() {}

    public func generateOpeningDates(
        startDateISO: String,
        frequencyType: HuiFrequencyType,
        frequencyValue: Int,
        totalPeriods: Int
    ) -> [String] {
        guard totalPeriods > 0, let startDate = VietnamCalendar.date(fromISODate: startDateISO) else {
            return []
        }

        let cal = VietnamCalendar.calendar
        let anchor = VietnamCalendar.components(of: startDate)
        let step = max(1, frequencyValue)
        var results: [String] = []
        results.reserveCapacity(totalPeriods)

        for index in 0..<totalPeriods {
            let date: Date
            switch frequencyType {
            case .daily:
                date = cal.date(byAdding: .day, value: index * step, to: startDate) ?? startDate
            case .weekly:
                date = cal.date(byAdding: .day, value: index * 7 * step, to: startDate) ?? startDate
            case .biweekly:
                // Nửa tháng mặc định 15 ngày/kỳ (hoặc bội số theo step)
                date = cal.date(byAdding: .day, value: index * 15 * step, to: startDate) ?? startDate
            case .custom:
                date = cal.date(byAdding: .day, value: index * step, to: startDate) ?? startDate
            case .monthly:
                // Tính tháng đích tuyệt đối từ năm/tháng ban đầu để tránh trôi ngày gốc
                let totalMonths = (anchor.month - 1) + (index * step)
                let targetYear = anchor.year + (totalMonths / 12)
                let targetMonth = (totalMonths % 12) + 1
                let maxDayInMonth = VietnamCalendar.numberOfDaysInMonth(year: targetYear, month: targetMonth)
                let targetDay = min(anchor.day, maxDayInMonth)
                date = VietnamCalendar.makeDate(year: targetYear, month: targetMonth, day: targetDay) ?? startDate
            }
            results.append(VietnamCalendar.isoDate(from: date))
        }

        return results
    }

    public func computeEndDate(
        startDateISO: String,
        frequencyType: HuiFrequencyType,
        frequencyValue: Int,
        totalPeriods: Int
    ) -> String {
        generateOpeningDates(
            startDateISO: startDateISO,
            frequencyType: frequencyType,
            frequencyValue: frequencyValue,
            totalPeriods: totalPeriods
        ).last ?? startDateISO
    }

    public func nextOpeningDate(in periods: [HuiPeriod], fromISODate todayISO: String = VietnamCalendar.todayISODate()) -> HuiPeriod? {
        periods
            .filter { $0.openingDate >= todayISO }
            .sorted {
                if $0.openingDate != $1.openingDate {
                    return $0.openingDate < $1.openingDate
                }
                return $0.periodNumber < $1.periodNumber
            }
            .first
    }
}
