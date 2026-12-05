import SwiftUI
import UniformTypeIdentifiers

/// Hỗ trợ đầy đủ 4 cách thêm nhanh hụi viên & phần hụi vào dây:
/// 1. Nhập từng người + số phần
/// 2. Dán danh sách nhiều dòng ("Bé Yến - 4", "Chị Hồng x2", hoặc lặp nhiều dòng)
/// 3. Chọn lại hụi viên đã tồn tại
/// 4. Import từ tệp CSV hoặc Excel (.xlsx)
public struct QuickAddSharesSheet: View {
    public enum Mode: String, CaseIterable, Identifiable {
        case single = "Từng người"
        case multiline = "Dán danh sách"
        case existing = "Chọn sẵn"
        case importFile = "Excel / CSV"

        public var id: String { rawValue }
    }

    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var dependencies: AppDependencies
    public let groupId: String

    @State private var mode: Mode = .single
    @State private var singleName: String = ""
    @State private var singlePhone: String = ""
    @State private var singleShareCount: Int = 1

    @State private var multilineText: String = ""
    @State private var existingMembers: [Member] = []
    @State private var selectedMemberCounts: [String: Int] = [:]

    @State private var importedPreview: [ParsedShareImportRow] = []
    @State private var showingFileImporter = false
    @State private var errorMessage: String?

    public init(dependencies: AppDependencies, groupId: String) {
        self.dependencies = dependencies
        self.groupId = groupId
    }

    public var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Chế độ thêm", selection: $mode) {
                    ForEach(Mode.allCases) { m in
                        Text(m.rawValue).tag(m)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)

                Form {
                    switch mode {
                    case .single:
                        singleEntrySection
                    case .multiline:
                        multilineSection
                    case .existing:
                        existingMembersSection
                    case .importFile:
                        importFileSection
                    }

                    if let errorMessage {
                        Section {
                            Text(errorMessage)
                                .foregroundColor(.red)
                        }
                    }
                }
            }
            .navigationTitle("Thêm phần hụi")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Đóng") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Thêm vào dây") {
                        submit()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                existingMembers = (try? dependencies.memberRepository.fetchAll()) ?? []
            }
            .fileImporter(
                isPresented: $showingFileImporter,
                allowedContentTypes: [
                    .commaSeparatedText,
                    .plainText,
                    UTType(filenameExtension: "xlsx") ?? .data
                ],
                allowsMultipleSelection: false
            ) { result in
                handleFileSelection(result)
            }
        }
    }

    private var singleEntrySection: some View {
        Section("Nhập từng người") {
            TextField("Tên hụi viên (VD: Bé Yến)", text: $singleName)
            TextField("Số điện thoại (không bắt buộc)", text: $singlePhone)
                .keyboardType(.phonePad)
            Stepper("Số phần tham gia: \(singleShareCount)", value: $singleShareCount, in: 1...100)
        }
    }

    private var multilineSection: some View {
        Section {
            TextEditor(text: $multilineText)
                .frame(minHeight: 160)
            let preview = dependencies.memberService.parseMultilineText(multilineText)
            let total = preview.reduce(0) { $0 + $1.shareCount }
            Text("Nhận diện: \(preview.count) dòng • Tổng \(total) phần hụi.")
                .font(.caption)
                .foregroundColor(.secondary)
        } header: {
            Text("Dán danh sách nhiều dòng")
        } footer: {
            Text("Hỗ trợ: \"Bé Yến - 4\", \"Chị Hồng x2\", \"Chị Đàm\", hoặc lặp nhiều dòng trùng tên.")
        }
    }

    private var existingMembersSection: some View {
        Section("Chọn hụi viên đã tồn tại") {
            if existingMembers.isEmpty {
                Text("Chưa có hụi viên nào trong danh bạ.")
                    .foregroundColor(.secondary)
            } else {
                ForEach(existingMembers) { member in
                    let currentCount = selectedMemberCounts[member.id] ?? 0
                    HStack {
                        VStack(alignment: .leading) {
                            Text(member.displayName)
                                .font(.body.weight(currentCount > 0 ? .semibold : .regular))
                            if let phone = member.phone, !phone.isEmpty {
                                Text(phone).font(.caption).foregroundColor(.secondary)
                            }
                        }
                        Spacer()
                        Stepper("\(currentCount) phần", value: Binding(
                            get: { selectedMemberCounts[member.id] ?? 0 },
                            set: { selectedMemberCounts[member.id] = max(0, $0) }
                        ), in: 0...50)
                        .labelsHidden()
                        Text("\(currentCount)")
                            .frame(width: 28, alignment: .trailing)
                            .foregroundColor(currentCount > 0 ? SoHuiTheme.primaryGreen : .secondary)
                    }
                }
            }
        }
    }

    private var importFileSection: some View {
        Section("Nhập từ Excel (.xlsx) hoặc CSV") {
            Button {
                showingFileImporter = true
            } label: {
                Label("Chọn tệp Excel hoặc CSV từ Tệp", systemImage: "doc.badge.plus")
            }

            if !importedPreview.isEmpty {
                ForEach(importedPreview) { row in
                    HStack {
                        Text(row.memberName)
                        Spacer()
                        Text("\(row.shareCount) phần")
                            .foregroundColor(SoHuiTheme.primaryGreen)
                    }
                }
            }
        }
    }

    private func handleFileSelection(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            errorMessage = error.localizedDescription
        case .success(let urls):
            guard let url = urls.first else { return }
            let accessed = url.startAccessingSecurityScopedResource()
            defer {
                if accessed { url.stopAccessingSecurityScopedResource() }
            }
            do {
                importedPreview = try dependencies.memberService.parseImportFile(at: url)
                errorMessage = nil
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func submit() {
        do {
            switch mode {
            case .single:
                let clean = singleName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !clean.isEmpty else {
                    errorMessage = "Vui lòng nhập tên hụi viên."
                    return
                }
                let row = ParsedShareImportRow(
                    memberName: clean,
                    shareCount: singleShareCount,
                    phone: singlePhone.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : singlePhone
                )
                try dependencies.memberService.addParsedRows(groupId: groupId, rows: [row])

            case .multiline:
                let rows = dependencies.memberService.parseMultilineText(multilineText)
                guard !rows.isEmpty else {
                    errorMessage = "Vui lòng dán ít nhất 1 dòng tên hụi viên."
                    return
                }
                try dependencies.memberService.addParsedRows(groupId: groupId, rows: rows)

            case .existing:
                let chosen = selectedMemberCounts.filter { $0.value > 0 }
                guard !chosen.isEmpty else {
                    errorMessage = "Vui lòng chọn ít nhất 1 phần hụi."
                    return
                }
                for (memberId, count) in chosen {
                    try dependencies.memberService.addShares(groupId: groupId, memberId: memberId, count: count)
                }

            case .importFile:
                guard !importedPreview.isEmpty else {
                    errorMessage = "Chưa có dữ liệu hợp lệ từ tệp."
                    return
                }
                try dependencies.memberService.addParsedRows(groupId: groupId, rows: importedPreview)
            }

            dependencies.preferences.showToast("Đã thêm phần hụi vào dây")
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
