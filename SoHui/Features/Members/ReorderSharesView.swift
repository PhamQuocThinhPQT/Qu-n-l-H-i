import SwiftUI

/// Kéo thả để thay đổi thứ tự các phần hụi trong bảng theo dõi.
public struct ReorderSharesView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var dependencies: AppDependencies
    public let groupId: String

    @State private var items: [GroupShareDetail] = []
    @State private var errorMessage: String?

    public init(dependencies: AppDependencies, groupId: String) {
        self.dependencies = dependencies
        self.groupId = groupId
    }

    public var body: some View {
        NavigationStack {
            List {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    HStack {
                        Text("\(index + 1)")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.secondary)
                            .frame(width: 30, alignment: .leading)
                        Text(item.member.displayName)
                            .font(.body)
                        Spacer()
                        Text("Phần #\(item.share.shareNumber)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                .onMove { source, destination in
                    items.move(fromOffsets: source, toOffset: destination)
                }

                if let errorMessage {
                    Text(errorMessage).foregroundColor(.red)
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Sắp xếp thứ tự phần")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Hủy") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Lưu thứ tự") {
                        saveOrder()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                items = (try? dependencies.memberService.fetchGroupSharesWithMembers(groupId: groupId)) ?? []
            }
        }
    }

    private func saveOrder() {
        do {
            try dependencies.memberService.reorderShares(
                groupId: groupId,
                orderedShareIds: items.map(\.share.id)
            )
            dependencies.preferences.showToast("Đã cập nhật thứ tự phần hụi")
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
