import SwiftUI

public struct MemberDetailView: View {
    @ObservedObject private var dependencies: AppDependencies
    @ObservedObject private var preferences: AppPreferences

    @State private var member: Member
    @State private var groupSummaries: [MemberGroupSummary] = []
    @State private var drawHistory: [MemberDrawHistoryItem] = []

    @State private var showingEditSheet = false
    @State private var editName: String = ""
    @State private var editNickname: String = ""
    @State private var editPhone: String = ""
    @State private var editNotes: String = ""
    @State private var errorMessage: String?

    public init(dependencies: AppDependencies, member: Member) {
        self.dependencies = dependencies
        self.preferences = dependencies.preferences
        self._member = State(initialValue: member)
    }

    public var body: some View {
        List {
            Section("Thông tin cá nhân") {
                LabeledContent("Họ tên", value: member.name)
                if let nickname = member.nickname, !nickname.isEmpty {
                    LabeledContent("Tên thường gọi", value: nickname)
                }
                if let phone = member.phone, !phone.isEmpty {
                    LabeledContent("Số điện thoại", value: phone)
                }
                if let notes = member.notes, !notes.isEmpty {
                    LabeledContent("Ghi chú", value: notes)
                }
            }

            Section("Dây hụi đang tham gia (\(groupSummaries.count))") {
                if groupSummaries.isEmpty {
                    Text("Chưa tham gia dây hụi nào.")
                        .foregroundColor(.secondary)
                } else {
                    ForEach(groupSummaries) { item in
                        NavigationLink {
                            HuiGridScreen(dependencies: dependencies, group: item.group)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.group.name)
                                        .font(.headline)
                                    Text(item.group.status.displayName)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                                Text("\(item.shareCount) phần")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundColor(SoHuiTheme.primaryGreen)
                            }
                        }
                    }
                }
            }

            Section("Lịch sử ăn hụi (\(drawHistory.count))") {
                if drawHistory.isEmpty {
                    Text("Chưa có lần ăn hụi nào được ghi nhận.")
                        .foregroundColor(.secondary)
                } else {
                    ForEach(drawHistory) { item in
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.groupName)
                                    .font(.subheadline.weight(.semibold))
                                Text("Phần #\(item.shareNumber) • Kỳ \(item.periodNumber) (\(VietnamCalendar.formatFullSlash(item.openingDate)))")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            Text("✓ \(CurrencyFormatter.format(item.draw.receivedAmount, style: preferences.amountDisplayStyle))")
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(SoHuiTheme.primaryGreen)
                        }
                    }
                }
            }
        }
        .navigationTitle(member.displayName)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Sửa") {
                    editName = member.name
                    editNickname = member.nickname ?? ""
                    editPhone = member.phone ?? ""
                    editNotes = member.notes ?? ""
                    showingEditSheet = true
                }
            }
        }
        .onAppear(perform: reload)
        .sheet(isPresented: $showingEditSheet) {
            NavigationStack {
                Form {
                    TextField("Họ tên", text: $editName)
                    TextField("Tên thường gọi", text: $editNickname)
                    TextField("Số điện thoại", text: $editPhone)
                        .keyboardType(.phonePad)
                    TextField("Ghi chú", text: $editNotes, axis: .vertical)
                        .lineLimit(2...4)
                    if let errorMessage {
                        Text(errorMessage).foregroundColor(.red)
                    }
                }
                .navigationTitle("Sửa hụi viên")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Hủy") { showingEditSheet = false }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Lưu") { saveEdits() }
                            .fontWeight(.semibold)
                    }
                }
            }
        }
    }

    private func reload() {
        do {
            if let latest = try dependencies.memberRepository.fetchById(member.id) {
                member = latest
            }
            groupSummaries = try dependencies.memberRepository.fetchGroupSummaries(forMemberId: member.id)
            drawHistory = try dependencies.memberRepository.fetchDrawHistory(forMemberId: member.id)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func saveEdits() {
        var updated = member
        updated.name = editName
        updated.nickname = editNickname.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : editNickname
        updated.phone = editPhone.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : editPhone
        updated.notes = editNotes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : editNotes
        do {
            try dependencies.memberService.updateMember(updated)
            member = updated
            showingEditSheet = false
            dependencies.preferences.showToast("Đã cập nhật thông tin hụi viên")
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
