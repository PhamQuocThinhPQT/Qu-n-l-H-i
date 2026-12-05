import SwiftUI

/// Cấu hình tùy chọn xuất Excel (.xlsx), PDF Vector và ảnh PNG.
public struct ExportOptionsSheet: View {
    public enum PNGResolutionChoice: String, CaseIterable, Identifiable {
        case standard = "Tiêu chuẩn"
        case hd = "HD"
        case high = "Chất lượng cao"
        case ultra4K = "4K"
        case custom = "Tùy chỉnh"

        public var id: String { rawValue }
    }

    public enum PNGSliceChoice: String, CaseIterable, Identifiable {
        case singleFull = "1 ảnh toàn bộ"
        case byYear = "Chia theo năm"
        case every12 = "Chia mỗi 12 kỳ"
        case customRange = "Theo khoảng kỳ"

        public var id: String { rawValue }
    }

    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var dependencies: AppDependencies
    public let primaryGroupId: String
    public let initialFormat: ExportFormat

    @State private var format: ExportFormat
    @State private var includeDrawData: Bool = true
    @State private var amountStyle: AmountDisplayStyle
    @State private var filterPeriodRange: Bool = false
    @State private var startPeriod: Int = 1
    @State private var endPeriod: Int = 1
    @State private var maxPeriods: Int = 1

    // Excel multi-group
    @State private var exportAllGroups: Bool = false
    @State private var availableGroups: [HuiGroup] = []
    @State private var selectedGroupIds: Set<String> = []

    // PDF / Excel paper
    @State private var paperSize: ExportPaperSize = .auto

    // PNG options
    @State private var pngResolutionChoice: PNGResolutionChoice = .high
    @State private var customWidthPx: Int = 3000
    @State private var pngSliceChoice: PNGSliceChoice = .singleFull

    @State private var isExporting: Bool = false
    @State private var errorMessage: String?
    @State private var exportedResult: ExportOutputFile?

    public init(dependencies: AppDependencies, groupId: String, initialFormat: ExportFormat = .excel) {
        self.dependencies = dependencies
        self.primaryGroupId = groupId
        self.initialFormat = initialFormat
        self._format = State(initialValue: initialFormat)
        self._amountStyle = State(initialValue: dependencies.preferences.amountDisplayStyle)
    }

    public var body: some View {
        NavigationStack {
            Form {
                Section("Định dạng xuất") {
                    Picker("Định dạng", selection: $format) {
                        ForEach(ExportFormat.allCases) { f in
                            Text(f.displayName).tag(f)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Section("Nội dung bảng") {
                    Toggle("Bao gồm dữ liệu ăn hụi đã nhập", isOn: $includeDrawData)
                    if !includeDrawData {
                        Text("Sẽ xuất bảng trống sạch để in hoặc ghi tay.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }

                    Picker("Hiển thị số tiền", selection: $amountStyle) {
                        ForEach(AmountDisplayStyle.allCases) { s in
                            Text(s.displayName).tag(s)
                        }
                    }

                    Toggle("Chỉ xuất một khoảng kỳ", isOn: $filterPeriodRange)
                    if filterPeriodRange {
                        Stepper("Từ kỳ: \(startPeriod)", value: $startPeriod, in: 1...max(1, endPeriod))
                        Stepper("Đến kỳ: \(endPeriod)", value: $endPeriod, in: startPeriod...max(1, maxPeriods))
                    }
                }

                if format == .excel {
                    Section("Phạm vi dây hụi (Excel)") {
                        Toggle("Xuất toàn bộ các dây hụi (mỗi dây 1 sheet)", isOn: $exportAllGroups)
                        if !exportAllGroups && availableGroups.count > 1 {
                            ForEach(availableGroups) { g in
                                Toggle(g.name, isOn: Binding(
                                    get: { selectedGroupIds.contains(g.id) },
                                    set: { isOn in
                                        if isOn { selectedGroupIds.insert(g.id) }
                                        else if selectedGroupIds.count > 1 { selectedGroupIds.remove(g.id) }
                                    }
                                ))
                            }
                        }
                    }
                }

                if format == .pdf || format == .excel {
                    Section("Khổ giấy in ngang") {
                        Picker("Khổ giấy", selection: $paperSize) {
                            ForEach(ExportPaperSize.allCases) { p in
                                if format == .excel && p == .singlePageFit {
                                    EmptyView()
                                } else {
                                    Text(p.displayName).tag(p)
                                }
                            }
                        }
                    }
                }

                if format == .png {
                    Section("Chất lượng & Chia ảnh PNG") {
                        Picker("Độ phân giải", selection: $pngResolutionChoice) {
                            ForEach(PNGResolutionChoice.allCases) { preset in
                                Text(preset.rawValue).tag(preset)
                            }
                        }
                        if pngResolutionChoice == .custom {
                            Stepper("Chiều rộng: \(customWidthPx) px", value: $customWidthPx, in: 1000...6000, step: 200)
                        }

                        Picker("Bố cục ảnh", selection: $pngSliceChoice) {
                            ForEach(PNGSliceChoice.allCases) { slice in
                                Text(slice.rawValue).tag(slice)
                            }
                        }
                    }
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage).foregroundColor(.red)
                    }
                }

                Section {
                    PrimaryButton("Xuất & Xem trước", systemImage: "doc.richtext", isLoading: isExporting) {
                        runExport()
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
            }
            .navigationTitle("Xuất bảng theo dõi")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Đóng") { dismiss() }
                }
            }
            .onAppear(perform: loadInitialState)
            .sheet(item: $exportedResult) { result in
                ExportPreviewView(output: result)
            }
        }
    }

    private func loadInitialState() {
        availableGroups = (try? dependencies.huiGroupRepository.fetchAll(status: nil, includeDeleted: false)) ?? []
        selectedGroupIds = [primaryGroupId]
        if let current = availableGroups.first(where: { $0.id == primaryGroupId }) {
            maxPeriods = max(1, current.totalPeriods)
            endPeriod = maxPeriods
        }
    }

    private func runExport() {
        isExporting = true
        errorMessage = nil

        let range: ClosedRange<Int>? = filterPeriodRange ? (startPeriod...endPeriod) : nil
        let resolution: PNGResolutionPreset
        switch pngResolutionChoice {
        case .standard: resolution = .standard
        case .hd: resolution = .hd
        case .high: resolution = .high
        case .ultra4K: resolution = .ultra4K
        case .custom: resolution = .custom(widthPx: customWidthPx)
        }

        let sliceMode: PNGSliceMode
        switch pngSliceChoice {
        case .singleFull: sliceMode = .singleFullImage
        case .byYear: sliceMode = .byYear
        case .every12: sliceMode = .every12Periods
        case .customRange: sliceMode = .customRange(startPeriod: startPeriod, endPeriod: endPeriod)
        }

        let options = ExportOptions(
            format: format,
            periodRange: range,
            includeDrawData: includeDrawData,
            amountStyle: amountStyle,
            paperSize: paperSize,
            pngResolution: resolution,
            pngSliceMode: sliceMode,
            exportAllGroups: exportAllGroups
        )

        Task {
            do {
                let output: ExportOutputFile
                switch format {
                case .excel:
                    let targetIds: [String] = exportAllGroups
                        ? availableGroups.map(\.id)
                        : availableGroups.map(\.id).filter { selectedGroupIds.contains($0) }
                    let reports = try targetIds.map { try dependencies.huiGroupService.buildReportModel(groupId: $0) }
                    output = try await dependencies.excelExportService.export(reports: reports, options: options)

                case .png:
                    let report = try dependencies.huiGroupService.buildReportModel(groupId: primaryGroupId)
                    output = try await dependencies.pngExportService.export(report: report, options: options)

                case .pdf:
                    let report = try dependencies.huiGroupService.buildReportModel(groupId: primaryGroupId)
                    output = try await dependencies.pdfExportService.export(report: report, options: options)
                }

                await MainActor.run {
                    isExporting = false
                    exportedResult = output
                    SoHuiTheme.triggerSuccessHaptic()
                }
            } catch {
                await MainActor.run {
                    isExporting = false
                    errorMessage = error.localizedDescription
                }
            }
        }
    }
}
