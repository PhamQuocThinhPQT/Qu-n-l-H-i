import Foundation
import SwiftUI

@MainActor
public final class DashboardViewModel: ObservableObject {
    @Published public var activeCount: Int = 0
    @Published public var completedCount: Int = 0
    @Published public var nextOpeningItem: UpcomingOpeningItem?
    @Published public var upcomingOpenings: [UpcomingOpeningItem] = []
    @Published public var recentGroups: [HuiGroup] = []
    @Published public var errorMessage: String?

    private let dependencies: AppDependencies

    public init(dependencies: AppDependencies) {
        self.dependencies = dependencies
    }

    public func reload() {
        do {
            let todayISO = VietnamCalendar.todayISODate()
            activeCount = try dependencies.huiGroupRepository.count(status: .active)
            completedCount = try dependencies.huiGroupRepository.count(status: .completed)
            upcomingOpenings = try dependencies.huiGroupRepository.fetchUpcomingOpenings(fromISODate: todayISO, limit: 6)
            nextOpeningItem = upcomingOpenings.first
            recentGroups = try dependencies.huiGroupRepository.fetchRecent(limit: 5)
            dependencies.preferences.refreshBackupFlags()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
