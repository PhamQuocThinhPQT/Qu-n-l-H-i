import SwiftUI

public struct HuiGroupsListView: View {
    @ObservedObject private var dependencies: AppDependencies
    @ObservedObject private var preferences: AppPreferences
    @StateObject private var viewModel: HuiGroupsListViewModel

    @State private var showingCreateSheet = false
    @State private var groupToEdit: HuiGroup?
    @State private var showingDeletedSheet = false
    @State private var selectedGroupForDetail: HuiGroup?
    @State private var groupToDelete: HuiGroup?
    @State private var groupToExport: HuiGroup?

    public init(dependencies: AppDependencies) {
        self.dependencies = dependencies
        self.preferences = dependencies.preferences
        self._viewModel = StateObject(wrappedValue: HuiGroupsListViewModel(dependencies: dependencies))
    }

    public var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Lọc trạng thái", selection: $viewModel.selectedFilter) {
                    ForEach(HuiGroupFilterTab.allCases) { tab in
                        Text(tab.title).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)

                if viewModel.filteredGroups.isEmpty {
                    EmptyStateView(
                        systemImage: "tray",
                        title: "Chưa có dây hụi nào",
                        message: viewModel.searchText.isEmpty
                            ? "Nhấn nút + ở góc trên để tạo dây hụi mới."
                            : "Không tìm thấy dây hụi phù hợp với từ khóa.",
                        actionTitle: viewModel.searchText.isEmpty ? "Tạo dây hụi mới" : nil
                    ) {
                        showingCreateSheet = true
                    }
                } else {
                    List {
                        ForEach(viewModel.filteredGroups) { group in
                            Button {
                                selectedGroupForDetail = group
                            } label: {
                                HuiGroupRowView(group: group, amountStyle: preferences.amountDisplayStyle)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                groupContextMenu(for: group)
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) {
                                    groupToDelete = group
                                } label: {
                                    Label("Xóa", systemImage: "trash")
                                }
                                Button {
                                    groupToEdit = group
                                } label: {
                                    Label("Sửa", systemImage: "pencil")
                                }
                                .tint(.orange)
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .background(SoHuiTheme.pageBackground)
            .navigationTitle("Dây hụi")
            .searchable(text: $viewModel.searchText, prompt: "Tìm theo tên dây hụi hoặc ghi chú")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if !viewModel.deletedGroups.isEmpty {
                        Button {
                            showingDeletedSheet = true
                        } label: {
                            Label("Đã xóa (\(viewModel.deletedGroups.count))", systemImage: "trash.slash")
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingCreateSheet = true
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                    }
                    .accessibilityLabel("Tạo dây hụi mới")
                }
            }
            .onAppear { viewModel.reload() }
            .refreshable { viewModel.reload() }
            .sheet(isPresented: $showingCreateSheet, onDismiss: { viewModel.reload() }) {
                HuiGroupEditorView(dependencies: dependencies, editingGroup: nil) { created in
                    selectedGroupForDetail = created
                }
            }
            .sheet(item: $groupToEdit, onDismiss: { viewModel.reload() }) { group in
                HuiGroupEditorView(dependencies: dependencies, editingGroup: group)
            }
            .sheet(isPresented: $showingDeletedSheet, onDismiss: { viewModel.reload() }) {
                DeletedHuiGroupsSheet(viewModel: viewModel)
            }
            .sheet(item: $groupToExport) { group in
                ExportOptionsSheet(dependencies: dependencies, groupId: group.id)
            }
            .navigationDestination(item: $selectedGroupForDetail) { group in
                HuiGridScreen(dependencies: dependencies, group: group)
            }
            .confirmationDialog(
                "Chuyển dây hụi vào thùng rác?",
                isPresented: Binding(
                    get: { groupToDelete != nil },
                    set: { if !$0 { groupToDelete = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("Xóa (có thể khôi phục)", role: .destructive) {
                    if let target = groupToDelete {
                        viewModel.softDelete(group: target)
                    }
                    groupToDelete = nil
                }
                Button("Hủy", role: .cancel) {
                    groupToDelete = nil
                }
            } message: {
                Text("Bạn có thể khôi phục dây hụi này trong mục Đã xóa.")
            }
        }
    }

    @ViewBuilder
    private func groupContextMenu(for group: HuiGroup) -> some View {
        Button {
            selectedGroupForDetail = group
        } label: {
            Label("Mở bảng theo dõi", systemImage: "tablecells")
        }

        Button {
            groupToExport = group
        } label: {
            Label("Xuất bảng theo dõi", systemImage: "square.and.arrow.up")
        }

        Button {
            groupToEdit = group
        } label: {
            Label("Chỉnh sửa dây hụi", systemImage: "pencil")
        }

        Button {
            viewModel.duplicate(group: group)
        } label: {
            Label("Sao chép dây hụi", systemImage: "doc.on.doc")
        }

        Divider()

        if group.status != .active {
            Button {
                viewModel.changeStatus(group: group, status: .active)
            } label: {
                Label("Đánh dấu đang hoạt động", systemImage: "play.circle")
            }
        }
        if group.status != .completed {
            Button {
                viewModel.changeStatus(group: group, status: .completed)
            } label: {
                Label("Đánh dấu đã kết thúc", systemImage: "checkmark.seal")
            }
        }
        if group.status != .archived {
            Button {
                viewModel.changeStatus(group: group, status: .archived)
            } label: {
                Label("Lưu trữ dây cũ", systemImage: "archivebox")
            }
        }

        Divider()

        Button(role: .destructive) {
            groupToDelete = group
        } label: {
            Label("Xóa dây hụi", systemImage: "trash")
        }
    }
}

private struct HuiGroupRowView: View {
    let group: HuiGroup
    let amountStyle: AmountDisplayStyle

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(group.name)
                    .font(.headline)
                    .foregroundColor(.primary)
                Spacer()
                Text(CurrencyFormatter.format(group.amount, style: amountStyle))
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(SoHuiTheme.primaryGreen)
            }

            HStack(spacing: 12) {
                Label("\(group.totalShares) phần", systemImage: "person.2")
                Label("\(group.totalPeriods) kỳ", systemImage: "calendar")
                Text(group.frequencyDescription)
            }
            .font(.caption)
            .foregroundColor(.secondary)

            HStack {
                Text("\(VietnamCalendar.formatFullSlash(group.startDate)) – \(VietnamCalendar.formatFullSlash(group.endDate))")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                Spacer()
                Text(group.status.displayName)
                    .font(.caption2.weight(.medium))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(group.status == .active ? SoHuiTheme.softGreenBackground : Color.secondary.opacity(0.15))
                    .foregroundColor(group.status == .active ? SoHuiTheme.primaryGreen : .secondary)
                    .clipShape(Capsule())
            }
        }
        .padding(.vertical, 4)
    }
}

private struct DeletedHuiGroupsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var viewModel: HuiGroupsListViewModel

    var body: some View {
        NavigationStack {
            List {
                if viewModel.deletedGroups.isEmpty {
                    Text("Thùng rác trống.")
                        .foregroundColor(.secondary)
                } else {
                    ForEach(viewModel.deletedGroups) { group in
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(group.name)
                                    .font(.headline)
                                Text("\(group.totalShares) phần • \(group.totalPeriods) kỳ")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            Button("Khôi phục") {
                                viewModel.restore(group: group)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(SoHuiTheme.primaryGreen)
                        }
                        .swipeActions(edge: .trailing) {
                            Button("Xóa vĩnh viễn", role: .destructive) {
                                viewModel.permanentlyDelete(group: group)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Dây hụi đã xóa")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Đóng") { dismiss() }
                }
            }
        }
    }
}
