import SwiftUI

/// Cho phép xem và chỉnh sửa ngày khui của từng kỳ trong trường hợp thay đổi lịch thực tế.
public struct PeriodScheduleEditorView: View {
    @ObservedObject private var dependencies: AppDependencies
    public let groupId: String

    @State private var periods: [HuiPeriod] = []
    @State private var selectedPeriod: HuiPeriod?
    @State private var pickedDate: Date = Date()
    @State private var errorMessage: String?

    public init(dependencies: AppDependencies, groupId: String) {
        self.dependencies = dependencies
        self.groupId = groupId
    }

    public var body: some View {
        List {
            if let errorMessage {
                Text(errorMessage).foregroundColor(.red)
            }

            ForEach(periods) { period in
                Button {
                    selectedPeriod = period
                    pickedDate = VietnamCalendar.date(fromISODate: period.openingDate) ?? Date()
                } label: {
                    HStack {
                        Text("Kỳ \(period.periodNumber)")
                            .font(.headline)
                            .foregroundColor(.primary)
                        Spacer()
                        Text(VietnamCalendar.formatFullSlash(period.openingDate))
                            .font(.body)
                            .foregroundColor(SoHuiTheme.primaryGreen)
                        Image(systemName: "calendar")
                            .foregroundColor(.secondary)
                    }
                }
            }
        }
        .navigationTitle("Lịch khui các kỳ")
        .onAppear(perform: reload)
        .sheet(item: $selectedPeriod) { period in
            NavigationStack {
                Form {
                    DatePicker("Ngày khui kỳ \(period.periodNumber)", selection: $pickedDate, displayedComponents: .date)
                        .datePickerStyle(.graphical)
                        .environment(\.locale, Locale(identifier: "vi_VN"))
                }
                .navigationTitle("Đổi ngày khui")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Hủy") { selectedPeriod = nil }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Lưu") {
                            saveDate(for: period)
                        }
                        .fontWeight(.semibold)
                    }
                }
            }
            .presentationDetents([.medium, .large])
        }
    }

    private func reload() {
        do {
            periods = try dependencies.huiPeriodRepository.fetchPeriods(groupId: groupId)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func saveDate(for period: HuiPeriod) {
        let iso = VietnamCalendar.isoDate(from: pickedDate)
        do {
            try dependencies.huiGroupService.updatePeriodOpeningDate(periodId: period.id, newDateISO: iso)
            selectedPeriod = nil
            reload()
            Task { await dependencies.notificationService.rescheduleUpcomingNotifications() }
            dependencies.preferences.showToast("Đã cập nhật ngày khui kỳ \(period.periodNumber)")
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
