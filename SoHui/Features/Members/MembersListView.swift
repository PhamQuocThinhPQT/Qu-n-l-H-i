import SwiftUI

public struct MembersListView: View {
    @ObservedObject private var dependencies: AppDependencies
    @StateObject private var viewModel: MembersListViewModel

    @State private var showingAddMember = false
    @State private var showingDeletedMembers = false
    @State private var newName = ""
    @State private var newNickname = ""
    @State private var newPhone = ""
    @State private var newNotes = ""

    public init(dependencies: AppDependencies) {
        self.dependencies = dependencies
        self._viewModel = StateObject(wrappedValue: MembersListViewModel(dependencies: dependencies))
    }

    public var body: some View {
        NavigationStack {
            Group {
                if viewModel.filteredItems.isEmpty {
                    EmptyStateView(
                        systemImage: "person.2",
                        title: "Chưa có hụi viên",
                        message: viewModel.searchText.isEmpty
                            ? "Thêm hụi viên mới hoặc thêm nhanh khi tạo dây hụi."
                            : "Không tìm thấy hụi viên phù hợp.",
                        actionTitle: viewModel.searchText.isEmpty ? "Thêm hụi viên" : nil
                    ) {
                        showingAddMember = true
                    }
                } else {
                    List {
                        ForEach(viewModel.filteredItems) { item in
                            NavigationLink {
                                MemberDetailView(dependencies: dependencies, member: item.member)
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(item.member.displayName)
                                            .font(.headline)
                                        if let nickname = item.member.nickname, !nickname.isEmpty, nickname != item.member.name {
                                            Text("Họ tên: \(item.member.name)")
                                                .font(.caption)
                                                .foregroundColor(.secondary)
                                        }
                                        if let phone = item.member.phone, !phone.isEmpty {
                                            Text(phone)
                                                .font(.caption)
                                                .foregroundColor(.secondary)
                                        }
                                    }
                                    Spacer()
                                    VStack(alignment: .trailing, spacing: 2) {
                                        Text("\(item.totalShares) phần")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundColor(SoHuiTheme.primaryGreen)
                                        Text("\(item.groupCount) dây hụi")
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                    }
                                }
                                .padding(.vertical, 2)
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) {
                                    viewModel.softDelete(member: item.member)
                                } label: {
                                    Label("Xóa", systemImage: "trash")
                                }
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .background(SoHuiTheme.pageBackground)
            .navigationTitle("Hụi viên")
            .searchable(text: $viewModel.searchText, prompt: "Tìm tên, tên thường gọi hoặc số điện thoại")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if !viewModel.deletedMembers.isEmpty {
                        Button {
                            showingDeletedMembers = true
                        } label: {
                            Label("Đã xóa (\(viewModel.deletedMembers.count))", systemImage: "trash.slash")
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingAddMember = true
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                    }
                    .accessibilityLabel("Thêm hụi viên")
                }
            }
            .onAppear { viewModel.reload() }
            .refreshable { viewModel.reload() }
            .sheet(isPresented: $showingAddMember) {
                addMemberSheet
            }
            .sheet(isPresented: $showingDeletedMembers, onDismiss: { viewModel.reload() }) {
                deletedMembersSheet
            }
        }
    }

    private var addMemberSheet: some View {
        NavigationStack {
            Form {
                Section("Thông tin hụi viên") {
                    TextField("Họ tên (bắt buộc)", text: $newName)
                    TextField("Tên thường gọi (VD: Bé Yến)", text: $newNickname)
                    TextField("Số điện thoại (không bắt buộc)", text: $newPhone)
                        .keyboardType(.phonePad)
                    TextField("Ghi chú", text: $newNotes, axis: .vertical)
                        .lineLimit(2...4)
                }
                if let error = viewModel.errorMessage {
                    Section {
                        Text(error).foregroundColor(.red)
                    }
                }
            }
            .navigationTitle("Thêm hụi viên")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Hủy") {
                        resetForm()
                        showingAddMember = false
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Lưu") {
                        if viewModel.createMember(
                            name: newName,
                            nickname: newNickname,
                            phone: newPhone,
                            notes: newNotes
                        ) {
                            resetForm()
                            showingAddMember = false
                        }
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }

    private var deletedMembersSheet: some View {
        NavigationStack {
            List {
                ForEach(viewModel.deletedMembers) { member in
                    HStack {
                        Text(member.displayName)
                        Spacer()
                        Button("Khôi phục") {
                            viewModel.restore(member: member)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(SoHuiTheme.primaryGreen)
                    }
                }
            }
            .navigationTitle("Hụi viên đã xóa")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Đóng") { showingDeletedMembers = false }
                }
            }
        }
    }

    private func resetForm() {
        newName = ""
        newNickname = ""
        newPhone = ""
        newNotes = ""
        viewModel.errorMessage = nil
    }
}
