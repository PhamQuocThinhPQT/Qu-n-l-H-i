import SwiftUI

/// Màn hình Cài đặt đầy đủ theo Mục 14:
/// Giao diện, Hiển thị tiền, Bảo mật (Face ID/PIN/Tự động khóa), Nhắc lịch khui, Google Drive, Dữ liệu & Thông tin.
public struct SettingsView: View {
    @ObservedObject private var dependencies: AppDependencies
    @ObservedObject private var preferences: AppPreferences
    @ObservedObject private var lockService: AppLockService
    @ObservedObject private var authService: GoogleAuthService
    @ObservedObject private var backupService: BackupService
    @ObservedObject private var notificationService: NotificationService

    @State private var showingSetPINSheet = false
    @State private var showingRestoreSheet = false
    @State private var showingShareExportURLs: [URL] = []
    @State private var showingShareSheet = false
    @State private var showingBackupPasswordForManualExport = false
    @State private var manualBackupPassword = ""
    @State private var showingWipeConfirmStep1 = false
    @State private var showingWipeConfirmStep2 = false
    @State private var statusError: String?

    public init(dependencies: AppDependencies) {
        self.dependencies = dependencies
        self.preferences = dependencies.preferences
        self.lockService = dependencies.appLockService
        self.authService = dependencies.googleAuthService
        self.backupService = dependencies.backupService
        self.notificationService = dependencies.notificationService
    }

    public var body: some View {
        NavigationStack {
            Form {
                appearanceSection
                currencySection
                securitySection
                notificationsSection
                googleDriveSection
                dataSection
                aboutSection

                if let statusError {
                    Section {
                        Text(statusError).foregroundColor(.red)
                    }
                }
            }
            .navigationTitle("Cài đặt")
            .onAppear {
                preferences.refreshBackupFlags()
            }
            .sheet(isPresented: $showingSetPINSheet) {
                PINSetupSheet(lockService: lockService)
            }
            .sheet(isPresented: $showingRestoreSheet) {
                RestoreFlowView(dependencies: dependencies)
            }
            .sheet(isPresented: $showingShareSheet) {
                ShareSheetView(activityItems: showingShareExportURLs)
            }
            .alert("Nhập mật khẩu mã hóa tệp sao lưu", isPresented: $showingBackupPasswordForManualExport) {
                SecureField("Mật khẩu (tối thiểu 6 ký tự)", text: $manualBackupPassword)
                Button("Tạo tệp .backup") {
                    exportManualBackupFile()
                }
                Button("Hủy", role: .cancel) {
                    manualBackupPassword = ""
                }
            }
            .confirmationDialog("Xóa toàn bộ dữ liệu?", isPresented: $showingWipeConfirmStep1, titleVisibility: .visible) {
                Button("Tiếp tục xóa", role: .destructive) {
                    showingWipeConfirmStep2 = true
                }
                Button("Hủy", role: .cancel) {}
            } message: {
                Text("Thao tác này sẽ xóa toàn bộ dây hụi, hụi viên và lịch sử ăn hụi trên iPhone hiện tại.")
            }
            .alert("Xác nhận lần cuối", isPresented: $showingWipeConfirmStep2) {
                Button("Xóa vĩnh viễn toàn bộ", role: .destructive) {
                    wipeAllData()
                }
                Button("Hủy", role: .cancel) {}
            } message: {
                Text("Dữ liệu trên Google Drive (nếu đã sao lưu trước đó) không bị ảnh hưởng. Bạn chắc chắn muốn xóa toàn bộ dữ liệu trên máy?")
            }
        }
    }

    // MARK: - Sections

    private var appearanceSection: some View {
        Section("Giao diện") {
            Picker("Chế độ hiển thị", selection: Binding(
                get: { preferences.themeMode },
                set: { preferences.setThemeMode($0) }
            )) {
                ForEach(AppThemeMode.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
        }
    }

    private var currencySection: some View {
        Section("Hiển thị tiền") {
            Picker("Định dạng số tiền", selection: Binding(
                get: { preferences.amountDisplayStyle },
                set: { preferences.setAmountDisplayStyle($0) }
            )) {
                ForEach(AmountDisplayStyle.allCases) { style in
                    Text(style.displayName).tag(style)
                }
            }
        }
    }

    private var securitySection: some View {
        Section("Bảo mật") {
            Toggle("Khóa bằng \(lockService.biometricLabel)", isOn: Binding(
                get: { lockService.isFaceIDEnabled },
                set: { enable in
                    if enable && !lockService.isPINEnabled {
                        showingSetPINSheet = true
                    } else {
                        do {
                            try lockService.setFaceIDEnabled(enable)
                        } catch {
                            statusError = error.localizedDescription
                        }
                    }
                }
            ))
            .disabled(!lockService.canUseBiometrics)

            Button(lockService.isPINEnabled ? "Đổi mã PIN dự phòng" : "Thiết lập mã PIN khóa ứng dụng") {
                showingSetPINSheet = true
            }

            if lockService.isPINEnabled {
                Picker("Thời gian tự động khóa", selection: Binding(
                    get: { lockService.autoLockTimeout },
                    set: { lockService.setAutoLockTimeout($0) }
                )) {
                    ForEach(AutoLockTimeout.allCases) { t in
                        Text(t.displayName).tag(t)
                    }
                }

                Button("Tắt khóa ứng dụng", role: .destructive) {
                    try? lockService.disableAllLocks()
                    preferences.showToast("Đã tắt khóa ứng dụng", style: .info)
                }
            }
        }
    }

    private var notificationsSection: some View {
        Section("Thông báo nhắc khui hụi") {
            DatePicker(
                "Giờ nhắc hằng ngày",
                selection: Binding(
                    get: {
                        VietnamCalendar.makeDate(year: 2026, month: 1, day: 1)
                            .flatMap {
                                var c = VietnamCalendar.calendar.dateComponents([.year, .month, .day], from: $0)
                                c.hour = notificationService.reminderHour
                                c.minute = notificationService.reminderMinute
                                return VietnamCalendar.calendar.date(from: c)
                            } ?? Date()
                    },
                    set: { newDate in
                        let comps = VietnamCalendar.calendar.dateComponents([.hour, .minute], from: newDate)
                        Task {
                            await notificationService.setReminderTime(
                                hour: comps.hour ?? 8,
                                minute: comps.minute ?? 0
                            )
                        }
                    }
                ),
                displayedComponents: .hourAndMinute
            )

            Button("Cấp quyền & cập nhật lịch nhắc") {
                Task {
                    let granted = await notificationService.requestAuthorizationIfNeeded()
                    await notificationService.rescheduleUpcomingNotifications()
                    preferences.showToast(
                        granted ? "Đã cập nhật thông báo nhắc khui" : "Vui lòng bật Thông báo trong Cài đặt iPhone",
                        style: granted ? .success : .info
                    )
                }
            }
        }
    }

    private var googleDriveSection: some View {
        Section("Google Drive") {
            NavigationLink {
                BackupSettingsView(dependencies: dependencies)
            } label: {
                HStack {
                    Label("Sao lưu & Đồng bộ Gmail", systemImage: "icloud.and.arrow.up")
                    Spacer()
                    Text(authService.isSignedIn ? (authService.signedInEmail ?? "Đã kết nối") : "Chưa kết nối")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
            }

            if authService.isSignedIn {
                Button {
                    Task {
                        do {
                            _ = try await backupService.performBackup(isAutomatic: false)
                            preferences.showToast("Đã sao lưu lên Google Drive")
                        } catch {
                            statusError = error.localizedDescription
                        }
                    }
                } label: {
                    HStack {
                        Text("Sao lưu ngay")
                        Spacer()
                        if backupService.isBackingUp {
                            ProgressView()
                        }
                    }
                }
            }

            NavigationLink {
                BackupHistoryView(dependencies: dependencies)
            } label: {
                Label("Lịch sử sao lưu", systemImage: "clock.arrow.circlepath")
            }

            Button {
                showingRestoreSheet = true
            } label: {
                Label("Khôi phục dữ liệu", systemImage: "icloud.and.arrow.down")
            }
        }
    }

    private var dataSection: some View {
        Section("Dữ liệu") {
            Toggle("Bật dữ liệu mẫu (30 phần × 30 kỳ)", isOn: Binding(
                get: { preferences.demoDataEnabled },
                set: { toggleDemoData($0) }
            ))

            Button {
                exportAllGroupsToExcel()
            } label: {
                Label("Xuất toàn bộ dây hụi ra Excel (.xlsx)", systemImage: "tablecells")
            }

            Button {
                showingBackupPasswordForManualExport = true
            } label: {
                Label("Xuất tệp sao lưu mã hóa (.backup)", systemImage: "lock.doc")
            }

            Button {
                showingRestoreSheet = true
            } label: {
                Label("Nhập / Khôi phục từ tệp .backup", systemImage: "square.and.arrow.down")
            }

            NavigationLink {
                TrashView(dependencies: dependencies)
            } label: {
                Label("Thùng rác & Khôi phục mục đã xóa", systemImage: "trash")
            }

            Button("Xóa toàn bộ dữ liệu", role: .destructive) {
                showingWipeConfirmStep1 = true
            }
        }
    }

    private var aboutSection: some View {
        Section("Thông tin") {
            let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
            let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
            LabeledContent("Phiên bản ứng dụng", value: "\(version) (\(build))")

            NavigationLink("Hướng dẫn sử dụng") {
                UserGuideView()
            }
            NavigationLink("Chính sách bảo mật") {
                PrivacyPolicyView()
            }
            NavigationLink("Giấy phép thư viện mã nguồn mở") {
                LicensesView()
            }
            #if DEBUG
            NavigationLink("Nhật ký chẩn đoán (Debug)") {
                DebugDiagnosticsView()
            }
            #endif
        }
    }

    // MARK: - Actions

    private func toggleDemoData(_ enable: Bool) {
        do {
            if enable {
                try dependencies.demoDataSeeder.enableDemoData()
                preferences.showToast("Đã bật dữ liệu mẫu 30 phần")
            } else {
                try dependencies.demoDataSeeder.disableDemoData()
                preferences.showToast("Đã tắt dữ liệu mẫu", style: .info)
            }
            preferences.refreshBackupFlags()
            Task { await notificationService.rescheduleUpcomingNotifications() }
            statusError = nil
        } catch {
            statusError = error.localizedDescription
        }
    }

    private func exportAllGroupsToExcel() {
        Task {
            do {
                let groups = try dependencies.huiGroupRepository.fetchAll(includeDeleted: false)
                let reports = try groups.map { try dependencies.huiGroupService.buildReportModel(groupId: $0.id) }
                let output = try await dependencies.excelExportService.export(
                    reports: reports,
                    options: ExportOptions(format: .excel, includeDrawData: true, amountStyle: preferences.amountDisplayStyle, exportAllGroups: true)
                )
                await MainActor.run {
                    showingShareExportURLs = output.fileURLs
                    showingShareSheet = true
                }
            } catch {
                await MainActor.run {
                    statusError = error.localizedDescription
                }
            }
        }
    }

    private func exportManualBackupFile() {
        let pass = manualBackupPassword.trimmingCharacters(in: .whitespacesAndNewlines)
        manualBackupPassword = ""
        guard pass.count >= 6 else {
            statusError = "Mật khẩu tệp sao lưu phải có ít nhất 6 ký tự."
            return
        }
        Task {
            do {
                let url = try await backupService.exportManualBackupFile(password: pass)
                await MainActor.run {
                    showingShareExportURLs = [url]
                    showingShareSheet = true
                }
            } catch {
                await MainActor.run {
                    statusError = error.localizedDescription
                }
            }
        }
    }

    private func wipeAllData() {
        do {
            try dependencies.database.wipeAllUserData()
            try? dependencies.settingsRepository.setBool(false, forKey: AppSettingKey.demoDataEnabled)
            preferences.refreshBackupFlags()
            Task { await notificationService.rescheduleUpcomingNotifications() }
            preferences.showToast("Đã xóa toàn bộ dữ liệu trên máy", style: .info)
        } catch {
            statusError = error.localizedDescription
        }
    }
}

private struct PINSetupSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var lockService: AppLockService
    @State private var pin: String = ""
    @State private var confirmPIN: String = ""
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("Mã PIN (4 hoặc 6 chữ số)", text: $pin)
                        .keyboardType(.numberPad)
                    SecureField("Nhập lại mã PIN", text: $confirmPIN)
                        .keyboardType(.numberPad)
                } header: {
                    Text("Thiết lập mã PIN")
                } footer: {
                    Text("Mã PIN dùng để mở khóa ứng dụng khi Face ID không khả dụng.")
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage).foregroundColor(.red)
                    }
                }

                Section {
                    PrimaryButton("Lưu mã PIN") {
                        save()
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
            }
            .navigationTitle("Mã PIN bảo mật")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Hủy") { dismiss() }
                }
            }
        }
    }

    private func save() {
        guard pin == confirmPIN else {
            errorMessage = "Mã PIN nhập lại không khớp."
            return
        }
        do {
            try lockService.setPIN(pin)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
