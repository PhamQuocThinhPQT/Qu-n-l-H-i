import SwiftUI

/// Đặt hoặc đổi mật khẩu mã hóa sao lưu (dùng để giải mã khi khôi phục trên iPhone mới).
public struct BackupPasswordSetupSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var dependencies: AppDependencies
    public let onSaved: () -> Void

    @State private var password: String = ""
    @State private var confirmPassword: String = ""
    @State private var errorMessage: String?

    public init(dependencies: AppDependencies, onSaved: @escaping () -> Void = {}) {
        self.dependencies = dependencies
        self.onSaved = onSaved
    }

    public var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("Nhập mật khẩu mã hóa (tối thiểu 6 ký tự)", text: $password)
                    SecureField("Nhập lại mật khẩu", text: $confirmPassword)
                } header: {
                    Text("Mật khẩu sao lưu & khôi phục")
                } footer: {
                    Text("Dữ liệu sẽ được mã hóa AES-256-GCM trước khi tải lên Google Drive. Hãy ghi nhớ mật khẩu này vì bạn sẽ cần nhập lại khi khôi phục trên iPhone mới.")
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage).foregroundColor(.red)
                    }
                }

                Section {
                    PrimaryButton("Lưu mật khẩu mã hóa") {
                        savePassword()
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
            }
            .navigationTitle("Mật khẩu sao lưu")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Hủy") { dismiss() }
                }
            }
        }
    }

    private func savePassword() {
        let trimmed = password.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 6 else {
            errorMessage = "Mật khẩu phải có ít nhất 6 ký tự."
            return
        }
        guard trimmed == confirmPassword.trimmingCharacters(in: .whitespacesAndNewlines) else {
            errorMessage = "Mật khẩu nhập lại không khớp."
            return
        }
        do {
            try dependencies.backupService.setBackupPassword(trimmed)
            dependencies.preferences.showToast("Đã lưu mật khẩu mã hóa sao lưu")
            onSaved()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
