import SwiftUI

public struct DrawCellSelectionContext: Identifiable, Equatable {
    public let id: String
    public let group: HuiGroup
    public let row: HuiGridReportModel.ReportShareRow
    public let period: HuiGridReportModel.ReportPeriodColumn
    public let existingDraw: HuiGridReportModel.ReportDrawCell?

    public init(
        group: HuiGroup,
        row: HuiGridReportModel.ReportShareRow,
        period: HuiGridReportModel.ReportPeriodColumn,
        existingDraw: HuiGridReportModel.ReportDrawCell?
    ) {
        self.id = "\(row.shareId)_\(period.periodId)"
        self.group = group
        self.row = row
        self.period = period
        self.existingDraw = existingDraw
    }
}

/// Bottom Sheet nhập liệu khi người dùng chạm vào một ô trong Bảng theo dõi hụi.
public struct DrawEntrySheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var dependencies: AppDependencies
    public let context: DrawCellSelectionContext
    public let onSaved: () -> Void

    @State private var receivedAmount: Int64
    @State private var notes: String
    @State private var conflicts: [DrawConflict] = []
    @State private var showingConflictConfirm = false
    @State private var showingDeleteConfirm = false
    @State private var errorMessage: String?

    public init(
        dependencies: AppDependencies,
        context: DrawCellSelectionContext,
        onSaved: @escaping () -> Void
    ) {
        self.dependencies = dependencies
        self.context = context
        self.onSaved = onSaved
        self._receivedAmount = State(initialValue: context.existingDraw?.receivedAmount ?? context.group.amount)
        self._notes = State(initialValue: context.existingDraw?.notes ?? "")
    }

    public var body: some View {
        NavigationStack {
            Form {
                Section("Xác nhận ăn hụi") {
                    LabeledContent("Hụi viên", value: context.row.memberDisplayName)
                    LabeledContent("Phần hụi", value: String(format: "%02d", context.row.orderNumber))
                    LabeledContent("Kỳ hụi", value: String(format: "%02d", context.period.periodNumber))
                    LabeledContent("Ngày khui", value: VietnamCalendar.formatFullSlash(context.period.openingDateISO))
                }

                Section("Số tiền ăn hụi") {
                    VNDTextField("Nhập số tiền ăn", amount: $receivedAmount)
                    TextField("Ghi chú (không bắt buộc)", text: $notes, axis: .vertical)
                        .lineLimit(2...4)
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .foregroundColor(.red)
                    }
                }

                Section {
                    PrimaryButton("Lưu") {
                        attemptSave(replaceConflicts: false)
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)

                    if context.existingDraw != nil {
                        Button(role: .destructive) {
                            showingDeleteConfirm = true
                        } label: {
                            HStack {
                                Spacer()
                                Label("Xóa dấu ăn hụi", systemImage: "trash")
                                    .fontWeight(.semibold)
                                Spacer()
                            }
                        }
                    }
                }
            }
            .navigationTitle(context.existingDraw == nil ? "Ghi nhận ăn hụi" : "Sửa thông tin ăn hụi")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Hủy") { dismiss() }
                }
            }
            .presentationDetents([.medium, .large])
            .alert("Xác nhận thay đổi dữ liệu cũ", isPresented: $showingConflictConfirm) {
                Button("Xác nhận ghi đè", role: .destructive) {
                    attemptSave(replaceConflicts: true)
                }
                Button("Hủy", role: .cancel) {}
            } message: {
                Text(conflictDialogMessage)
            }
            .confirmationDialog(
                "Xóa dấu ăn hụi này?",
                isPresented: $showingDeleteConfirm,
                titleVisibility: .visible
            ) {
                Button("Xóa dấu ăn hụi", role: .destructive) {
                    deleteExistingDraw()
                }
                Button("Hủy", role: .cancel) {}
            } message: {
                Text("Ô này sẽ trở về trạng thái trống. Bạn vẫn có thể hoàn tác trong Lịch sử thay đổi.")
            }
        }
    }

    private var conflictDialogMessage: String {
        let details = conflicts.map(\.message).joined(separator: "\n")
        return "\(details)\n\nNếu tiếp tục, dữ liệu ăn hụi cũ xung đột sẽ bị thay thế (có thể hoàn tác trong Lịch sử)."
    }

    private func attemptSave(replaceConflicts: Bool) {
        guard receivedAmount > 0 else {
            errorMessage = "Số tiền ăn hụi phải lớn hơn 0 đồng."
            return
        }

        do {
            _ = try dependencies.huiDrawService.saveDraw(
                groupId: context.group.id,
                shareId: context.row.shareId,
                periodId: context.period.periodId,
                receivedAmount: receivedAmount,
                notes: notes,
                editingDrawId: context.existingDraw?.drawId,
                replaceConflicts: replaceConflicts
            )
            SoHuiTheme.triggerSuccessHaptic()
            dependencies.preferences.showToast("Đã lưu: \(CurrencyFormatter.formatGridCell(receivedAmount, style: dependencies.preferences.amountDisplayStyle))")
            onSaved()
            dismiss()
        } catch HuiDrawServiceError.conflictDetected(let detected) {
            self.conflicts = detected
            self.showingConflictConfirm = true
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func deleteExistingDraw() {
        guard let existing = context.existingDraw else { return }
        do {
            try dependencies.huiDrawService.deleteDraw(drawId: existing.drawId)
            dependencies.preferences.showToast("Đã xóa dấu ăn hụi", style: .info)
            onSaved()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
