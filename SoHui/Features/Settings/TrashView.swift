import SwiftUI

/// Thùng rác chung cho Dây hụi và Hụi viên đã xóa mềm: cho phép khôi phục hoặc xóa vĩnh viễn.
public struct TrashView: View {
    @ObservedObject private var dependencies: AppDependencies
    @State private var deletedGroups: [HuiGroup] = []
    @State private var deletedMembers: [Member] = []
    @State private var errorMessage: String?

    public init(dependencies: AppDependencies) {
        self.dependencies = dependencies
    }

    public var body: some View {
        List {
            if let errorMessage {
                Text(errorMessage).foregroundColor(.red)
            }

            Section("Dây hụi đã xóa (\(deletedGroups.count))") {
                if deletedGroups.isEmpty {
                    Text("Không có dây hụi nào trong thùng rác.")
                        .foregroundColor(.secondary)
                } else {
                    ForEach(deletedGroups) { group in
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(group.name).font(.headline)
                                Text("\(group.totalShares) phần • \(group.totalPeriods) kỳ")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            Button("Khôi phục") {
                                restoreGroup(group)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(SoHuiTheme.primaryGreen)
                        }
                        .swipeActions(edge: .trailing) {
                            Button("Xóa vĩnh viễn", role: .destructive) {
                                try? dependencies.huiGroupService.permanentlyDeleteGroup(groupId: group.id)
                                reload()
                            }
                        }
                    }
                }
            }

            Section("Hụi viên đã xóa (\(deletedMembers.count))") {
                if deletedMembers.isEmpty {
                    Text("Không có hụi viên nào trong thùng rác.")
                        .foregroundColor(.secondary)
                } else {
                    ForEach(deletedMembers) { member in
                        HStack {
                            Text(member.displayName)
                            Spacer()
                            Button("Khôi phục") {
                                restoreMember(member)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(SoHuiTheme.primaryGreen)
                        }
                        .swipeActions(edge: .trailing) {
                            Button("Xóa vĩnh viễn", role: .destructive) {
                                try? dependencies.memberRepository.permanentlyDelete(id: member.id)
                                reload()
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Thùng rác")
        .onAppear(perform: reload)
    }

    private func reload() {
        do {
            deletedGroups = try dependencies.huiGroupRepository.fetchDeleted()
            deletedMembers = try dependencies.memberRepository.fetchDeleted()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func restoreGroup(_ group: HuiGroup) {
        do {
            try dependencies.huiGroupService.restoreGroup(groupId: group.id)
            dependencies.preferences.showToast("Đã khôi phục dây \"\(group.name)\"")
            reload()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func restoreMember(_ member: Member) {
        do {
            try dependencies.memberService.restoreMember(id: member.id)
            dependencies.preferences.showToast("Đã khôi phục \"\(member.displayName)\"")
            reload()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
