import Foundation
import GoogleSignIn
import UIKit

public protocol GoogleAccessTokenProviding: Sendable {
    func validAccessToken() async throws -> String
    func currentSignedInEmail() async -> String?
}

public enum GoogleAuthError: LocalizedError {
    case missingClientIDConfiguration
    case missingPresentingViewController
    case notSignedIn
    case scopeNotGranted
    case tokenExpiredOrRevoked

    public var errorDescription: String? {
        switch self {
        case .missingClientIDConfiguration:
            return "Chưa cấu hình Google iOS Client ID trong GoogleOAuth.xcconfig / Info.plist. Xem hướng dẫn trong README.md."
        case .missingPresentingViewController:
            return "Không tìm thấy màn hình để mở cửa sổ đăng nhập Google."
        case .notSignedIn:
            return "Chưa đăng nhập tài khoản Gmail."
        case .scopeNotGranted:
            return "Bạn chưa cấp quyền tạo và quản lý tệp sao lưu của ứng dụng trên Google Drive."
        case .tokenExpiredOrRevoked:
            return "Phiên đăng nhập Google đã hết hạn hoặc bị thu hồi. Vui lòng đăng nhập lại."
        }
    }
}

/// Quản lý xác thực Google Sign-In SDK (OAuth 2.0) với scope tối thiểu `drive.file`.
@MainActor
public final class GoogleAuthService: ObservableObject, GoogleAccessTokenProviding {
    public static let driveFileScope = "https://www.googleapis.com/auth/drive.file"

    @Published public private(set) var signedInEmail: String?
    @Published public private(set) var isSignedIn: Bool = false

    private let keychain: KeychainStoring

    public init(keychain: KeychainStoring) {
        self.keychain = keychain
        if let savedEmail = keychain.string(forKey: KeychainKey.connectedGoogleEmail), !savedEmail.isEmpty {
            self.signedInEmail = savedEmail
        }
        configureIfPossible()
    }

    public var isOAuthConfigured: Bool {
        guard let clientID = Bundle.main.object(forInfoDictionaryKey: "GIDClientID") as? String else {
            return false
        }
        return !clientID.isEmpty && !clientID.contains("REPLACE_WITH_YOUR_CLIENT_ID")
    }

    private func configureIfPossible() {
        guard let clientID = Bundle.main.object(forInfoDictionaryKey: "GIDClientID") as? String,
              !clientID.isEmpty,
              !clientID.contains("REPLACE_WITH_YOUR_CLIENT_ID") else {
            return
        }
        GIDSignIn.sharedInstance.configuration = GIDConfiguration(clientID: clientID)
    }

    public func restorePreviousSignIn() async {
        guard isOAuthConfigured else {
            isSignedIn = false
            return
        }
        do {
            let user = try await GIDSignIn.sharedInstance.restorePreviousSignIn()
            if hasDriveScope(user) {
                let email = user.profile?.email
                signedInEmail = email
                isSignedIn = true
                if let email { try? keychain.setString(email, forKey: KeychainKey.connectedGoogleEmail) }
            } else {
                isSignedIn = false
            }
        } catch {
            isSignedIn = false
            AppLogger.shared.info("No previous Google sign-in session restored")
        }
    }

    public func signIn() async throws {
        configureIfPossible()
        guard isOAuthConfigured else {
            throw GoogleAuthError.missingClientIDConfiguration
        }
        guard let presentingVC = topViewController() else {
            throw GoogleAuthError.missingPresentingViewController
        }

        let result = try await GIDSignIn.sharedInstance.signIn(
            withPresenting: presentingVC,
            hint: nil,
            additionalScopes: [Self.driveFileScope]
        )

        var user = result.user
        if !hasDriveScope(user) {
            let scopeResult = try await user.addScopes([Self.driveFileScope], presenting: presentingVC)
            user = scopeResult.user
        }

        guard hasDriveScope(user) else {
            throw GoogleAuthError.scopeNotGranted
        }

        let email = user.profile?.email
        signedInEmail = email
        isSignedIn = true
        if let email {
            try? keychain.setString(email, forKey: KeychainKey.connectedGoogleEmail)
        }
    }

    public func signOut() {
        GIDSignIn.sharedInstance.signOut()
        signedInEmail = nil
        isSignedIn = false
        try? keychain.removeValue(forKey: KeychainKey.connectedGoogleEmail)
    }

    public nonisolated func currentSignedInEmail() async -> String? {
        await MainActor.run { signedInEmail }
    }

    public nonisolated func validAccessToken() async throws -> String {
        try await MainActor.run {
            guard isOAuthConfigured else {
                throw GoogleAuthError.missingClientIDConfiguration
            }
        }
        guard let currentUser = await MainActor.run(body: { GIDSignIn.sharedInstance.currentUser }) else {
            await restorePreviousSignIn()
            guard let restoredUser = await MainActor.run(body: { GIDSignIn.sharedInstance.currentUser }) else {
                throw GoogleAuthError.notSignedIn
            }
            return try await refreshAndReturnToken(for: restoredUser)
        }
        return try await refreshAndReturnToken(for: currentUser)
    }

    private func refreshAndReturnToken(for user: GIDGoogleUser) async throws -> String {
        guard hasDriveScope(user) else {
            throw GoogleAuthError.scopeNotGranted
        }
        do {
            let refreshed = try await user.refreshTokensIfNeeded()
            return refreshed.accessToken.tokenString
        } catch {
            await MainActor.run {
                self.isSignedIn = false
            }
            throw GoogleAuthError.tokenExpiredOrRevoked
        }
    }

    private func hasDriveScope(_ user: GIDGoogleUser) -> Bool {
        user.grantedScopes?.contains(Self.driveFileScope) ?? false
    }

    private func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let root = scenes.first(where: { $0.activationState == .foregroundActive })?.windows.first(where: \.isKeyWindow)?.rootViewController
            ?? scenes.first?.windows.first?.rootViewController
        var current = root
        while let presented = current?.presentedViewController {
            current = presented
        }
        return current
    }
}
