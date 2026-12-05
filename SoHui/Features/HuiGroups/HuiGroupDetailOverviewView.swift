import SwiftUI

/// Màn hình chi tiết dây hụi (Giai đoạn 2):
/// - Hiển thị thông tin dây, phần hụi, lịch khui.
/// - Liên kết trực tiếp đến Thêm nhanh phần hụi, Kéo thả sắp xếp phần, Chỉnh sửa lịch khui từng kỳ, và Bảng theo dõi (sẽ nâng cấp lên lưới sticky full ở Giai đoạn 3).
public struct HuiGroupDetailOverviewView: View {
    @ObservedObject private var dependencies: AppDependencies
    @ObservedObject private var preferences: AppPreferences

    @State private var group: HuiGroup
    @State private var shares: [GroupShareDetail] = []
    @State private var reportModel: HuiGridReportModel?
    @State private var showingQuickAddShares = false
    @State private var showingReorderShares = false
    @State private var showingEditGroup = false
    @State private var errorMessage: String?

    public init(dependencies: AppDependencies, group: HuiGroup) {
        self.dependencies = dependencies
        self.preferences = dependencies.preferences
        self._group = State(initialValue: group)
    }

    public var body: some View {
        List {
            Section("Thông tin chung") {
                LabeledContent("Số tiền phần", value: CurrencyFormatter.formatFull(group.amount))
                LabeledContent("Chu kỳ", value: group.frequencyDescription)
                LabeledContent("Số phần / Số kỳ", value: "\(shares.count) phần • \(group.totalPeriods) kỳ")
                LabeledContent("Thời gian", value: "\(VietnamCalendar.formatFullSlash(group.startDate)) – \(VietnamCalendar.formatFullSlash(group.endDate))")
                LabeledContent("Trạng thái", value: group.status.displayName)
                if let notes = group.notes, !notes.isEmpty {
                    LabeledContent("Ghi chú", value: notes)
                }
            }

            Section("Thao tác quản lý") {
                NavigationLink {
                    PeriodScheduleEditorView(dependencies: dependencies, groupId: group.id)
                } label: {
                    Label("Xem & sửa lịch khui (\(group.totalPeriods) kỳ)", systemImage: "calendar")
                }

                Button {
                    showingQuickAddShares = true
                } label: {
                    Label("Thêm nhanh hụi viên / phần hụi", systemImage: "person.badge.plus")
                }

                if !shares.isEmpty {
                    Button {
                        showingReorderShares = true
                    } label: {
                        Label("Kéo thả sắp xếp thứ tự phần", systemImage: "arrow.up.arrow.down")
                    }
                }
            }

            if let report = reportModel, !report.rows.isEmpty {
                Section("Xem nhanh bảng theo dõi (\(report.rows.count) phần × \(report.periods.count) kỳ)") {
                    ScrollView(.horizontal, showsIndicators: true) {
                        VStack(alignment: .leading, spacing: 0) {
                            HStack(spacing: 0) {
                                Text("TT").bold().frame(width: 38, alignment: .center)
                                Text("Tên").bold().frame(width: 120, alignment: .leading)
                                ForEach(report.periods.prefix(12)) { col in
                                    VStack(spacing: 2) {
                                        Text("\(col.periodNumber)").bold()
                                        Text(col.dayMonthLabel).font(.caption2)
                                    }
                                    .frame(width: 78, alignment: .center)
                                }
                            }
                            .padding(.vertical, 6)
                            .background(Color.secondary.opacity(0.12))

                            ForEach(report.rows) { row in
                                HStack(spacing: 0) {
                                    Text("\(row.orderNumber)").frame(width: 38, alignment: .center)
                                    Text(row.memberDisplayName).lineLimit(1).frame(width: 120, alignment: .leading)
                                    ForEach(report.periods.prefix(12)) { col in
                                        let cellText = row.primaryDraw(forPeriodId: col.periodId)
                                            .map { CurrencyFormatter.formatGridCell($0.receivedAmount, style: preferences.amountDisplayStyle) } ?? ""
                                        Text(cellText)
                                            .font(.caption)
                                            .frame(width: 78, alignment: .center)
                                    }
                                }
                                .padding(.vertical, 5)
                                Divider()
                            }
                        }
                    }
                }
            }

            Section("Danh sách các phần hụi (\(shares.count))") {
                if shares.isEmpty {
                    Text("Chưa có phần hụi nào. Bấm \"Thêm nhanh hụi viên / phần hụi\" ở trên.")
                        .foregroundColor(.secondary)
                } else {
                    ForEach(Array(shares.enumerated()), id: \.element.id) { index, item in
                        HStack {
                            Text("\(index + 1).")
                                .foregroundColor(.secondary)
                                .frame(width: 32, alignment: .leading)
                            Text(item.member.displayName)
                                .fontWeight(.medium)
                            Spacer()
                            Text("Phần #\(item.share.shareNumber)")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        .swipeActions(edge: .trailing) {
                            Button("Xóa phần", role: .destructive) {
                                removeShare(item.share.id)
                            }
                        }
                    }
                }
            }

            if let errorMessage {
                Section {
                    Text(errorMessage).foregroundColor(.red)
                }
            }
        }
        .navigationTitle(group.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Sửa") {
                    showingEditGroup = true
                }
            }
        }
        .onAppear(perform: reload)
        .sheet(isPresented: $showingQuickAddShares, onDismiss: reload) {
            QuickAddSharesSheet(dependencies: dependencies, groupId: group.id)
        }
        .sheet(isPresented: $showingReorderShares, onDismiss: reload) {
            ReorderSharesView(dependencies: dependencies, groupId: group.id)
        }
        .sheet(isPresented: $showingEditGroup, onDismiss: reload) {
            HuiGroupEditorView(dependencies: dependencies, editingGroup: group) { updated in
                group = updated
            }
        }
    }

    private func reload() {
        do {
            if let latest = try dependencies.huiGroupRepository.fetchById(group.id) {
                group = latest
            }
            shares = try dependencies.memberService.fetchGroupSharesWithMembers(groupId: group.id)
            reportModel = try dependencies.huiGroupService.buildReportModel(groupId: group.id)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func removeShare(_ shareId: String) {
        do {
            try dependencies.memberService.removeShare(shareId: shareId)
            reload()
            dependencies.preferences.showToast("Đã xóa phần hụi", style: .info)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
