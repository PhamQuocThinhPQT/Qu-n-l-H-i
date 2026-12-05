import SwiftUI
import PDFKit
import UIKit
import Photos

/// Màn hình xem trước file xuất (PDF vector, PNG hoặc Excel) kèm AirPrint, Lưu vào Thư viện ảnh và Native Share Sheet.
public struct ExportPreviewView: View {
    @Environment(\.dismiss) private var dismiss
    public let output: ExportOutputFile

    @State private var showingShareSheet = false
    @State private var statusMessage: String?
    @State private var statusIsError = false
    @State private var selectedPNGIndex = 0

    public init(output: ExportOutputFile) {
        self.output = output
    }

    public var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if let statusMessage {
                    Text(statusMessage)
                        .font(.caption.weight(.medium))
                        .foregroundColor(statusIsError ? .red : SoHuiTheme.primaryGreen)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                }

                previewContent
            }
            .navigationTitle(output.primaryFileName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Đóng") { dismiss() }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if output.format == .pdf, let pdfURL = output.fileURLs.first {
                        Button {
                            printPDF(at: pdfURL)
                        } label: {
                            Image(systemName: "printer")
                        }
                        .accessibilityLabel("In AirPrint")
                    }

                    if output.format == .png {
                        Button {
                            savePNGsToPhotoLibrary()
                        } label: {
                            Image(systemName: "photo.badge.arrow.down")
                        }
                        .accessibilityLabel("Lưu vào Ảnh")
                    }

                    Button {
                        showingShareSheet = true
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel("Chia sẻ tệp")
                }
            }
            .sheet(isPresented: $showingShareSheet) {
                ShareSheetView(activityItems: output.fileURLs)
            }
        }
    }

    @ViewBuilder
    private var previewContent: some View {
        switch output.format {
        case .pdf:
            if let url = output.fileURLs.first {
                PDFKitPreviewRepresentable(url: url)
            } else {
                Text("Không mở được tệp PDF.")
            }

        case .png:
            VStack(spacing: 10) {
                if output.fileURLs.count > 1 {
                    Picker("Trang ảnh", selection: $selectedPNGIndex) {
                        ForEach(0..<output.fileURLs.count, id: \.self) { idx in
                            Text("Ảnh \(idx + 1)/\(output.fileURLs.count)").tag(idx)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                }

                if selectedPNGIndex < output.fileURLs.count,
                   let image = UIImage(contentsOfFile: output.fileURLs[selectedPNGIndex].path) {
                    ScrollView([.horizontal, .vertical]) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .padding(12)
                    }
                    .background(Color.secondary.opacity(0.1))
                }

                HStack(spacing: 12) {
                    Button {
                        savePNGsToPhotoLibrary()
                    } label: {
                        Label("Lưu vào Ảnh", systemImage: "square.and.arrow.down")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)

                    Button {
                        showingShareSheet = true
                    } label: {
                        Label("Chia sẻ / Gửi Zalo", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(SoHuiTheme.primaryGreen)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
            }

        case .excel:
            VStack(spacing: 20) {
                Spacer()
                Image(systemName: "tablecells.badge.ellipsis")
                    .font(.system(size: 56))
                    .foregroundColor(SoHuiTheme.primaryGreen)
                Text("Đã tạo tệp Excel (.xlsx) thành công")
                    .font(.title3.weight(.semibold))
                Text(output.primaryFileName)
                    .font(.subheadline.monospaced())
                    .foregroundColor(.primary)
                Text(output.summaryText)
                    .font(.subheadline)
                    .foregroundColor(.secondary)

                PrimaryButton("Chia sẻ / Lưu vào Tệp / Mở Excel", systemImage: "square.and.arrow.up") {
                    showingShareSheet = true
                }
                .padding(.horizontal, 28)
                Spacer()
            }
            .padding()
        }
    }

    private func printPDF(at url: URL) {
        guard UIPrintInteractionController.canPrint(url) else {
            statusMessage = "Thiết bị chưa hỗ trợ in trực tiếp tệp này."
            statusIsError = true
            return
        }
        let controller = UIPrintInteractionController.shared
        let info = UIPrintInfo(dictionary: nil)
        info.outputType = .general
        info.jobName = output.primaryFileName
        controller.printInfo = info
        controller.printingItem = url
        controller.present(animated: true, completionHandler: nil)
    }

    private func savePNGsToPhotoLibrary() {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            DispatchQueue.main.async {
                guard status == .authorized || status == .limited else {
                    statusMessage = "Vui lòng cấp quyền Thư viện ảnh trong Cài đặt iPhone."
                    statusIsError = true
                    return
                }
                PHPhotoLibrary.shared().performChanges({
                    for url in output.fileURLs {
                        if let img = UIImage(contentsOfFile: url.path) {
                            PHAssetChangeRequest.creationRequestForAsset(from: img)
                        }
                    }
                }) { success, error in
                    DispatchQueue.main.async {
                        if success {
                            statusMessage = "Đã lưu \(output.fileURLs.count) ảnh vào Thư viện ảnh."
                            statusIsError = false
                            SoHuiTheme.triggerSuccessHaptic()
                        } else {
                            statusMessage = error?.localizedDescription ?? "Không lưu được ảnh."
                            statusIsError = true
                        }
                    }
                }
            }
        }
    }
}

private struct PDFKitPreviewRepresentable: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.document = PDFDocument(url: url)
        return view
    }

    func updateUIView(_ uiView: PDFView, context: Context) {
        if uiView.document?.documentURL != url {
            uiView.document = PDFDocument(url: url)
        }
    }
}
