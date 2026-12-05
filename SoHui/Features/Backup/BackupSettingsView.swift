import SwiftUI
import GoogleSignInSwift

public struct BackupSettingsView: View {
    @ObservedObject private var dependencies: AppDependencies
    @ObservedObject private var authService: GoogleAuthService
    @ObservedObject private var backupService: BackupService
    @ObservedObject private var preferences: AppPreferences

    @State private var showingPasswordSheet = false
    @State private var showingRestoreFlow = false
    @State private var statusMessage: String?
    @State private var isError = false

    public init(dependencies: AppDependencies) {
        self.dependencies = dependencies
        self.authService = dependencies.googleAuthService
        self.backupService = dependencies.backupService
        self.preferences = dependencies.preferences
    }

    public var body: some View {
        Form {
            accountSection
            configurationSection
            actionsSection
            if let statusMessage {
                Section {
                    Text(statusMessage)
                        .foregroundColor(isError ? .red : SoHuiTheme.primaryGreen)
                }
            }
        }
        .navigationTitle("Sao lưu Google Drive")
        .onAppear { preferences.refreshBackupFlags() }
        .sheet(isPresented: $showingPasswordSheet) {
            BackupPasswordSetupSheet(dependencies: dependencies)
        }
        .sheet(isPresented: $showingRestoreFlow) {
            RestoreFlowView(dependencies: dependencies)
        }
    }

    private var accountSection: some View {
        Section {
            if !authService.isOAuthConfigured {
                Text("Chưa cấu hình Google OAuth Client ID (xem mục Hướng dẫn cấu hình Google Cloud Console trong README.md).")
                    .font(.caption)
                    .foregroundColor(.orange)
            }

            if authService.isSignedIn, let email = authService.signedInEmail {
                LabeledContent("Tài khoản đang kết nối", value: email)
                Button("Ngắt kết nối Gmail", role: .destructive) {
                    backupService.setAutoBackupEnabled(false)
                    authService.signOut()
                    statusMessage = "Đã ngắt kết nối tài khoản Google."
                    isError = false
                }
            } else {
                GoogleSignInButton(action: signInGoogle)
                    .frame(height: 44)
                Button("Kết nối Gmail cá nhân") {
                    signInGoogle()
                }
            }
        } header: {
            Text("Tài khoản Google Drive")
        } footer: {
            Text("Ứng dụng chỉ yêu cầu quyền `drive.file` để lưu dữ liệu vào thư mục riêng \"Sổ Hụi/Backup/\", không đọc các tệp khác trong Drive của bạn.")
        }
    }

    private var configurationSection: some View {
        Section("Cài đặt sao lưu") {
            Button {
                showingPasswordSheet = true
            } label: {
                HStack {
                    Text("Mật khẩu mã hóa sao lưu")
                    Spacer()
                    Text(backupService.hasBackupPassword ? "Đã thiết lập" : "Chưa đặt")
                        .foregroundColor(backupService.hasBackupPassword ? SoHuiTheme.primaryGreen : .orange)
                }
            }

            Toggle("Tự động sao lưu khi thay đổi", isOn: Binding(
                get: { backupService.autoBackupEnabled },
                set: { newVal in
                    if newVal && !backupService.hasBackupPassword {
                        showingPasswordSheet = true
                        return
                    }
                    backupService.setAutoBackupEnabled(newVal)
                }
            ))
            .disabled(!authService.isSignedIn)

            Toggle("Chỉ sao lưu qua Wi-Fi", isOn: Binding(
                get: { backupService.wifiOnlyBackup },
                set: { backupService.setWifiOnlyBackup($0) }
            ))

            Picker("Số phiên bản giữ lại", selection: Binding(
                get: { backupService.retentionPolicy },
                set: { backupService.setRetentionPolicy($0) }
            )) {
                ForEach(BackupRetentionPolicy.allCases) { policy in
                    Text(policy.displayName).tag(policy)
                }
            }

            LabeledContent("Trạng thái đồng bộ", value: syncStatusText)
            if let last = preferences.lastBackupTimestamp {
                LabeledContent("Sao lưu gần nhất", value: VietnamCalendar.formatDisplayTimestamp(last))
            }
        }
    }

    private var actionsSection: some View {
        Section("Thao tác") {
            Button {
                runManualBackup()
            } label: {
                HStack {
                    if backupService.isBackingUp {
                        ProgressView().padding(.trailing, 6)
                    } else {
                        Image(systemName: "icloud.and.arrow.up")
                    }
                    Text(backupService.isBackingUp ? "Đang tải lên Google Drive..." : "Sao lưu ngay")
                }
            }
            .disabled(!authService.isSignedIn || backupService.isBackingUp)

            NavigationLink {
                BackupHistoryView(dependencies: dependencies)
            } label: {
                Label("Lịch sử sao lưu", systemImage: "clock.arrow.circlepath")
            }

            Button {
                showingRestoreFlow = true
            } label: {
                Label("Khôi phục dữ liệu từ Drive hoặc Tệp", systemImage: "icloud.and.arrow.down")
            }
        }
    }

    private var syncStatusText: String {
        if backupService.isBackingUp { return "Đang sao lưu..." }
        if !backupService.isOnline { return "Đang ngoại tuyến" }
        if preferences.hasPendingBackup { return "Chờ sao lưu thay đổi mới" }
        return preferences.lastBackupTimestamp == nil ? "Chưa sao lưu" : "Đã đồng bộ"
    }

    private func signInGoogle() {
        Task {
            do {
                try await authService.signIn()
                statusMessage = "Đã kết nối Gmail: \(authService.signedInEmail ?? "")"
                isError = false
                if !backupService.hasBackupPassword {
                    showingPasswordSheet = true
                }
            } catch {
                statusMessage = error.localizedDescription
                isError = true
            }
        }
    }

    private func runManualBackup() {
        if !backupService.hasBackupPassword {
            showingPasswordSheet = true
            return
        }
        Task {
            do {
                let record = try await backupService.performBackup(isAutomatic: false)
                statusMessage = "Đã sao lưu thành công: \(record.backupFilename)"
                isError = false
                preferences.showToast("Sao lưu Google Drive thành công")
            } catch {
                statusMessage = error.localizedDescription
                isError = true
            }
        }
    }
}
