import SwiftUI

public struct UserGuideView: View {
    public init() {}

    public var body: some View {
        List {
            Section("1. Tạo dây hụi & Thêm hụi viên") {
                Text("• Vào tab \"Trang chủ\" hoặc \"Dây hụi\" -> nhấn \"Tạo dây hụi mới\".\n• Nhập tên dây, số tiền một phần, số kỳ, ngày bắt đầu và chu kỳ khui.\n• Có thể nhập nhanh nhiều phần hụi bằng cách dán danh sách nhiều dòng (VD: \"Bé Yến - 4\") hoặc nhập từ Excel/CSV.")
                    .font(.subheadline)
            }
            Section("2. Sử dụng Bảng theo dõi hụi") {
                Text("• Chạm vào một dây hụi để mở Bảng theo dõi dạng lưới.\n• Kéo ngang/dọc mượt mà; 2 cột đầu (Thứ tự, Tên) và 3 hàng tiêu đề (Năm, Kỳ, Ngày khui) luôn được cố định.\n• Chạm vào bất kỳ ô nào để nhập số tiền ăn hụi và ghi chú.")
                    .font(.subheadline)
            }
            Section("3. Xuất Excel, PDF & PNG") {
                Text("• Trong bảng theo dõi, nhấn nút Chia sẻ ở góc phải trên để xuất Excel (.xlsx thật), PDF Vector hoặc ảnh PNG.\n• Hỗ trợ lọc khoảng kỳ, xuất bảng trống, chọn A4/A3 ngang, hoặc chia ảnh PNG theo năm / mỗi 12 kỳ để gửi qua Zalo.")
                    .font(.subheadline)
            }
            Section("4. Sao lưu & Đổi iPhone mới") {
                Text("• Vào Cài đặt -> Google Drive để kết nối Gmail cá nhân và đặt mật khẩu mã hóa.\n• Dữ liệu được mã hóa AES-256-GCM trên iPhone rồi tự động sao lưu vào thư mục \"Sổ Hụi/Backup/\".\n• Khi đổi máy mới, cài lại app -> kết nối lại Gmail -> chọn bản sao lưu và nhập mật khẩu để khôi phục.")
                    .font(.subheadline)
            }
        }
        .navigationTitle("Hướng dẫn sử dụng")
    }
}

public struct PrivacyPolicyView: View {
    public init() {}

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Chính sách bảo mật – Sổ Hụi")
                    .font(.title3.weight(.bold))

                Text("1. Lưu trữ hoàn toàn trên thiết bị")
                    .font(.headline)
                Text("Sổ Hụi là ứng dụng cá nhân hoạt động offline. Toàn bộ thông tin dây hụi, danh sách hụi viên và lịch sử ăn hụi được lưu trực tiếp trong cơ sở dữ liệu SQLite trên iPhone của bạn, được bảo vệ bởi cơ chế iOS Data Protection.")

                Text("2. Không máy chủ trung gian, không theo dõi")
                    .font(.headline)
                Text("Ứng dụng không có máy chủ riêng, không chứa quảng cáo và không gửi dữ liệu cá nhân hay số tiền hụi đến bất kỳ bên thứ ba hoặc dịch vụ phân tích nào.")

                Text("3. Quyền Google Drive tối thiểu")
                    .font(.headline)
                Text("Khi bạn chủ động bật sao lưu Google Drive, ứng dụng chỉ sử dụng quyền `https://www.googleapis.com/auth/drive.file` để tạo và quản lý các tệp sao lưu của chính ứng dụng trong thư mục \"Sổ Hụi/\". Tất cả bản sao lưu đều được mã hóa AES-256-GCM bằng mật khẩu riêng do bạn đặt trước khi tải lên.")
            }
            .padding()
        }
        .navigationTitle("Chính sách bảo mật")
    }
}

public struct LicensesView: View {
    public init() {}

    public var body: some View {
        List {
            LicenseRow(
                name: "GRDB.swift",
                license: "MIT License",
                description: "Thư viện truy cập SQLite an toàn, hỗ trợ WAL mode, migrations và SQLite Online Backup API."
            )
            LicenseRow(
                name: "GoogleSignIn-iOS",
                license: "Apache License 2.0",
                description: "SDK xác thực OAuth 2.0 chính thức của Google cho iOS."
            )
            LicenseRow(
                name: "ZIPFoundation",
                license: "MIT License",
                description: "Thư viện nén/giải nén chuẩn ZIP thuần Swift dùng để đọc và ghi tệp Excel .xlsx (ECMA-376 OOXML)."
            )
        }
        .navigationTitle("Giấy phép mã nguồn mở")
    }
}

private struct LicenseRow: View {
    let name: String
    let license: String
    let description: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(name).font(.headline)
                Spacer()
                Text(license).font(.caption).foregroundColor(.secondary)
            }
            Text(description)
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding(.vertical, 3)
    }
}

#if DEBUG
public struct DebugDiagnosticsView: View {
    @State private var logs: [String] = []

    public init() {}

    public var body: some View {
        List {
            if logs.isEmpty {
                Text("Chưa có nhật ký chẩn đoán.")
                    .foregroundColor(.secondary)
            } else {
                ForEach(Array(logs.reversed().enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(.caption2.monospaced())
                        .textSelection(.enabled)
                }
            }
        }
        .navigationTitle("Chẩn đoán Debug")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Xóa") {
                    AppLogger.shared.clearDebugLogs()
                    logs = []
                }
            }
        }
        .onAppear {
            logs = AppLogger.shared.recentDebugLogs()
        }
    }
}
#endif
