import SwiftUI

public struct DashboardView: View {
    @ObservedObject private var dependencies: AppDependencies
    @ObservedObject private var preferences: AppPreferences
    @ObservedObject private var authService: GoogleAuthService
    @ObservedObject private var backupService: BackupService
    @StateObject private var viewModel: DashboardViewModel
    @Binding private var selectedTab: AppTab

    @State private var showingCreateGroup = false
    @State private var selectedGroupForDetail: HuiGroup?

    public init(dependencies: AppDependencies, selectedTab: Binding<AppTab>) {
        self.dependencies = dependencies
        self.preferences = dependencies.preferences
        self.authService = dependencies.googleAuthService
        self.backupService = dependencies.backupService
        self._viewModel = StateObject(wrappedValue: DashboardViewModel(dependencies: dependencies))
        self._selectedTab = selectedTab
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    summaryCardsSection
                    nextOpeningCard
                    createNewGroupButton
                    upcomingListSection
                    recentGroupsSection
                    googleDriveStatusCard
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .background(SoHuiTheme.pageBackground)
            .navigationTitle("Sổ Hụi")
            .onAppear { viewModel.reload() }
            .refreshable { viewModel.reload() }
            .sheet(isPresented: $showingCreateGroup, onDismiss: {
                viewModel.reload()
            }) {
                HuiGroupEditorView(dependencies: dependencies, editingGroup: nil) { createdGroup in
                    selectedGroupForDetail = createdGroup
                }
            }
            .navigationDestination(item: $selectedGroupForDetail) { group in
                HuiGridScreen(dependencies: dependencies, group: group)
            }
        }
    }

    // MARK: - Thẻ đếm số dây đang hoạt động & đã kết thúc

    private var summaryCardsSection: some View {
        HStack(spacing: 12) {
            SummaryCountCard(
                title: "Đang hoạt động",
                count: viewModel.activeCount,
                systemImage: "play.circle.fill",
                tint: SoHuiTheme.primaryGreen
            )
            SummaryCountCard(
                title: "Đã kết thúc",
                count: viewModel.completedCount,
                systemImage: "checkmark.seal.fill",
                tint: .secondary
            )
        }
    }

    // MARK: - Ngày khui hụi tiếp theo

    private var nextOpeningCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Ngày khui hụi tiếp theo", systemImage: "calendar.badge.clock")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(SoHuiTheme.primaryGreen)

            if let item = viewModel.nextOpeningItem {
                Button {
                    selectedGroupForDetail = item.group
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.group.name)
                                .font(.headline)
                                .foregroundColor(.primary)
                            Text("Kỳ \(item.nextPeriod.periodNumber) • \(VietnamCalendar.formatFullSlash(item.nextPeriod.openingDate))")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .foregroundColor(.secondary)
                    }
                }
                .buttonStyle(.plain)
            } else {
                Text("Chưa có lịch khui sắp tới.")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SoHuiTheme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: - Nút Tạo dây hụi mới

    private var createNewGroupButton: some View {
        PrimaryButton("Tạo dây hụi mới", systemImage: "plus.circle.fill") {
            showingCreateGroup = true
        }
    }

    // MARK: - Danh sách dây hụi sắp đến ngày khui

    private var upcomingListSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Sắp đến ngày khui")
                    .font(.headline)
                Spacer()
                if !viewModel.upcomingOpenings.isEmpty {
                    Button("Xem tất cả") {
                        selectedTab = .groups
                    }
                    .font(.subheadline)
                }
            }

            if viewModel.upcomingOpenings.isEmpty {
                Text("Không có dây hụi nào sắp khui.")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(SoHuiTheme.cardBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(viewModel.upcomingOpenings.enumerated()), id: \.element.id) { index, item in
                        Button {
                            selectedGroupForDetail = item.group
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.group.name)
                                        .font(.body.weight(.medium))
                                        .foregroundColor(.primary)
                                    Text("Kỳ \(item.nextPeriod.periodNumber) • Phần \(CurrencyFormatter.format(item.group.amount, style: preferences.amountDisplayStyle))")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                                Text(VietnamCalendar.formatFullSlash(item.nextPeriod.openingDate))
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundColor(SoHuiTheme.primaryGreen)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                        }
                        .buttonStyle(.plain)

                        if index < viewModel.upcomingOpenings.count - 1 {
                            Divider().padding(.leading, 16)
                        }
                    }
                }
                .background(SoHuiTheme.cardBackground)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
    }

    // MARK: - Danh sách dây hụi gần đây

    private var recentGroupsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Dây hụi gần đây")
                .font(.headline)

            if viewModel.recentGroups.isEmpty {
                EmptyStateView(
                    systemImage: "doc.text.magnifyingglass",
                    title: "Chưa có dây hụi nào",
                    message: "Bấm \"Tạo dây hụi mới\" để bắt đầu quản lý, hoặc bật dữ liệu mẫu trong Cài đặt để xem thử.",
                    actionTitle: "Tạo dây hụi đầu tiên"
                ) {
                    showingCreateGroup = true
                }
                .background(SoHuiTheme.cardBackground)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(viewModel.recentGroups.enumerated()), id: \.element.id) { index, group in
                        Button {
                            selectedGroupForDetail = group
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(group.name)
                                        .font(.body.weight(.medium))
                                        .foregroundColor(.primary)
                                    Text("\(group.totalShares) phần • \(group.totalPeriods) kỳ • \(group.frequencyDescription)")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                                Text(group.status.displayName)
                                    .font(.caption.weight(.medium))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(group.status == .active ? SoHuiTheme.softGreenBackground : Color.secondary.opacity(0.15))
                                    .foregroundColor(group.status == .active ? SoHuiTheme.primaryGreen : .secondary)
                                    .clipShape(Capsule())
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                        }
                        .buttonStyle(.plain)

                        if index < viewModel.recentGroups.count - 1 {
                            Divider().padding(.leading, 16)
                        }
                    }
                }
                .background(SoHuiTheme.cardBackground)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
    }

    // MARK: - Trạng thái sao lưu Google Drive

    private var googleDriveStatusCard: some View {
        Button {
            selectedTab = .settings
        } label: {
            HStack(spacing: 12) {
                Image(systemName: preferences.autoBackupEnabled ? "icloud.and.arrow.up.fill" : "icloud.slash")
                    .font(.title3)
                    .foregroundColor(preferences.autoBackupEnabled ? SoHuiTheme.primaryGreen : .secondary)

                VStack(alignment: .leading, spacing: 3) {
                    Text("Sao lưu Google Drive")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.primary)
                    Text(driveStatusSubtitle)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding(16)
            .background(SoHuiTheme.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var driveStatusSubtitle: String {
        if !authService.isSignedIn {
            return "Chưa kết nối Gmail – Bấm vào Cài đặt để bật sao lưu tự động"
        }
        if backupService.isBackingUp {
            return "Đang tải bản sao lưu lên Google Drive..."
        }
        if !backupService.isOnline {
            return preferences.hasPendingBackup
                ? "Đang ngoại tuyến – Chờ có mạng để sao lưu thay đổi mới"
                : "Đang ngoại tuyến (\(authService.signedInEmail ?? ""))"
        }
        if preferences.hasPendingBackup {
            return "Có thay đổi mới đang chờ sao lưu lên Google Drive"
        }
        if let last = preferences.lastBackupTimestamp {
            return "Đã sao lưu (\(authService.signedInEmail ?? "Gmail")): \(VietnamCalendar.formatDisplayTimestamp(last))"
        }
        return "Đã kết nối \(authService.signedInEmail ?? "Gmail") – Sẵn sàng sao lưu"
    }
}

private struct SummaryCountCard: View {
    let title: String
    let count: Int
    let systemImage: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: systemImage)
                    .foregroundColor(tint)
                Spacer()
                Text("\(count)")
                    .font(.system(.title, design: .rounded).weight(.bold))
                    .foregroundColor(.primary)
            }
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundColor(.secondary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SoHuiTheme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
