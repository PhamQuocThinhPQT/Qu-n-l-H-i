import SwiftUI
import UniformTypeIdentifiers

public struct RestoreFlowView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var dependencies: AppDependencies
    @ObservedObject private var authService: GoogleAuthService
    @ObservedObject private var restoreService: RestoreService

    @State private var remoteFiles: [DriveRemoteFile] = []
    @State private var isLoadingList = false
    @State private var selectedPreview: RestoreBackupPreview?
    @State private var decryptionPassword: String = ""
    @State private var showingFileImporter = false
    @State private var showingConflictConfirm = false
    @State private var errorMessage: String?

    public init(dependencies: AppDependencies) {
        self.dependencies = dependencies
        self.authService = dependencies.googleAuthService
        self.restoreService = dependencies.restoreService
    }

    public var body: some View {
        NavigationStack {
            List {
                if let preview = selectedPreview {
                    previewAndDecryptSection(preview)
                } else {
                    sourceSelectionSection
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage).foregroundColor(.red)
                    }
                }
            }
            .navigationTitle("Khôi phục dữ liệu")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if selectedPreview != nil {
                        Button("Quay lại") {
                            selectedPreview = nil
                            decryptionPassword = ""
                            errorMessage = nil
                        }
                    } else {
                        Button("Đóng") { dismiss() }
                    }
                }
            }
            .onAppear {
                if authService.isSignedIn {
                    loadDriveBackups()
                }
            }
            .fileImporter(
                isPresented: $showingFileImporter,
                allowedContentTypes: [UTType(filenameExtension: "backup") ?? .data],
                allowsMultipleSelection: false
            ) { result in
                handleLocalFile(result)
            }
            .alert("Xác nhận ghi đè dữ liệu hiện tại?", isPresented: $showingConflictConfirm) {
                Button("Sao lưu máy hiện tại & Khôi phục", role: .destructive) {
                    executeRestore(allowOverwrite: true)
                }
                Button("Hủy", role: .cancel) {}
            } message: {
                Text("Trên iPhone hiện đang có dữ liệu. Ứng dụng sẽ tự lưu một bản an toàn của dữ liệu hiện tại trước khi thay thế bằng bản sao lưu bạn chọn.")
            }
        }
    }

    @ViewBuilder
    private var sourceSelectionSection: some View {
        Section("Khôi phục từ tệp thủ công") {
            Button {
                showingFileImporter = true
            } label: {
                Label("Chọn tệp .backup từ ứng dụng Tệp", systemImage: "folder")
            }
        }

        Section("Khôi phục từ Google Drive") {
            if !authService.isSignedIn {
                Text("Vui lòng đăng nhập đúng tài khoản Gmail đã sao lưu trước đó để tìm bản sao lưu trên Google Drive.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Button("Đăng nhập Gmail") {
                    Task {
                        do {
                            try await authService.signIn()
                            loadDriveBackups()
                        } catch {
                            errorMessage = error.localizedDescription
                        }
                    }
                }
            } else if isLoadingList {
                HStack {
                    ProgressView().padding(.trailing, 8)
                    Text("Đang tải danh sách bản sao lưu...")
                }
            } else if remoteFiles.isEmpty {
                Text("Chưa tìm thấy bản sao lưu nào trong thư mục Sổ Hụi/Backup.")
                    .foregroundColor(.secondary)
                Button("Tải lại") { loadDriveBackups() }
            } else {
                ForEach(remoteFiles) { file in
                    Button {
                        inspectRemoteFile(file)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(file.name)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundColor(.primary)
                                if let time = file.modifiedTime ?? file.createdTime {
                                    Text(VietnamCalendar.formatDisplayTimestamp(time))
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                            }
                            Spacer()
                            if let size = file.size, size > 0 {
                                Text("\(max(1, size / 1024)) KB")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func previewAndDecryptSection(_ preview: RestoreBackupPreview) -> some View {
        Section("Thông tin bản sao lưu") {
            LabeledContent("Tên tệp", value: preview.sourceName)
            LabeledContent("Ngày tạo", value: VietnamCalendar.formatDisplayTimestamp(preview.metadata.createdAt))
            LabeledContent("Phiên bản database", value: "v\(preview.metadata.schemaVersion)")
            LabeledContent("Số dây hụi", value: "\(preview.metadata.groupCount)")
            LabeledContent("Số hụi viên", value: "\(preview.metadata.memberCount)")
            LabeledContent("Kích thước tệp", value: "\(max(1, preview.encryptedFileSize / 1024)) KB")
        }

        Section("Mật khẩu giải mã") {
            SecureField("Nhập mật khẩu đã dùng khi sao lưu", text: $decryptionPassword)
        }

        Section {
            PrimaryButton("Khôi phục dữ liệu", systemImage: "arrow.counterclockwise.circle", isLoading: restoreService.isRestoring) {
                executeRestore(allowOverwrite: false)
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
        }
    }

    private func loadDriveBackups() {
        isLoadingList = true
        errorMessage = nil
        Task {
            do {
                let files = try await restoreService.listDriveBackups()
                await MainActor.run {
                    remoteFiles = files
                    isLoadingList = false
                }
            } catch {
                await MainActor.run {
                    isLoadingList = false
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func inspectRemoteFile(_ file: DriveRemoteFile) {
        isLoadingList = true
        errorMessage = nil
        Task {
            do {
                let preview = try await restoreService.downloadAndInspectDriveBackup(file)
                await MainActor.run {
                    selectedPreview = preview
                    isLoadingList = false
                }
            } catch {
                await MainActor.run {
                    isLoadingList = false
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func handleLocalFile(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let err):
            errorMessage = err.localizedDescription
        case .success(let urls):
            guard let url = urls.first else { return }
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            do {
                selectedPreview = try restoreService.inspectLocalBackupFile(at: url)
                errorMessage = nil
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func executeRestore(allowOverwrite: Bool) {
        guard let preview = selectedPreview else { return }
        guard !decryptionPassword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            errorMessage = "Vui lòng nhập mật khẩu giải mã."
            return
        }

        Task {
            do {
                _ = try await restoreService.restore(
                    preview: preview,
                    password: decryptionPassword,
                    allowOverwriteLocalData: allowOverwrite
                )
                await dependencies.notificationService.rescheduleUpcomingNotifications()
                await MainActor.run {
                    dependencies.preferences.refreshBackupFlags()
                    dependencies.preferences.showToast("Đã khôi phục toàn bộ dữ liệu thành công")
                    dismiss()
                }
            } catch RestoreServiceError.localDataConflictRequiresConfirmation {
                await MainActor.run {
                    showingConflictConfirm = true
                }
            } catch {
                await MainActor.run {
                    errorMessage = error.localizedDescription
                }
            }
        }
    }
}
