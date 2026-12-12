import SwiftUI

enum Theme {
    /// Crisp native dark-mode text hierarchy.
    static let textPrimary = Color.white.opacity(0.95)
    static let textSecondary = Color.white.opacity(0.64)
    static let textTertiary = Color.white.opacity(0.44)

    /// Surface tokens for native dark split-view chrome.
    static let windowBg = Color(red: 0.067, green: 0.071, blue: 0.094)
    static let sidebarBg = Color(red: 0.051, green: 0.055, blue: 0.075)
    static let cardBg = Color.white.opacity(0.038)
    static let cardHoverBg = Color.white.opacity(0.062)
    static let hairline = Color.white.opacity(0.08)

    /// Restrained indigo-blue brand accent (no rainbow text gradients).
    static let brandAccent = Color(red: 0.36, green: 0.52, blue: 0.98)

    static let accent = LinearGradient(
        colors: [
            Color(red: 0.38, green: 0.54, blue: 0.98),
            Color(red: 0.48, green: 0.44, blue: 0.96),
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let buttonGradient = LinearGradient(
        colors: [
            Color(red: 0.34, green: 0.50, blue: 0.96),
            Color(red: 0.44, green: 0.42, blue: 0.94),
        ],
        startPoint: .top,
        endPoint: .bottom
    )

    static let prominentButton = Color(red: 0.34, green: 0.48, blue: 0.94)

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
    case assistant = "Overview"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .smartCare: return "sparkles"
        case .aiTools: return "cpu"
        case .applications: return "shippingbox"
        case .spaceLens: return "chart.pie"
        case .myClutter: return "doc.on.doc"
        case .cloudCleanup: return "icloud"
        case .performance: return "gauge.with.needle"
        case .protection: return "checkmark.shield"
        case .assistant: return "square.grid.2x2"
        }
    }

    var shortcutKey: KeyEquivalent {
        switch self {
        case .smartCare: return "1"
        case .aiTools: return "2"
        case .applications: return "3"
        case .spaceLens: return "4"
        case .myClutter: return "5"
        case .cloudCleanup: return "6"
        case .performance: return "7"
        case .protection: return "8"
        case .assistant: return "9"
        }
    }
}
