import SwiftUI

public struct BackupHistoryView: View {
    @ObservedObject private var dependencies: AppDependencies
    @State private var records: [BackupHistoryRecord] = []

    public init(dependencies: AppDependencies) {
        self.dependencies = dependencies
    }

    public var body: some View {
        List {
            if records.isEmpty {
                Text("Chưa có lịch sử sao lưu nào.")
                    .foregroundColor(.secondary)
            } else {
                ForEach(records) { record in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text(record.backupFilename)
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            Text(record.status.displayName)
                                .font(.caption.weight(.medium))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(statusBackground(record.status))
                                .foregroundColor(statusForeground(record.status))
                                .clipShape(Capsule())
                        }

                        HStack {
                            Text(VietnamCalendar.formatDisplayTimestamp(record.uploadedAt ?? record.createdAt))
                            Spacer()
                            if record.fileSize > 0 {
                                Text("\(max(1, record.fileSize / 1024)) KB")
                            }
                        }
                        .font(.caption)
                        .foregroundColor(.secondary)

                        if let err = record.errorMessage, !err.isEmpty {
                            Text(err)
                                .font(.caption2)
                                .foregroundColor(.red)
                        }
                    }
                    .padding(.vertical, 3)
                }
            }
        }
        .navigationTitle("Lịch sử sao lưu")
        .onAppear(perform: reload)
        .refreshable { reload() }
    }

    private func reload() {
        records = (try? dependencies.backupHistoryRepository.fetchAll()) ?? []
    }

    private func statusBackground(_ status: BackupStatus) -> Color {
        switch status {
        case .success: return SoHuiTheme.softGreenBackground
        case .failed: return Color.red.opacity(0.14)
        case .pending, .uploading: return Color.orange.opacity(0.14)
        }
    }

    private func statusForeground(_ status: BackupStatus) -> Color {
        switch status {
        case .success: return SoHuiTheme.primaryGreen
        case .failed: return .red
        case .pending, .uploading: return .orange
        }
    }
}
