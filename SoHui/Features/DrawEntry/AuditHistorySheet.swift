import SwiftUI

/// Hiển thị lịch sử thay đổi ăn hụi và cho phép hoàn tác thao tác nhầm.
public struct AuditHistorySheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var dependencies: AppDependencies
    public let groupId: String
    public let onUndone: () -> Void

    @State private var items: [DrawAuditDisplayItem] = []
    @State private var pendingUndoItem: DrawAuditDisplayItem?
    @State private var errorMessage: String?

    public init(dependencies: AppDependencies, groupId: String, onUndone: @escaping () -> Void) {
        self.dependencies = dependencies
        self.groupId = groupId
        self.onUndone = onUndone
    }

    public var body: some View {
        NavigationStack {
            List {
                if let errorMessage {
                    Text(errorMessage).foregroundColor(.red)
                }

                if items.isEmpty {
                    Text("Chưa có lịch sử chỉnh sửa ăn hụi nào.")
                        .foregroundColor(.secondary)
                } else {
                    ForEach(items) { item in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(item.summary)
                                .font(.subheadline.weight(.medium))

                            HStack {
                                Text(VietnamCalendar.formatDisplayTimestamp(item.log.createdAt))
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                Spacer()
                                if item.canUndo {
                                    Button("Hoàn tác") {
                                        pendingUndoItem = item
                                    }
                                    .font(.caption.weight(.semibold))
                                    .buttonStyle(.bordered)
                                    .tint(SoHuiTheme.primaryGreen)
                                }
                            }
                        }
                        .padding(.vertical, 3)
                    }
                }
            }
            .navigationTitle("Lịch sử thay đổi")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Đóng") { dismiss() }
                }
            }
            .onAppear(perform: reload)
            .confirmationDialog(
                "Hoàn tác thao tác này?",
                isPresented: Binding(
                    get: { pendingUndoItem != nil },
                    set: { if !$0 { pendingUndoItem = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("Xác nhận hoàn tác") {
                    if let target = pendingUndoItem {
                        performUndo(target)
                    }
                    pendingUndoItem = nil
                }
                Button("Hủy", role: .cancel) {
                    pendingUndoItem = nil
                }
            } message: {
                Text(pendingUndoItem?.summary ?? "")
            }
        }
    }

    private func reload() {
        do {
            items = try dependencies.huiDrawService.fetchAuditHistory(groupId: groupId)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func performUndo(_ item: DrawAuditDisplayItem) {
        do {
            try dependencies.huiDrawService.undoAuditLog(logId: item.log.id)
            dependencies.preferences.showToast("Đã hoàn tác thao tác")
            reload()
            onUndone()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
