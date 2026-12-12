import Foundation
import SwiftUI

public enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case system = "system"
    case en = "en"
    case es = "es"
    case de = "de"
    case fr = "fr"
    case ja = "ja"
    case zhHans = "zh-Hans"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .system: return "System Default"
        case .en: return "English"
        case .es: return "Español"
        case .de: return "Deutsch"
        case .fr: return "Français"
        case .ja: return "日本語"
        case .zhHans: return "简体中文"
        }
    }

    public static func resolveSystemLanguage(preferredLanguages: [String] = Locale.preferredLanguages) -> AppLanguage {
        for tag in preferredLanguages {
            let lower = tag.lowercased()
            if lower.hasPrefix("es") { return .es }
            if lower.hasPrefix("de") { return .de }
            if lower.hasPrefix("fr") { return .fr }
            if lower.hasPrefix("ja") { return .ja }
            if lower.hasPrefix("zh") { return .zhHans }
            if lower.hasPrefix("en") { return .en }
        }
        return .en
    }
}

@MainActor
public final class AppLocalizer: ObservableObject {
    public static let shared = AppLocalizer()
    public static let defaultsKey = "clearmymac.language.override"

    @Published public var selectedLanguage: AppLanguage {
        didSet {
            UserDefaults.standard.set(selectedLanguage.rawValue, forKey: Self.defaultsKey)
        }
    }

    public init(defaults: UserDefaults = .standard) {
        if DemoMode.isEnabled {
            self.selectedLanguage = .en
        } else if let raw = defaults.string(forKey: Self.defaultsKey),
                  let parsed = AppLanguage(rawValue: raw) {
            self.selectedLanguage = parsed
        } else {
            self.selectedLanguage = .system
        }
    }

    public var activeLanguage: AppLanguage {
        if DemoMode.isEnabled && selectedLanguage == .system {
            return .en
        }
        return selectedLanguage == .system ? AppLanguage.resolveSystemLanguage() : selectedLanguage
    }

    public func t(_ key: String) -> String {
        Self.translate(key, into: activeLanguage)
    }

    nonisolated public static func translate(_ key: String, into language: AppLanguage) -> String {
        let resolved = language == .system ? AppLanguage.resolveSystemLanguage() : language
        if let table = catalog[resolved], let hit = table[key] {
            return hit
        }
        return catalog[.en]?[key] ?? key
    }

    nonisolated public static let supportedConcreteLanguages: [AppLanguage] = [.en, .es, .de, .fr, .ja, .zhHans]

    nonisolated public static let allKeys: [String] = Array((catalog[.en] ?? [:]).keys).sorted()

    nonisolated private static let catalog: [AppLanguage: [String: String]] = [
        .en: [
            "nav.smartCare": "Smart Care",
            "nav.aiTools": "AI Tools",
            "nav.applications": "Applications",
            "nav.spaceLens": "Space Lens",
            "nav.myClutter": "My Clutter",
            "nav.cloudCleanup": "Cloud Cleanup",
            "nav.performance": "Performance",
            "nav.protection": "Protection",
            "nav.assistant": "Assistant",
            "nav.settings": "Settings",
            "top.systemData": "System Data",
            "top.history": "History",
            "action.scan": "Scan",
            "action.startOver": "Start Over",
            "action.review": "Review",
            "action.clean": "Clean",
            "settings.general": "General",
            "settings.schedule": "Schedule & Alerts",
            "settings.exclusions": "Exclusions",
            "settings.language": "Interface Language",
            "settings.finderQuickActions": "Enable Finder Quick Actions (Space Lens & Uninstall)",
            "settings.optInUpdater": "Enable Opt-In App Update Checker (uses network only on Check)",
            "badge.offlineByDefault": "OFFLINE BY DEFAULT · OPT-IN NETWORK"
        ],
        .es: [
            "nav.smartCare": "Cuidado Inteligente",
            "nav.aiTools": "Herramientas IA",
            "nav.applications": "Aplicaciones",
            "nav.spaceLens": "Mapa de Disco",
            "nav.myClutter": "Mis Archivos",
            "nav.cloudCleanup": "Nube Local",
            "nav.performance": "Rendimiento",
            "nav.protection": "Protección",
            "nav.assistant": "Asistente",
            "nav.settings": "Ajustes",
            "top.systemData": "Datos del Sistema",
            "top.history": "Historial",
            "action.scan": "Analizar",
            "action.startOver": "Empezar de nuevo",
            "action.review": "Revisar",
            "action.clean": "Limpiar",
            "settings.general": "General",
            "settings.schedule": "Programación y Alertas",
            "settings.exclusions": "Exclusiones",
            "settings.language": "Idioma de la interfaz",
            "settings.finderQuickActions": "Activar Acciones Rápidas de Finder (Mapa de Disco y Desinstalar)",
            "settings.optInUpdater": "Activar comprobador opcional de actualizaciones (red solo bajo demanda)",
            "badge.offlineByDefault": "SIN CONEXIÓN POR DEFECTO · RED OPCIONAL"
        ],
        .de: [
            "nav.smartCare": "Smart-Pflege",
            "nav.aiTools": "KI-Werkzeuge",
            "nav.applications": "Programme",
            "nav.spaceLens": "Speicher-Linse",
            "nav.myClutter": "Dateiballast",
            "nav.cloudCleanup": "Cloud-Caches",
            "nav.performance": "Leistung",
            "nav.protection": "Schutz",
            "nav.assistant": "Assistent",
            "nav.settings": "Einstellungen",
            "top.systemData": "Systemdaten",
            "top.history": "Verlauf",
            "action.scan": "Scannen",
            "action.startOver": "Neu starten",
            "action.review": "Prüfen",
            "action.clean": "Bereinigen",
            "settings.general": "Allgemein",
            "settings.schedule": "Zeitplan & Warnungen",
            "settings.exclusions": "Ausnahmen",
            "settings.language": "Oberflächensprache",
            "settings.finderQuickActions": "Finder-Schnellaktionen aktivieren (Speicher-Linse & Deinstallieren)",
            "settings.optInUpdater": "Optionale App-Update-Prüfung aktivieren (Netzwerk nur auf Abruf)",
            "badge.offlineByDefault": "STANDARDMÄSSIG OFFLINE · NETZWERK OPTIONAL"
        ],
        .fr: [
            "nav.smartCare": "Soin Intelligent",
            "nav.aiTools": "Outils IA",
            "nav.applications": "Applications",
            "nav.spaceLens": "Carte Disque",
            "nav.myClutter": "Encombrement",
            "nav.cloudCleanup": "Caches Cloud",
            "nav.performance": "Performances",
            "nav.protection": "Protection",
            "nav.assistant": "Assistant",
            "nav.settings": "Réglages",
            "top.systemData": "Données système",
            "top.history": "Historique",
            "action.scan": "Analyser",
            "action.startOver": "Recommencer",
            "action.review": "Examiner",
            "action.clean": "Nettoyer",
            "settings.general": "Général",
            "settings.schedule": "Planification et alertes",
            "settings.exclusions": "Exclusions",
            "settings.language": "Langue de l’interface",
            "settings.finderQuickActions": "Activer les Actions rapides du Finder (Carte Disque et Désinstaller)",
            "settings.optInUpdater": "Activer le vérificateur optionnel de mises à jour (réseau sur demande)",
            "badge.offlineByDefault": "HORS LIGNE PAR DÉFAUT · RÉSEAU OPTIONNEL"
        ],
        .ja: [
            "nav.smartCare": "スマートケア",
            "nav.aiTools": "AIツール",
            "nav.applications": "アプリケーション",
            "nav.spaceLens": "スペースレンズ",
            "nav.myClutter": "不要ファイル",
            "nav.cloudCleanup": "クラウド整理",
            "nav.performance": "パフォーマンス",
            "nav.protection": "プロテクション",
            "nav.assistant": "アシスタント",
            "nav.settings": "設定",
            "top.systemData": "システムデータ",
            "top.history": "履歴",
            "action.scan": "スキャン",
            "action.startOver": "やり直す",
            "action.review": "確認",
            "action.clean": "クリーン",
            "settings.general": "一般",
            "settings.schedule": "スケジュールと通知",
            "settings.exclusions": "除外リスト",
            "settings.language": "表示言語",
            "settings.finderQuickActions": "Finderクイックアクションを有効化（スペースレンズ／アンインストール）",
            "settings.optInUpdater": "任意のアプリ更新チェッカーを有効化（確認時のみ通信）",
            "badge.offlineByDefault": "既定で完全オフライン・通信は任意のみ"
        ],
        .zhHans: [
            "nav.smartCare": "智能清理",
            "nav.aiTools": "AI 工具",
            "nav.applications": "应用程序",
            "nav.spaceLens": "空间透镜",
            "nav.myClutter": "文件杂物",
            "nav.cloudCleanup": "云盘缓存",
            "nav.performance": "性能优化",
            "nav.protection": "隐私与防护",
            "nav.assistant": "助手概览",
            "nav.settings": "设置",
            "top.systemData": "系统数据",
            "top.history": "清理历史",
            "action.scan": "扫描",
            "action.startOver": "重新开始",
            "action.review": "查看",
            "action.clean": "清理",
            "settings.general": "通用",
            "settings.schedule": "定时与低空间提醒",
            "settings.exclusions": "排除项",
            "settings.language": "界面语言",
            "settings.finderQuickActions": "启用访达快速操作（空间透镜与彻底卸载）",
            "settings.optInUpdater": "启用可选应用更新检查器（仅点击检查时联网）",
            "badge.offlineByDefault": "默认完全离线 · 仅按需可选联网"
        ]
    ]
}

extension Section {
    @MainActor
    var localizedTitle: String {
        let loc = AppLocalizer.shared
        switch self {
        case .smartCare: return loc.t("nav.smartCare")
        case .aiTools: return loc.t("nav.aiTools")
        case .applications: return loc.t("nav.applications")
        case .spaceLens: return loc.t("nav.spaceLens")
        case .myClutter: return loc.t("nav.myClutter")
        case .cloudCleanup: return loc.t("nav.cloudCleanup")
        case .performance: return loc.t("nav.performance")
        case .protection: return loc.t("nav.protection")
        case .assistant: return loc.t("nav.assistant")
        }
    }
}
