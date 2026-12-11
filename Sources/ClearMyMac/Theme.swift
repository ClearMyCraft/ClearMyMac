import SwiftUI

enum Theme {
    /// Readable secondary/tertiary text on the glass + aurora backdrop.
    static let textSecondary = Color.white.opacity(0.84)
    static let textTertiary = Color.white.opacity(0.68)
    static let accent = LinearGradient(
        colors: [
            Color(red: 0.25, green: 0.55, blue: 1.00),
            Color(red: 0.63, green: 0.42, blue: 1.00),
            Color(red: 1.00, green: 0.36, blue: 0.55),
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let buttonGradient = LinearGradient(
        colors: [
            Color(red: 0.30, green: 0.58, blue: 1.00),
            Color(red: 0.66, green: 0.40, blue: 1.00),
        ],
        startPoint: .leading,
        endPoint: .trailing
    )

    static let prominentButton = Color(red: 0.35, green: 0.45, blue: 0.95)

    static func byteString(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }
}

enum Section: String, CaseIterable, Identifiable {
    case smartCare = "Smart Care"
    case applications = "Applications"
    case performance = "Performance"
    case protection = "Protection"
    case myClutter = "My Clutter"
    case spaceLens = "Space Lens"
    case cloudCleanup = "Cloud Cleanup"
    case aiTools = "AI Tools"
    case assistant = "Assistant"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .smartCare: return "sparkles"
        case .applications: return "shippingbox"
        case .performance: return "speedometer"
        case .protection: return "shield.lefthalf.filled"
        case .myClutter: return "folder.badge.gearshape"
        case .spaceLens: return "circle.hexagongrid.circle"
        case .cloudCleanup: return "cloud"
        case .aiTools: return "brain.head.profile"
        case .assistant: return "bubble.left.and.text.bubble.right"
        }
    }
}
