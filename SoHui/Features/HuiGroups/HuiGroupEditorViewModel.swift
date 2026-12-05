import Foundation
import SwiftUI

@MainActor
public final class HuiGroupEditorViewModel: ObservableObject {
    @Published public var name: String
    @Published public var amount: Int64
    @Published public var frequencyType: HuiFrequencyType
    @Published public var frequencyValue: Int
    @Published public var startDate: Date
    @Published public var totalPeriods: Int
    @Published public var status: HuiGroupStatus
    @Published public var allowMultipleDrawsPerShare: Bool
    @Published public var allowMultipleDrawsPerPeriod: Bool
    @Published public var reminderEnabled: Bool
    @Published public var reminderDaysBefore: Int
    @Published public var notes: String

    // Danh sách phần ban đầu khi tạo mới
    @Published public var initialSharesText: String = ""
    @Published public var errorMessage: String?

    public let editingGroup: HuiGroup?
    private let dependencies: AppDependencies

    public init(dependencies: AppDependencies, editingGroup: HuiGroup?) {
        self.dependencies = dependencies
        self.editingGroup = editingGroup

        if let g = editingGroup {
            self.name = g.name
            self.amount = g.amount
            self.frequencyType = g.frequencyType
            self.frequencyValue = g.frequencyValue
            self.startDate = VietnamCalendar.date(fromISODate: g.startDate) ?? Date()
            self.totalPeriods = g.totalPeriods
            self.status = g.status
            self.allowMultipleDrawsPerShare = g.allowMultipleDrawsPerShare
            self.allowMultipleDrawsPerPeriod = g.allowMultipleDrawsPerPeriod
            self.reminderEnabled = g.reminderEnabled
            self.reminderDaysBefore = g.reminderDaysBefore
            self.notes = g.notes ?? ""
        } else {
            self.name = ""
            self.amount = 1_000_000
            self.frequencyType = .monthly
            self.frequencyValue = 1
            self.startDate = Date()
            self.totalPeriods = 12
            self.status = .active
            self.allowMultipleDrawsPerShare = false
            self.allowMultipleDrawsPerPeriod = false
            self.reminderEnabled = true
            self.reminderDaysBefore = 1
            self.notes = ""
        }
    }

    public var previewEndDateFormatted: String {
        let startISO = VietnamCalendar.isoDate(from: startDate)
        let endISO = dependencies.scheduleService.computeEndDate(
            startDateISO: startISO,
            frequencyType: frequencyType,
            frequencyValue: max(1, frequencyValue),
            totalPeriods: max(1, totalPeriods)
        )
        return VietnamCalendar.formatFullSlash(endISO)
    }

    public func save() -> HuiGroup? {
        let startISO = VietnamCalendar.isoDate(from: startDate)
        let freqVal = frequencyType == .custom ? max(1, frequencyValue) : 1

        do {
            if var existing = editingGroup {
                existing.name = name
                existing.amount = amount
                existing.frequencyType = frequencyType
                existing.frequencyValue = freqVal
                existing.startDate = startISO
                existing.totalPeriods = totalPeriods
                existing.status = status
                existing.allowMultipleDrawsPerShare = allowMultipleDrawsPerShare
                existing.allowMultipleDrawsPerPeriod = allowMultipleDrawsPerPeriod
                existing.reminderEnabled = reminderEnabled
                existing.reminderDaysBefore = reminderDaysBefore
                existing.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : notes

                let updated = try dependencies.huiGroupService.updateGroup(existing)
                Task { await dependencies.notificationService.rescheduleUpcomingNotifications() }
                dependencies.preferences.showToast("Đã cập nhật dây hụi")
                return updated
            } else {
                let parsedRows = dependencies.memberService.parseMultilineText(initialSharesText)
                let initialEntries = parsedRows.map {
                    ShareCreationEntry(memberName: $0.memberName, shareCount: $0.shareCount)
                }
                let created = try dependencies.huiGroupService.createGroup(
                    CreateHuiGroupInput(
                        name: name,
                        amount: amount,
                        frequencyType: frequencyType,
                        frequencyValue: freqVal,
                        startDateISO: startISO,
                        totalPeriods: totalPeriods,
                        allowMultipleDrawsPerShare: allowMultipleDrawsPerShare,
                        allowMultipleDrawsPerPeriod: allowMultipleDrawsPerPeriod,
                        reminderEnabled: reminderEnabled,
                        reminderDaysBefore: reminderDaysBefore,
                        notes: notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : notes,
                        initialShares: initialEntries
                    )
                )
                dependencies.preferences.showToast("Đã tạo dây hụi \"\(created.name)\"")
                Task { await dependencies.notificationService.rescheduleUpcomingNotifications() }
                return created
            }
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }
}
