import Foundation
import SwiftUI

public struct MemberListRowItem: Identifiable, Equatable {
    public let member: Member
    public let groupCount: Int
    public let totalShares: Int

    public var id: String { member.id }
}

@MainActor
public final class MembersListViewModel: ObservableObject {
    @Published public var items: [MemberListRowItem] = []
    @Published public var deletedMembers: [Member] = []
    @Published public var searchText: String = ""
    @Published public var errorMessage: String?

    private let dependencies: AppDependencies

    public init(dependencies: AppDependencies) {
        self.dependencies = dependencies
    }

    public var filteredItems: [MemberListRowItem] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return items }
        return items.filter { item in
            item.member.name.localizedCaseInsensitiveContains(q) ||
            (item.member.nickname?.localizedCaseInsensitiveContains(q) ?? false) ||
            (item.member.phone?.localizedCaseInsensitiveContains(q) ?? false)
        }
    }

    public func reload() {
        do {
            let members = try dependencies.memberRepository.fetchAll(includeDeleted: false)
            var result: [MemberListRowItem] = []
            result.reserveCapacity(members.count)
            for member in members {
                let summaries = try dependencies.memberRepository.fetchGroupSummaries(forMemberId: member.id)
                let totalShares = summaries.reduce(0) { $0 + $1.shareCount }
                result.append(MemberListRowItem(member: member, groupCount: summaries.count, totalShares: totalShares))
            }
            items = result
            deletedMembers = try dependencies.memberRepository.fetchDeleted()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func createMember(name: String, nickname: String?, phone: String?, notes: String?) -> Bool {
        do {
            _ = try dependencies.memberService.createMember(
                name: name,
                nickname: nickname,
                phone: phone,
                notes: notes
            )
            reload()
            dependencies.preferences.showToast("Đã thêm hụi viên")
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    public func softDelete(member: Member) {
        do {
            try dependencies.memberService.softDeleteMember(id: member.id)
            reload()
            dependencies.preferences.showToast("Đã chuyển \"\(member.displayName)\" vào thùng rác", style: .info)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func restore(member: Member) {
        do {
            try dependencies.memberService.restoreMember(id: member.id)
            reload()
            dependencies.preferences.showToast("Đã khôi phục \"\(member.displayName)\"")
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
