import SwiftUI
import UIKit

/// Bảng màu và kiểu dáng thống nhất: xanh lá đậm chủ đạo, trắng & xám nhạt, hỗ trợ Light/Dark Mode.
public enum SoHuiTheme {
    public static let primaryGreen = Color(UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.18, green: 0.80, blue: 0.44, alpha: 1.0)
            : UIColor(red: 0.08, green: 0.35, blue: 0.20, alpha: 1.0)
    })

    public static let softGreenBackground = Color(UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.09, green: 0.24, blue: 0.14, alpha: 1.0)
            : UIColor(red: 0.91, green: 0.96, blue: 0.93, alpha: 1.0)
    })

    public static let cardBackground = Color(UIColor.secondarySystemGroupedBackground)
    public static let pageBackground = Color(UIColor.systemGroupedBackground)

    public static func triggerLightHaptic() {
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.impactOccurred()
    }

    public static func triggerSuccessHaptic() {
        let generator = UINotificationFeedbackGenerator()
        generator.notificationOccurred(.success)
    }
}
