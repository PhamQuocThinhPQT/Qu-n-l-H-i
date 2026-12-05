import SwiftUI

/// Màn hình Bảng theo dõi hụi (trọng tâm của ứng dụng):
/// - Tiêu đề chuẩn: BẢNG THEO DÕI HỤI THÁNG ... / Ngày bắt đầu – Ngày kết thúc.
/// - Lưới UICollectionView cố định 3 hàng tiêu đề (Năm / Kỳ / Ngày khui) + 2 cột trái (Thứ tự / Tên).
/// - Hỗ trợ tìm kiếm & cuộn đến đúng hụi viên, nhảy đến kỳ hiện tại, phóng to/thu nhỏ, toàn màn hình, xoay ngang.
/// - Chạm vào ô mở DrawEntrySheet để nhập/sửa/xóa dấu ăn hụi.
public struct HuiGridScreen: View {
    @ObservedObject private var dependencies: AppDependencies
    @ObservedObject private var preferences: AppPreferences
    @StateObject private var viewModel: HuiGridViewModel

    @State private var showingSearchField = false
    @State private var showingAuditHistory = false
    @State private var showingExportSheet = false
    @State private var showingQuickAddShares = false
    @State private var showingReorderShares = false
    @State private var showingScheduleEditor = false
    @State private var showingGroupOverview = false
    @State private var exportInitialFormat: ExportFormat = .excel

    public init(dependencies: AppDependencies, group: HuiGroup) {
        self.dependencies = dependencies
        self.preferences = dependencies.preferences
        self._viewModel = StateObject(wrappedValue: HuiGridViewModel(dependencies: dependencies, groupId: group.id))
    }

    public var body: some View {
        VStack(spacing: 0) {
            if let report = viewModel.report {
                if !viewModel.isFullscreen {
                    titleHeader(report: report)
                    toolbarBar
                    if showingSearchField {
                        searchMemberBar
                    }
                    Divider()
                }

                if report.rows.isEmpty {
                    EmptyStateView(
                        systemImage: "person.3",
                        title: "Chưa có phần hụi nào",
                        message: "Hãy thêm danh sách hụi viên và số phần tham gia để hiển thị bảng theo dõi.",
                        actionTitle: "Thêm hụi viên / phần hụi"
                    ) {
                        showingQuickAddShares = true
                    }
                } else {
                    ZStack(alignment: .topTrailing) {
                        HuiGridCollectionView(
                            report: report,
                            amountStyle: preferences.amountDisplayStyle,
                            zoomScale: $viewModel.zoomScale,
                            highlightedShareId: viewModel.highlightedShareId,
                            scrollRequest: viewModel.scrollRequest
                        ) { rowIndex, periodIndex in
                            viewModel.selectCell(rowIndex: rowIndex, periodIndex: periodIndex)
                        }

                        if viewModel.isFullscreen {
                            Button {
                                withAnimation { viewModel.isFullscreen = false }
                            } label: {
                                Label("Thoát toàn màn hình", systemImage: "arrow.down.right.and.arrow.up.left")
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(.ultraThinMaterial)
                                    .clipShape(Capsule())
                            }
                            .padding(12)
                        }
                    }
                }
            } else if let error = viewModel.errorMessage {
                EmptyStateView(systemImage: "exclamationmark.triangle", title: "Không tải được bảng", message: error)
            } else {
                ProgressView("Đang tải bảng theo dõi...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle(viewModel.report?.group.name ?? "Bảng theo dõi")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarHidden(viewModel.isFullscreen)
        .toolbar(viewModel.isFullscreen ? .hidden : .visible, for: .tabBar)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    exportInitialFormat = .excel
                    showingExportSheet = true
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }
                .accessibilityLabel("Xuất bảng theo dõi")

                Menu {
                    Button {
                        showingQuickAddShares = true
                    } label: {
                        Label("Thêm nhanh hụi viên / phần hụi", systemImage: "person.badge.plus")
                    }
                    Button {
                        showingReorderShares = true
                    } label: {
                        Label("Kéo thả sắp xếp thứ tự phần", systemImage: "arrow.up.arrow.down")
                    }
                    Button {
                        showingScheduleEditor = true
                    } label: {
                        Label("Xem & sửa lịch khui từng kỳ", systemImage: "calendar")
                    }
                    Button {
                        showingAuditHistory = true
                    } label: {
                        Label("Lịch sử thay đổi & Hoàn tác", systemImage: "clock.arrow.circlepath")
                    }
                    Divider()
                    Button {
                        showingGroupOverview = true
                    } label: {
                        Label("Thông tin & Chỉnh sửa dây hụi", systemImage: "info.circle")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .onAppear { viewModel.reload() }
        .sheet(item: $viewModel.selectedCellContext) { context in
            DrawEntrySheet(dependencies: dependencies, context: context) {
                viewModel.reload()
            }
        }
        .sheet(isPresented: $showingAuditHistory) {
            AuditHistorySheet(dependencies: dependencies, groupId: viewModel.groupId) {
                viewModel.reload()
            }
        }
        .sheet(isPresented: $showingExportSheet) {
            ExportOptionsSheet(dependencies: dependencies, groupId: viewModel.groupId, initialFormat: exportInitialFormat)
        }
        .sheet(isPresented: $showingQuickAddShares, onDismiss: { viewModel.reload() }) {
            QuickAddSharesSheet(dependencies: dependencies, groupId: viewModel.groupId)
        }
        .sheet(isPresented: $showingReorderShares, onDismiss: { viewModel.reload() }) {
            ReorderSharesView(dependencies: dependencies, groupId: viewModel.groupId)
        }
        .navigationDestination(isPresented: $showingScheduleEditor) {
            PeriodScheduleEditorView(dependencies: dependencies, groupId: viewModel.groupId)
        }
        .navigationDestination(isPresented: $showingGroupOverview) {
            if let group = viewModel.report?.group {
                HuiGroupDetailOverviewView(dependencies: dependencies, group: group)
            }
        }
    }

    private func titleHeader(report: HuiGridReportModel) -> some View {
        VStack(spacing: 3) {
            Text(report.titleText)
                .font(.subheadline.weight(.bold))
                .multilineTextAlignment(.center)
                .foregroundColor(.primary)
            Text(report.subtitleDateRange)
                .font(.caption)
                .multilineTextAlignment(.center)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(SoHuiTheme.cardBackground)
    }

    private var toolbarBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button {
                    withAnimation { showingSearchField.toggle() }
                } label: {
                    Label("Tìm tên", systemImage: "magnifyingglass")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    viewModel.jumpToCurrentPeriod()
                } label: {
                    Label("Kỳ hiện tại", systemImage: "location.fill")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(SoHuiTheme.primaryGreen)

                Button {
                    let next: AmountDisplayStyle = (preferences.amountDisplayStyle == .compact) ? .full : .compact
                    preferences.setAmountDisplayStyle(next)
                } label: {
                    Label(preferences.amountDisplayStyle == .compact ? "850k" : "850.000đ", systemImage: "dongsign.circle")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                HStack(spacing: 4) {
                    Button { viewModel.zoomOut() } label: { Image(systemName: "minus.magnifyingglass") }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button { viewModel.resetZoom() } label: {
                        Text("\(Int((viewModel.zoomScale * 100).rounded()))%")
                            .font(.caption.monospacedDigit())
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    Button { viewModel.zoomIn() } label: { Image(systemName: "plus.magnifyingglass") }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }

                Button {
                    withAnimation { viewModel.isFullscreen = true }
                } label: {
                    Label("Toàn màn hình", systemImage: "arrow.up.left.and.arrow.down.right")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
        }
        .background(SoHuiTheme.pageBackground)
    }

    private var searchMemberBar: some View {
        HStack(spacing: 8) {
            TextField("Nhập tên hụi viên để cuộn đến...", text: $viewModel.searchMemberQuery)
                .textFieldStyle(.roundedBorder)
                .submitLabel(.search)
                .onSubmit {
                    viewModel.searchAndScrollToMember()
                }

            Button("Đi tới") {
                viewModel.searchAndScrollToMember()
            }
            .buttonStyle(.borderedProminent)
            .tint(SoHuiTheme.primaryGreen)
            .controlSize(.small)

            if viewModel.highlightedShareId != nil {
                Button("Bỏ chọn") {
                    viewModel.highlightedShareId = nil
                    viewModel.searchMemberQuery = ""
                }
                .font(.caption)
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
        .background(SoHuiTheme.pageBackground)
    }
}
