import Foundation
import SwiftUI

public enum HuiGroupFilterTab: String, CaseIterable, Identifiable {
    case active = "active"
    case completed = "completed"
    case archived = "archived"
    case all = "all"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .active: return "Đang hoạt động"
        case .completed: return "Đã kết thúc"
        case .archived: return "Lưu trữ"
        case .all: return "Tất cả"
        }
    }
}

@MainActor
public final class HuiGroupsListViewModel: ObservableObject {
    @Published public var groups: [HuiGroup] = []
    @Published public var deletedGroups: [HuiGroup] = []
    @Published public var searchText: String = ""
    @Published public var selectedFilter: HuiGroupFilterTab = .active
    @Published public var errorMessage: String?

    private let dependencies: AppDependencies

    public init(dependencies: AppDependencies) {
        self.dependencies = dependencies
    }

    public var filteredGroups: [HuiGroup] {
        let byStatus: [HuiGroup]
        switch selectedFilter {
        case .active:
            byStatus = groups.filter { $0.status == .active }
        case .completed:
            byStatus = groups.filter { $0.status == .completed }
        case .archived:
            byStatus = groups.filter { $0.status == .archived }
        case .all:
            byStatus = groups
        }

        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return byStatus }
        return byStatus.filter { group in
            group.name.localizedCaseInsensitiveContains(q) ||
            (group.notes?.localizedCaseInsensitiveContains(q) ?? false)
        }
    }

    public func reload() {
        do {
            groups = try dependencies.huiGroupRepository.fetchAll(status: nil, includeDeleted: false)
            deletedGroups = try dependencies.huiGroupRepository.fetchDeleted()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func duplicate(group: HuiGroup) {
        do {
            let copied = try dependencies.huiGroupService.duplicateGroup(sourceGroupId: group.id)
            reload()
            dependencies.preferences.showToast("Đã sao chép thành \"\(copied.name)\"")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func changeStatus(group: HuiGroup, status: HuiGroupStatus) {
        do {
            try dependencies.huiGroupService.updateGroupStatus(groupId: group.id, status: status)
            reload()
            dependencies.preferences.showToast("Đã chuyển sang trạng thái \(status.displayName)")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func softDelete(group: HuiGroup) {
        do {
            try dependencies.huiGroupService.softDeleteGroup(groupId: group.id)
            reload()
            dependencies.preferences.showToast("Đã chuyển \"\(group.name)\" vào thùng rác", style: .info)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func restore(group: HuiGroup) {
        do {
            try dependencies.huiGroupService.restoreGroup(groupId: group.id)
            reload()
            dependencies.preferences.showToast("Đã khôi phục \"\(group.name)\"")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func permanentlyDelete(group: HuiGroup) {
        do {
            try dependencies.huiGroupService.permanentlyDeleteGroup(groupId: group.id)
            reload()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
