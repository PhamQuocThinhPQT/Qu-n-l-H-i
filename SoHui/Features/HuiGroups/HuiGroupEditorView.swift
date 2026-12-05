import SwiftUI

public struct HuiGroupEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var viewModel: HuiGroupEditorViewModel
    private let onSaved: ((HuiGroup) -> Void)?

    public init(
        dependencies: AppDependencies,
        editingGroup: HuiGroup?,
        onSaved: ((HuiGroup) -> Void)? = nil
    ) {
        self._viewModel = StateObject(wrappedValue: HuiGroupEditorViewModel(dependencies: dependencies, editingGroup: editingGroup))
        self.onSaved = onSaved
    }

    public var body: some View {
        NavigationStack {
            Form {
                Section("Thông tin dây hụi") {
                    TextField("Tên dây hụi (VD: Hụi tháng 1 triệu)", text: $viewModel.name)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Số tiền một phần hụi")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        VNDTextField("Nhập số tiền", amount: $viewModel.amount)
                    }

                    Picker("Loại chu kỳ khui", selection: $viewModel.frequencyType) {
                        ForEach(HuiFrequencyType.allCases) { type in
                            Text(type.displayName).tag(type)
                        }
                    }

                    if viewModel.frequencyType == .custom {
                        Stepper("Mỗi \(viewModel.frequencyValue) ngày", value: $viewModel.frequencyValue, in: 1...365)
                    }

                    Stepper("Số kỳ hụi: \(viewModel.totalPeriods) kỳ", value: $viewModel.totalPeriods, in: 1...500)

                    DatePicker("Ngày bắt đầu", selection: $viewModel.startDate, displayedComponents: .date)
                        .environment(\.locale, Locale(identifier: "vi_VN"))

                    HStack {
                        Text("Ngày kết thúc dự kiến")
                            .foregroundColor(.secondary)
                        Spacer()
                        Text(viewModel.previewEndDateFormatted)
                            .fontWeight(.semibold)
                    }
                }

                if viewModel.editingGroup != nil {
                    Section("Trạng thái") {
                        Picker("Trạng thái dây hụi", selection: $viewModel.status) {
                            ForEach(HuiGroupStatus.allCases) { status in
                                Text(status.displayName).tag(status)
                            }
                        }
                    }
                } else {
                    Section {
                        TextEditor(text: $viewModel.initialSharesText)
                            .frame(minHeight: 110)
                        Text("Có thể nhập mỗi dòng một tên hoặc kèm số phần (VD: \"Bé Yến - 4\", \"Chị Hồng x2\"). Bạn cũng có thể thêm sau khi tạo dây.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    } header: {
                        Text("Thêm nhanh danh sách phần (không bắt buộc)")
                    }
                }

                Section("Quy tắc & Nhắc lịch khui") {
                    Toggle("Cho phép 1 phần ăn nhiều lần", isOn: $viewModel.allowMultipleDrawsPerShare)
                    Toggle("Cho phép 1 kỳ nhiều phần cùng ăn", isOn: $viewModel.allowMultipleDrawsPerPeriod)
                    Toggle("Nhắc trước ngày khui", isOn: $viewModel.reminderEnabled)
                    if viewModel.reminderEnabled {
                        Picker("Thời điểm nhắc", selection: $viewModel.reminderDaysBefore) {
                            Text("Đúng ngày khui").tag(0)
                            Text("Trước 1 ngày").tag(1)
                            Text("Trước 3 ngày").tag(3)
                        }
                    }
                }

                Section("Ghi chú") {
                    TextField("Ghi chú thêm (không bắt buộc)", text: $viewModel.notes, axis: .vertical)
                        .lineLimit(2...5)
                }

                if let error = viewModel.errorMessage {
                    Section {
                        Text(error)
                            .foregroundColor(.red)
                    }
                }
            }
            .navigationTitle(viewModel.editingGroup == nil ? "Tạo dây hụi mới" : "Sửa dây hụi")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Hủy") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Lưu") {
                        if let saved = viewModel.save() {
                            dismiss()
                            onSaved?(saved)
                        }
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }
}
