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
