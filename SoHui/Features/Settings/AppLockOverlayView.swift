import SwiftUI

/// Màn hình khóa ứng dụng bằng Face ID và mã PIN dự phòng.
public struct AppLockOverlayView: View {
    @ObservedObject private var lockService: AppLockService
    @State private var enteredPIN: String = ""
    @State private var errorMessage: String?

    public init(lockService: AppLockService) {
        self.lockService = lockService
    }

    public var body: some View {
        ZStack {
            SoHuiTheme.pageBackground.ignoresSafeArea()

            VStack(spacing: 22) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 54))
                    .foregroundColor(SoHuiTheme.primaryGreen)

                Text("Sổ Hụi đang khóa")
                    .font(.title2.weight(.bold))

                Text("Nhập mã PIN hoặc dùng \(lockService.biometricLabel) để tiếp tục.")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)

                SecureField("Nhập mã PIN (4 hoặc 6 số)", text: $enteredPIN)
                    .keyboardType(.numberPad)
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 220)
                    .onSubmit(verifyEnteredPIN)

                if let errorMessage {
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundColor(.red)
                }

                Button("Mở khóa bằng mã PIN") {
                    verifyEnteredPIN()
                }
                .buttonStyle(.borderedProminent)
                .tint(SoHuiTheme.primaryGreen)
                .disabled(enteredPIN.count < 4)

                if lockService.isFaceIDEnabled {
                    Button {
                        Task {
                            _ = await lockService.unlockWithBiometrics()
                        }
                    } label: {
                        Label("Mở bằng \(lockService.biometricLabel)", systemImage: "faceid")
                    }
                    .padding(.top, 6)
                }
            }
            .padding()
        }
        .onAppear {
            if lockService.isFaceIDEnabled {
                Task {
                    _ = await lockService.unlockWithBiometrics()
                }
            }
        }
    }

    private func verifyEnteredPIN() {
        if lockService.verifyPIN(enteredPIN) {
            enteredPIN = ""
            errorMessage = nil
        } else {
            errorMessage = "Mã PIN chưa đúng. Vui lòng thử lại."
            enteredPIN = ""
        }
    }
}
