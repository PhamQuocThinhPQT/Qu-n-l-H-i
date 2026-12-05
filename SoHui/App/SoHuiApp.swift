import SwiftUI
import GoogleSignIn

@main
public struct SoHuiApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var dependencies = AppDependencies.makeLive()

    public init() {}

    public var body: some Scene {
        WindowGroup {
            MainTabView(dependencies: dependencies)
                .preferredColorScheme(dependencies.preferences.themeMode.colorScheme)
                .onOpenURL { url in
                    GIDSignIn.sharedInstance.handle(url)
                }
                .task {
                    await dependencies.googleAuthService.restorePreviousSignIn()
                    dependencies.backupService.triggerPendingBackupIfNeeded()
                    await dependencies.notificationService.rescheduleUpcomingNotifications()
                }
                .onChange(of: scenePhase) { newPhase in
                    dependencies.appLockService.handleScenePhaseChange(newPhase)
                    if newPhase == .active {
                        dependencies.backupService.triggerPendingBackupIfNeeded()
                    } else if newPhase == .background {
                        dependencies.backupService.scheduleBackgroundSyncIfPending()
                    }
                }
        }
    }
}
