import SwiftUI

public enum AppTab: Hashable {
    case dashboard
    case groups
    case members
    case settings
}

public struct MainTabView: View {
    @ObservedObject private var dependencies: AppDependencies
    @ObservedObject private var preferences: AppPreferences
    @ObservedObject private var lockService: AppLockService
    @State private var selectedTab: AppTab = .dashboard

    public init(dependencies: AppDependencies) {
        self.dependencies = dependencies
        self.preferences = dependencies.preferences
        self.lockService = dependencies.appLockService
    }

    public var body: some View {
        ZStack(alignment: .bottom) {
            TabView(selection: $selectedTab) {
                DashboardView(dependencies: dependencies, selectedTab: $selectedTab)
                    .tabItem {
                        Label("Trang chủ", systemImage: "house.fill")
                    }
                    .tag(AppTab.dashboard)

                HuiGroupsListView(dependencies: dependencies)
                    .tabItem {
                        Label("Dây hụi", systemImage: "tablecells.fill")
                    }
                    .tag(AppTab.groups)

                MembersListView(dependencies: dependencies)
                    .tabItem {
                        Label("Hụi viên", systemImage: "person.2.fill")
                    }
                    .tag(AppTab.members)

                SettingsView(dependencies: dependencies)
                    .tabItem {
                        Label("Cài đặt", systemImage: "gearshape.fill")
                    }
                    .tag(AppTab.settings)
            }
            .tint(SoHuiTheme.primaryGreen)

            if let toast = preferences.toastMessage {
                ToastBannerView(message: toast, style: preferences.toastStyle)
                    .padding(.bottom, 64)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .animation(.easeInOut(duration: 0.2), value: toast)
            }

            if lockService.isLocked {
                AppLockOverlayView(lockService: lockService)
                    .transition(.opacity)
                    .zIndex(999)
            }
        }
    }
}
