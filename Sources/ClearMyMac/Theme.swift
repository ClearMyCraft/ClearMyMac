import SwiftUI

enum Theme {
    /// Crisp high-contrast text hierarchy tuned for the translucent glass + aurora scene.
    static let textPrimary = Color.white.opacity(0.96)
    static let textSecondary = Color.white.opacity(0.78)
    static let textTertiary = Color.white.opacity(0.58)

    /// Fallback dark surfaces for popovers / settings sheets.
    static let windowBg = Color(red: 0.055, green: 0.058, blue: 0.105)
    static let sidebarBg = Color(red: 0.045, green: 0.048, blue: 0.088)
    static let cardBg = Color.white.opacity(0.075)
    static let cardHoverBg = Color.white.opacity(0.115)
    static let hairline = Color.white.opacity(0.12)

    static let brandAccent = Color(red: 0.34, green: 0.56, blue: 1.00)

    static let accent = LinearGradient(
        colors: [
            Color(red: 0.32, green: 0.60, blue: 1.00),
            Color(red: 0.62, green: 0.44, blue: 1.00),
            Color(red: 0.94, green: 0.40, blue: 0.62),
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let buttonGradient = LinearGradient(
        colors: [
            Color(red: 0.30, green: 0.58, blue: 1.00),
            Color(red: 0.62, green: 0.42, blue: 0.98),
        ],
        startPoint: .leading,
        endPoint: .trailing
    )

    static let prominentButton = Color(red: 0.35, green: 0.48, blue: 0.96)

    private static let decimalSep: String = Locale.current.decimalSeparator ?? "."

    /// Fast zero-allocation decimal byte formatter matching macOS file byte units (1,000-based KB/MB/GB/TB).
    static func byteString(_ bytes: Int64) -> String {
        if bytes <= 0 { return "0 KB" }
        let b = Double(bytes)
        if bytes < 1_000 {
            return "\(bytes) bytes"
        } else if bytes < 1_000_000 {
            let kb = Int((b / 1_000.0).rounded())
            return "\(max(kb, 1)) KB"
        } else if bytes < 1_000_000_000 {
            let mb = b / 1_000_000.0
            return mb >= 100 ? "\(Int(mb.rounded())) MB" : formatOneDecimal(mb, unit: "MB")
        } else if bytes < 1_000_000_000_000 {
            return formatTwoDecimals(b / 1_000_000_000.0, unit: "GB")
        } else {
            return formatTwoDecimals(b / 1_000_000_000_000.0, unit: "TB")
        }
    }

    private static func formatOneDecimal(_ value: Double, unit: String) -> String {
        let tenths = Int((value * 10.0).rounded())
        let whole = tenths / 10
        let frac = tenths % 10
        return frac == 0 ? "\(whole) \(unit)" : "\(whole)\(decimalSep)\(frac) \(unit)"
    }

    private static func formatTwoDecimals(_ value: Double, unit: String) -> String {
        let hundredths = Int((value * 100.0).rounded())
        let whole = hundredths / 100
        let frac = hundredths % 100
        if frac == 0 { return "\(whole) \(unit)" }
        if frac % 10 == 0 { return "\(whole)\(decimalSep)\(frac / 10) \(unit)" }
        let fracStr = frac < 10 ? "0\(frac)" : "\(frac)"
        return "\(whole)\(decimalSep)\(fracStr) \(unit)"
    }
}

enum Section: String, CaseIterable, Identifiable {
    case smartCare = "Smart Care"
    case aiTools = "AI Tools"
    case applications = "Applications"
    case spaceLens = "Space Lens"
    case myClutter = "My Clutter"
    case cloudCleanup = "Cloud Cleanup"
    case performance = "Performance"
    case protection = "Protection"
    case assistant = "Assistant"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .smartCare: return "sparkles"
        case .aiTools: return "brain.head.profile"
        case .applications: return "shippingbox"
        case .spaceLens: return "circle.hexagongrid.circle"
        case .myClutter: return "folder.badge.gearshape"
        case .cloudCleanup: return "cloud"
        case .performance: return "speedometer"
        case .protection: return "shield.lefthalf.filled"
        case .assistant: return "sparkles.rectangle.stack"
        }
    }
}
