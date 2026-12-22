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
        case .system:
            return AppLocalizer.translateExact("System Default", into: Self.resolveSystemLanguage())
        case .en: return "English"
        case .es: return "Español"
        case .de: return "Deutsch"
        case .fr: return "Français"
        case .ja: return "日本語"
        case .zhHans: return "简体中文"
        }
    }

    public var localeIdentifier: String {
        switch self {
        case .system: return Self.resolveSystemLanguage().localeIdentifier
        case .en: return "en"
        case .es: return "es"
        case .de: return "de"
        case .fr: return "fr"
        case .ja: return "ja"
        case .zhHans: return "zh-Hans"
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
            if !DemoMode.isEnabled {
                UserDefaults.standard.set(selectedLanguage.rawValue, forKey: Self.defaultsKey)
            }
        }
    }

    public init(defaults: UserDefaults = .standard) {
        if let demoLang = Self.demoLanguageArgument() {
            self.selectedLanguage = demoLang
        } else if DemoMode.isEnabled {
            self.selectedLanguage = .en
        } else if let raw = defaults.string(forKey: Self.defaultsKey),
                  let parsed = AppLanguage(rawValue: raw) {
            self.selectedLanguage = parsed
        } else {
            self.selectedLanguage = .system
        }
    }

    nonisolated public static func demoLanguageArgument() -> AppLanguage? {
        let prefix = "--demo-lang="
        guard let arg = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix(prefix) }) else {
            return nil
        }
        let code = String(arg.dropFirst(prefix.count))
        return AppLanguage(rawValue: code)
    }

    public var activeLanguage: AppLanguage {
        selectedLanguage == .system ? AppLanguage.resolveSystemLanguage() : selectedLanguage
    }

    public var locale: Locale {
        Locale(identifier: activeLanguage.localeIdentifier)
    }

    public func t(_ key: String) -> String {
        Self.translate(key, into: activeLanguage)
    }

    public func tr(_ text: String) -> String {
        Self.translate(text, into: activeLanguage)
    }

    nonisolated public static func translateExact(_ key: String, into language: AppLanguage) -> String {
        let resolved = language == .system ? AppLanguage.resolveSystemLanguage() : language
        if let table = catalog[resolved], let hit = table[key] {
            return hit
        }
        return catalog[.en]?[key] ?? key
    }

    nonisolated public static func translate(_ text: String, into language: AppLanguage) -> String {
        guard !text.isEmpty else { return text }
        let resolved = language == .system ? AppLanguage.resolveSystemLanguage() : language
        if let table = catalog[resolved], let exact = table[text] {
            return exact
        }
        if resolved == .en {
            return catalog[.en]?[text] ?? text
        }
        // Handle multi-line composite strings (e.g. "Category · 11 items\nBlurb")
        if text.contains("\n") {
            let lines = text.components(separatedBy: "\n")
            if lines.count > 1 {
                return lines.map { translate($0, into: resolved) }.joined(separator: "\n")
            }
        }
        // Handle " · " composite segments when not matched as a whole pattern first
        if let dynamic = translateDynamicPattern(text, into: resolved) {
            return dynamic
        }
        if text.contains(" · ") {
            let parts = text.components(separatedBy: " · ")
            if parts.count > 1 {
                let mapped = parts.map { part -> String in
                    if let hit = catalog[resolved]?[part] { return hit }
                    if let dyn = translateDynamicPattern(part, into: resolved) { return dyn }
                    return part
                }
                if mapped != parts {
                    return mapped.joined(separator: " · ")
                }
            }
        }
        return text
    }

    // MARK: - Dynamic Runtime Phrase Translator

    nonisolated private static func translateDynamicPattern(_ s: String, into lang: AppLanguage) -> String? {
        // 1. "Why safe: <reason>"
        if s.hasPrefix("Why safe: ") {
            let inner = translate(String(s.dropFirst("Why safe: ".count)), into: lang)
            switch lang {
            case .es: return "Por qué es seguro: \(inner)"
            case .de: return "Warum sicher: \(inner)"
            case .fr: return "Pourquoi c’est sûr : \(inner)"
            case .ja: return "安全な理由: \(inner)"
            case .zhHans: return "安全说明：\(inner)"
            default: return s
            }
        }
        // 2. "What to do: <fix>"
        if s.hasPrefix("What to do: ") {
            let inner = translate(String(s.dropFirst("What to do: ".count)), into: lang)
            switch lang {
            case .es: return "Qué hacer: \(inner)"
            case .de: return "Empfehlung: \(inner)"
            case .fr: return "Que faire : \(inner)"
            case .ja: return "対処方法: \(inner)"
            case .zhHans: return "处理建议：\(inner)"
            default: return s
            }
        }
        // 3. "Failed: <msg>"
        if s.hasPrefix("Failed: ") {
            let inner = String(s.dropFirst("Failed: ".count))
            switch lang {
            case .es: return "Error: \(inner)"
            case .de: return "Fehler: \(inner)"
            case .fr: return "Échec : \(inner)"
            case .ja: return "エラー: \(inner)"
            case .zhHans: return "失败：\(inner)"
            default: return s
            }
        }

        // Regex helpers
        if let groups = match(#"^(\d+) items? in (\d+) categor(?:y|ies) · (.+) selected to clean$"#, in: s) {
            let (n, c, b) = (groups[0], groups[1], groups[2])
            switch lang {
            case .es: return "\(n) elementos en \(c) categorías · \(b) seleccionados para limpiar"
            case .de: return "\(n) Elemente in \(c) Kategorien · \(b) zum Bereinigen ausgewählt"
            case .fr: return "\(n) éléments dans \(c) catégories · \(b) sélectionnés pour nettoyage"
            case .ja: return "\(c)カテゴリ・\(n)項目 · \(b) をクリーン対象として選択中"
            case .zhHans: return "共 \(c) 个分类、\(n) 个项目 · 已选 \(b) 待清理"
            default: return nil
            }
        }
        if let g = match(#"^Clean (.+)$"#, in: s), !s.contains("Copied") && !s.contains("Copies") {
            let arg = g[0]
            if let sub = match(#"^(\d+) items? \((.+)\)$"#, in: arg) {
                switch lang {
                case .es: return "Limpiar \(sub[0]) elementos (\(sub[1]))"
                case .de: return "\(sub[0]) Elemente bereinigen (\(sub[1]))"
                case .fr: return "Nettoyer \(sub[0]) éléments (\(sub[1]))"
                case .ja: return "\(sub[0])項目をクリーン (\(sub[1]))"
                case .zhHans: return "清理 \(sub[0]) 个项目 (\(sub[1]))"
                default: return nil
                }
            }
            switch lang {
            case .es: return "Limpiar \(arg)"
            case .de: return "\(arg) bereinigen"
            case .fr: return "Nettoyer \(arg)"
            case .ja: return "\(arg) をクリーン"
            case .zhHans: return "清理 \(arg)"
            default: return nil
            }
        }
        if let g = match(#"^Remove (\d+) from (.+) \((.+)\)$"#, in: s) {
            let (cnt, tab, bytes) = (g[0], translate(g[1], into: lang), g[2])
            switch lang {
            case .es: return "Eliminar \(cnt) de \(tab) (\(bytes))"
            case .de: return "\(cnt) aus \(tab) entfernen (\(bytes))"
            case .fr: return "Supprimer \(cnt) de \(tab) (\(bytes))"
            case .ja: return "\(tab)から\(cnt)項目を削除 (\(bytes))"
            case .zhHans: return "从“\(tab)”移除 \(cnt) 项 (\(bytes))"
            default: return nil
            }
        }
        if let g = match(#"^Remove \((.+)\)$"#, in: s) {
            switch lang {
            case .es: return "Eliminar (\(g[0]))"
            case .de: return "Entfernen (\(g[0]))"
            case .fr: return "Supprimer (\(g[0]))"
            case .ja: return "削除 (\(g[0]))"
            case .zhHans: return "移除 (\(g[0]))"
            default: return nil
            }
        }
        if let g = match(#"^Remove (.+)$"#, in: s), g[0] != "Selected" && g[0] != "All Leftovers" && g[0] != "Startup Items" && g[0] != "exclusion" {
            let arg = g[0]
            switch lang {
            case .es: return "Eliminar \(arg)"
            case .de: return "\(arg) entfernen"
            case .fr: return "Supprimer \(arg)"
            case .ja: return "\(arg) を削除"
            case .zhHans: return "移除 \(arg)"
            default: return nil
            }
        }
        if let g = match(#"^(\d+) items?$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) elementos"
            case .de: return "\(g[0]) Elemente"
            case .fr: return "\(g[0]) éléments"
            case .ja: return "\(g[0]) 項目"
            case .zhHans: return "\(g[0]) 个项目"
            default: return nil
            }
        }
        if let g = match(#"^(\d+) files?$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) archivos"
            case .de: return "\(g[0]) Dateien"
            case .fr: return "\(g[0]) fichiers"
            case .ja: return "\(g[0]) ファイル"
            case .zhHans: return "\(g[0]) 个文件"
            default: return nil
            }
        }
        if let g = match(#"^(\d+) extensions?$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) extensiones"
            case .de: return "\(g[0]) Erweiterungen"
            case .fr: return "\(g[0]) extensions"
            case .ja: return "\(g[0]) 個の拡張機能"
            case .zhHans: return "\(g[0]) 个扩展"
            default: return nil
            }
        }
        if let g = match(#"^(\d+) selected$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) seleccionados"
            case .de: return "\(g[0]) ausgewählt"
            case .fr: return "\(g[0]) sélectionnés"
            case .ja: return "\(g[0]) 件選択中"
            case .zhHans: return "已选 \(g[0]) 项"
            default: return nil
            }
        }
        if let g = match(#"^(\d+) of (\d+) selected$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) de \(g[1]) seleccionados"
            case .de: return "\(g[0]) von \(g[1]) ausgewählt"
            case .fr: return "\(g[0]) sur \(g[1]) sélectionnés"
            case .ja: return "\(g[1])件中 \(g[0])件を選択"
            case .zhHans: return "已选 \(g[0]) / \(g[1]) 项"
            default: return nil
            }
        }
        if let g = match(#"^(.+) in dev projects$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) en proyectos dev"
            case .de: return "\(g[0]) in Dev-Projekten"
            case .fr: return "\(g[0]) dans les projets dev"
            case .ja: return "開発プロジェクトに \(g[0])"
            case .zhHans: return "开发构建项目占用 \(g[0])"
            default: return nil
            }
        }
        if let g = match(#"^(\d+) build folders? \((\d+) untouched 30d\+ & clean in Git\)\.$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) carpetas build (\(g[1]) inactivas 30d+ y limpias en Git)."
            case .de: return "\(g[0]) Build-Ordner (\(g[1]) seit 30T+ unberührt & Git-sauber)."
            case .fr: return "\(g[0]) dossiers build (\(g[1]) inactifs 30j+ et Git propre)."
            case .ja: return "\(g[0])個のビルドフォルダ（うち\(g[1])個が30日以上未更新＆Gitクリーン）。"
            case .zhHans: return "共 \(g[0]) 个构建目录（其中 \(g[1]) 个闲置满 30 天且 Git 干净）。"
            default: return nil
            }
        }
        if let g = match(#"^(.+) in duplicates$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) en duplicados"
            case .de: return "\(g[0]) in Duplikaten"
            case .fr: return "\(g[0]) en doublons"
            case .ja: return "重複ファイルに \(g[0])"
            case .zhHans: return "重复文件占用 \(g[0])"
            default: return nil
            }
        }
        if let g = match(#"^(\d+) sets? of identical files\. One copy of each is always kept\.$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) grupos de archivos idénticos. Siempre se conserva una copia."
            case .de: return "\(g[0]) Gruppen identischer Dateien. Eine Kopie bleibt stets erhalten."
            case .fr: return "\(g[0]) groupes de fichiers identiques. Un exemplaire est toujours conservé."
            case .ja: return "完全一致ファイル \(g[0])組。各グループの原本1つは必ず保護されます。"
            case .zhHans: return "共 \(g[0]) 组完全相同的文件，每组始终保留一份原件。"
            default: return nil
            }
        }
        if let g = match(#"^(.+) in similar photos$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) en fotos similares"
            case .de: return "\(g[0]) in ähnlichen Fotos"
            case .fr: return "\(g[0]) en photos similaires"
            case .ja: return "類似写真に \(g[0])"
            case .zhHans: return "相似照片可省 \(g[0])"
            default: return nil
            }
        }
        if let g = match(#"^(\d+) burst clusters? via 64-bit dHash · sharpest Best Shot kept\.$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) grupos de ráfagas vía dHash 64 bits · se conserva la toma más nítida."
            case .de: return "\(g[0]) Serien-Cluster per 64-Bit-dHash · schärfstes Foto bleibt erhalten."
            case .fr: return "\(g[0]) groupes de rafales via dHash 64 bits · la photo la plus nette est gardée."
            case .ja: return "64ビットdHashで\(g[0])組の連写を検出・最も鮮明なベストショットを保持。"
            case .zhHans: return "通过 64 位 dHash 识别 \(g[0]) 组连拍 · 自动保留最清晰最佳照片。"
            default: return nil
            }
        }
        if let g = match(#"^(.+) in large files$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) en archivos grandes"
            case .de: return "\(g[0]) in großen Dateien"
            case .fr: return "\(g[0]) en fichiers lourds"
            case .ja: return "大容量ファイルに \(g[0])"
            case .zhHans: return "大文件占用 \(g[0])"
            default: return nil
            }
        }
        if let g = match(#"^(\d+) files? over 100 MB\.$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) archivos de más de 100 MB."
            case .de: return "\(g[0]) Dateien über 100 MB."
            case .fr: return "\(g[0]) fichiers de plus de 100 Mo."
            case .ja: return "100 MB以上のファイル \(g[0])個。"
            case .zhHans: return "共 \(g[0]) 个超过 100 MB 的文件。"
            default: return nil
            }
        }
        if let g = match(#"^(.+) of old files$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) en archivos antiguos"
            case .de: return "\(g[0]) an alten Dateien"
            case .fr: return "\(g[0]) de fichiers anciens"
            case .ja: return "古いファイルに \(g[0])"
            case .zhHans: return "陈旧文件占用 \(g[0])"
            default: return nil
            }
        }
        if let g = match(#"^(\d+) files? nobody opened in over a year\.$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) archivos sin abrir en más de un año."
            case .de: return "\(g[0]) Dateien seit über einem Jahr ungeöffnet."
            case .fr: return "\(g[0]) fichiers non ouverts depuis plus d’un an."
            case .ja: return "1年以上開かれていないファイル \(g[0])個。"
            case .zhHans: return "共 \(g[0]) 个超过一年未打开的文件。"
            default: return nil
            }
        }
        if let g = match(#"^(\d+) apps? you don't use$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) apps que no usas"
            case .de: return "\(g[0]) ungenutzte Programme"
            case .fr: return "\(g[0]) apps inutilisées"
            case .ja: return "未使用のアプリ \(g[0])個"
            case .zhHans: return "\(g[0]) 个长期未使用的应用"
            default: return nil
            }
        }
        if let g = match(#"^Not opened in over 2 months · (.+)\. Uninstall them to win the space back\.$"#, in: s) {
            switch lang {
            case .es: return "Sin abrir en más de 2 meses · \(g[0]). Desinstálalas para recuperar espacio."
            case .de: return "Seit über 2 Monaten nicht geöffnet · \(g[0]). Deinstallieren schafft Platz."
            case .fr: return "Non ouvertes depuis plus de 2 mois · \(g[0]). Désinstallez-les pour libérer l’espace."
            case .ja: return "2か月以上未使用 · \(g[0])。アンインストールして空き容量を回収できます。"
            case .zhHans: return "超过 2 个月未打开 · 共 \(g[0])，卸载即可收回空间。"
            default: return nil
            }
        }
        if let g = match(#"^The top (\d+) take (.+)\.$"#, in: s) {
            switch lang {
            case .es: return "Las \(g[0]) mayores ocupan \(g[1])."
            case .de: return "Die Top \(g[0]) belegen \(g[1])."
            case .fr: return "Les \(g[0]) plus lourdes occupent \(g[1])."
            case .ja: return "上位\(g[0])個で \(g[1]) を占めています。"
            case .zhHans: return "前 \(g[0]) 个应用共占用 \(g[1])。"
            default: return nil
            }
        }
        if let g = match(#"^(.+) installed$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) instalados"
            case .de: return "\(g[0]) installiert"
            case .fr: return "\(g[0]) installés"
            case .ja: return "合計 \(g[0]) インストール済み"
            case .zhHans: return "已安装共 \(g[0])"
            default: return nil
            }
        }
        if let g = match(#"^(\d+) system apps protected$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) apps del sistema protegidas"
            case .de: return "\(g[0]) Systemprogramme geschützt"
            case .fr: return "\(g[0]) apps système protégées"
            case .ja: return "システムアプリ \(g[0])個を保護中"
            case .zhHans: return "\(g[0]) 个系统应用受保护"
            default: return nil
            }
        }
        if let g = match(#"^(.+) of leftovers$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) en restos"
            case .de: return "\(g[0]) an Programmresten"
            case .fr: return "\(g[0]) de résidus"
            case .ja: return "残存ファイル \(g[0])"
            case .zhHans: return "\(g[0]) 卸载残留"
            default: return nil
            }
        }
        if let g = match(#"^(\d+) items? from apps that are no longer on this Mac\. Review before removing\.$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) elementos de apps que ya no están en este Mac. Revísalos antes de borrar."
            case .de: return "\(g[0]) Objekte von bereits entfernten Programmen. Vor dem Löschen prüfen."
            case .fr: return "\(g[0]) éléments d’apps désinstallées de ce Mac. Vérifiez avant suppression."
            case .ja: return "すでに削除されたアプリの残存データ \(g[0])項目。確認してから削除できます。"
            case .zhHans: return "来自已卸载应用的 \(g[0]) 项残留文件，建议确认后移除。"
            default: return nil
            }
        }
        if let g = match(#"^(.+) of installers$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) en instaladores"
            case .de: return "\(g[0]) an Installern"
            case .fr: return "\(g[0]) d’installeurs"
            case .ja: return "インストーラ \(g[0])"
            case .zhHans: return "\(g[0]) 安装包"
            default: return nil
            }
        }
        if let g = match(#"^(\d+) \.dmg / \.pkg files? in Downloads and on the Desktop — usually safe once the app is installed\.$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) archivos .dmg / .pkg en Descargas y Escritorio — seguros de borrar tras instalar la app."
            case .de: return "\(g[0]) .dmg-/.pkg-Dateien in Downloads & Schreibtisch — nach der Installation meist entbehrlich."
            case .fr: return "\(g[0]) fichiers .dmg / .pkg dans Téléchargements et Bureau — inutiles une fois l’app installée."
            case .ja: return "ダウンロード／デスクトップ内の .dmg・.pkg \(g[0])個（アプリ導入後は削除して問題ありません）。"
            case .zhHans: return "“下载”与“桌面”中有 \(g[0]) 个 .dmg / .pkg 安装包 — 应用安装完毕后即可安全清理。"
            default: return nil
            }
        }
        if let g = match(#"^(\d+) push sites? \((\d+) risky\)$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) sitios push (\(g[1]) riesgosos)"
            case .de: return "\(g[0]) Push-Websites (\(g[1]) riskant)"
            case .fr: return "\(g[0]) sites push (\(g[1]) à risque)"
            case .ja: return "プッシュ許可 \(g[0])サイト（危険 \(g[1])件）"
            case .zhHans: return "\(g[0]) 个推送网站（\(g[1]) 个高风险）"
            default: return nil
            }
        }
        if let g = match(#"^(\d+) allowed push sites?$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) sitios push permitidos"
            case .de: return "\(g[0]) erlaubte Push-Websites"
            case .fr: return "\(g[0]) sites push autorisés"
            case .ja: return "通知許可サイト \(g[0])件"
            case .zhHans: return "\(g[0]) 个获准推送网站"
            default: return nil
            }
        }
        if let g = match(#"^(.+) of traces$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) de rastros"
            case .de: return "\(g[0]) Datenspuren"
            case .fr: return "\(g[0]) de traces"
            case .ja: return "履歴トレース \(g[0])"
            case .zhHans: return "\(g[0]) 隐私痕迹"
            default: return nil
            }
        }
        if let g = match(#"^(\d+) browser extensions?$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) extensiones de navegador"
            case .de: return "\(g[0]) Browser-Erweiterungen"
            case .fr: return "\(g[0]) extensions navigateur"
            case .ja: return "ブラウザ拡張機能 \(g[0])個"
            case .zhHans: return "\(g[0]) 个浏览器扩展"
            default: return nil
            }
        }
        if let g = match(#"^(.+) free$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) libres"
            case .de: return "\(g[0]) frei"
            case .fr: return "\(g[0]) libres"
            case .ja: return "空き \(g[0])"
            case .zhHans: return "\(g[0]) 可用"
            default: return nil
            }
        }
        if let g = match(#"^(.+) free on disk · Memory (\d+)% · CPU (\d+)%$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) libres en disco · Memoria \(g[1])% · CPU \(g[2])%"
            case .de: return "\(g[0]) frei auf Laufwerk · Speicher \(g[1])% · CPU \(g[2])%"
            case .fr: return "\(g[0]) libres sur le disque · Mémoire \(g[1]) % · CPU \(g[2]) %"
            case .ja: return "ディスク空き \(g[0]) · メモリ \(g[1])% · CPU \(g[2])%"
            case .zhHans: return "磁盘可用 \(g[0]) · 内存 \(g[1])% · CPU \(g[2])%"
            default: return nil
            }
        }
        if let g = match(#"^Used: (\d+) %  ·  (\d+) of (\d+) GB$"#, in: s) {
            switch lang {
            case .es: return "Usado: \(g[0]) % · \(g[1]) de \(g[2]) GB"
            case .de: return "Belegt: \(g[0]) % · \(g[1]) von \(g[2]) GB"
            case .fr: return "Utilisée : \(g[0]) % · \(g[1]) sur \(g[2]) Go"
            case .ja: return "使用中: \(g[0])% · \(g[1]) / \(g[2]) GB"
            case .zhHans: return "已用：\(g[0])% · \(g[1]) / \(g[2]) GB"
            default: return nil
            }
        }
        if let g = match(#"^(.+) ready to clean$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) listos para limpiar"
            case .de: return "\(g[0]) bereit zum Bereinigen"
            case .fr: return "\(g[0]) prêts à nettoyer"
            case .ja: return "\(g[0]) をクリーン可能"
            case .zhHans: return "\(g[0]) 可立即清理"
            default: return nil
            }
        }
        if let g = match(#"^Last sweep removed (.+)$"#, in: s) {
            switch lang {
            case .es: return "La última limpieza retiró \(g[0])"
            case .de: return "Letzte Bereinigung: \(g[0]) entfernt"
            case .fr: return "Dernier nettoyage : \(g[0]) retirés"
            case .ja: return "前回のクリーンで \(g[0]) を削除"
            case .zhHans: return "上次清理已移除 \(g[0])"
            default: return nil
            }
        }
        if let g = match(#"^(.+) across (\d+) AI artifacts?$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) en \(g[1]) artefactos de IA"
            case .de: return "\(g[0]) in \(g[1]) KI-Artefakten"
            case .fr: return "\(g[0]) sur \(g[1]) artefacts IA"
            case .ja: return "AI関連 \(g[1])項目で \(g[0])"
            case .zhHans: return "\(g[1]) 项 AI 缓存共 \(g[0])"
            default: return nil
            }
        }
        if let g = match(#"^(\d+) apps · (\d+) leftover groups$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) apps · \(g[1]) grupos de restos"
            case .de: return "\(g[0]) Programme · \(g[1]) Restegruppen"
            case .fr: return "\(g[0]) apps · \(g[1]) groupes de résidus"
            case .ja: return "\(g[0])個のアプリ · 残存 \(g[1])グループ"
            case .zhHans: return "\(g[0]) 个应用 · \(g[1]) 组卸载残留"
            default: return nil
            }
        }
        if let g = match(#"^(\d+) large · (\d+) old · (\d+) duplicate groups$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) grandes · \(g[1]) antiguos · \(g[2]) grupos duplicados"
            case .de: return "\(g[0]) groß · \(g[1]) alt · \(g[2]) Duplikatgruppen"
            case .fr: return "\(g[0]) lourds · \(g[1]) anciens · \(g[2]) groupes doublons"
            case .ja: return "大容量 \(g[0]) · 古い項目 \(g[1]) · 重複 \(g[2])組"
            case .zhHans: return "\(g[0]) 个大文件 · \(g[1]) 个旧文件 · \(g[2]) 组重复"
            default: return nil
            }
        }
        if let g = match(#"^(\d+) startup · (\d+) active apps · (\d+) snapshots$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) inicio · \(g[1]) apps activas · \(g[2]) instantáneas"
            case .de: return "\(g[0]) Startobjekte · \(g[1]) aktive Apps · \(g[2]) Schnappschüsse"
            case .fr: return "\(g[0]) démarrage · \(g[1]) apps actives · \(g[2]) instantanés"
            case .ja: return "起動項目 \(g[0]) · 実行中 \(g[1]) · スナップショット \(g[2])"
            case .zhHans: return "\(g[0]) 个启动项 · \(g[1]) 个活跃应用 · \(g[2]) 个快照"
            default: return nil
            }
        }
        if let g = match(#"^(\d+) push sites · (\d+) traces · (\d+) extensions$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) sitios push · \(g[1]) rastros · \(g[2]) extensiones"
            case .de: return "\(g[0]) Push-Sites · \(g[1]) Spuren · \(g[2]) Erweiterungen"
            case .fr: return "\(g[0]) sites push · \(g[1]) traces · \(g[2]) extensions"
            case .ja: return "プッシュ \(g[0])件 · 履歴 \(g[1])件 · 拡張機能 \(g[2])個"
            case .zhHans: return "\(g[0]) 个推送网站 · \(g[1]) 项痕迹 · \(g[2]) 个扩展"
            default: return nil
            }
        }
        if let g = match(#"^(\d+) findings? across (.+) · (.+) selected \(auth & configs stay protected\)$"#, in: s) {
            var providers = g[1]
            switch lang {
            case .es:
                providers = providers.replacingOccurrences(of: "& local LLMs", with: "y LLMs locales")
                return "\(g[0]) hallazgos en \(providers) · \(g[2]) seleccionados (sesiones y ajustes protegidos)"
            case .de:
                providers = providers.replacingOccurrences(of: "& local LLMs", with: "& lokalen LLMs")
                return "\(g[0]) Funde in \(providers) · \(g[2]) ausgewählt (Logins & Regeln geschützt)"
            case .fr:
                providers = providers.replacingOccurrences(of: "& local LLMs", with: "et LLM locaux")
                return "\(g[0]) éléments dans \(providers) · \(g[2]) sélectionnés (sessions et règles protégées)"
            case .ja:
                providers = providers.replacingOccurrences(of: "& local LLMs", with: "・ローカルLLM")
                return "\(providers) で \(g[0])件検出 · \(g[2]) 選択中（認証・設定は保護）"
            case .zhHans:
                providers = providers.replacingOccurrences(of: "& local LLMs", with: "与本地大模型")
                return "在 \(providers) 中发现 \(g[0]) 项 · 已选 \(g[2])（登录态与配置受保护）"
            default: return nil
            }
        }
        if let g = match(#"^(\d+) providers? · (.+) local$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) proveedores · \(g[1]) locales"
            case .de: return "\(g[0]) Anbieter · \(g[1]) lokal"
            case .fr: return "\(g[0]) fournisseurs · \(g[1]) en local"
            case .ja: return "\(g[0])サービス · ローカル \(g[1])"
            case .zhHans: return "\(g[0]) 个云服务 · 本地 \(g[1])"
            default: return nil
            }
        }
        if let g = match(#"^(?:Cleaned|Removed|Cleared|Updated|Processed) (\d+) (.+)$"#, in: s) {
            let rest = translate(g[1], into: lang)
            switch lang {
            case .es: return "\(g[0]) procesados (\(rest))"
            case .de: return "\(g[0]) bereinigt (\(rest))"
            case .fr: return "\(g[0]) traités (\(rest))"
            case .ja: return "\(g[0])件処理済み (\(rest))"
            case .zhHans: return "已处理 \(g[0]) 项 (\(rest))"
            default: return nil
            }
        }
        if let g = match(#"^Plus (\d+) of Apple's own, which stay protected · (\d+) process(?:es)? measured right now$"#, in: s) {
            switch lang {
            case .es: return "Más \(g[0]) propios de Apple (protegidos) · \(g[1]) procesos medidos ahora mismo"
            case .de: return "Plus \(g[0]) geschützte Apple-Dienste · \(g[1]) Prozesse aktuell gemessen"
            case .fr: return "Plus \(g[0]) services Apple protégés · \(g[1]) processus mesurés à l’instant"
            case .ja: return "ほかApple標準項目 \(g[0])件を保護中 · 現在 \(g[1]) プロセスを計測"
            case .zhHans: return "另有 \(g[0]) 项 Apple 系统服务受保护 · 当前已测量 \(g[1]) 个运行进程"
            default: return nil
            }
        }
        if let g = match(#"^(\d+) apps? launch at login$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) apps inician al arrancar"
            case .de: return "\(g[0]) Programme starten bei Anmeldung"
            case .fr: return "\(g[0]) apps se lancent à l’ouverture"
            case .ja: return "ログイン時に \(g[0]) 個が起動"
            case .zhHans: return "\(g[0]) 个项目在登录时启动"
            default: return nil
            }
        }
        if let g = match(#"^The top (\d+) use (.+) of memory\. Quitting them frees it up\.$"#, in: s) {
            switch lang {
            case .es: return "Los \(g[0]) primeros usan \(g[1]) de memoria. Cerrarlos la libera."
            case .de: return "Die Top \(g[0]) nutzen \(g[1]) Arbeitsspeicher. Beenden gibt ihn frei."
            case .fr: return "Les \(g[0]) premiers utilisent \(g[1]) de mémoire. Les quitter la libère."
            case .ja: return "上位\(g[0])プロセスで \(g[1]) のメモリを使用中。終了すると解放されます。"
            case .zhHans: return "前 \(g[0]) 个进程共占用 \(g[1]) 内存，退出后即可释放。"
            default: return nil
            }
        }
        if let g = match(#"^(\d+) snapshots? · (.+) VMs$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) instantáneas · \(g[1]) en VMs"
            case .de: return "\(g[0]) Schnappschüsse · \(g[1]) VMs"
            case .fr: return "\(g[0]) instantanés · \(g[1]) de VM"
            case .ja: return "スナップショット \(g[0])個 · VM \(g[1])"
            case .zhHans: return "\(g[0]) 个本地快照 · \(g[1]) 虚拟机"
            default: return nil
            }
        }
        if let g = match(#"^Local Time Machine APFS Snapshots \((\d+)\)$"#, in: s) {
            switch lang {
            case .es: return "Instantáneas APFS Locales de Time Machine (\(g[0]))"
            case .de: return "Lokale Time-Machine-APFS-Schnappschüsse (\(g[0]))"
            case .fr: return "Instantanés APFS locaux Time Machine (\(g[0]))"
            case .ja: return "ローカルTime Machine APFSスナップショット (\(g[0]))"
            case .zhHans: return "本地时间机器 APFS 快照 (\(g[0]))"
            default: return nil
            }
        }
        if let g = match(#"^Known macOS Storage-Bloat Patterns Detected \((\d+)\)$"#, in: s) {
            switch lang {
            case .es: return "Patrones Conocidos de Inflado de Almacenamiento en macOS (\(g[0]))"
            case .de: return "Bekannte macOS-Speicherbloat-Muster erkannt (\(g[0]))"
            case .fr: return "Anomalies connues de stockage macOS détectées (\(g[0]))"
            case .ja: return "既知のmacOSストレージ肥大化パターンを検出 (\(g[0])件)"
            case .zhHans: return "检测到已知的 macOS 存储异常膨胀问题 (\(g[0]))"
            default: return nil
            }
        }
        if let g = match(#"^Disk used: (.+)$"#, in: s) {
            switch lang {
            case .es: return "Disco usado: \(g[0])"
            case .de: return "Belegter Speicher: \(g[0])"
            case .fr: return "Disque utilisé : \(g[0])"
            case .ja: return "使用容量の変化: \(g[0])"
            case .zhHans: return "已用空间变化：\(g[0])"
            default: return nil
            }
        }
        if let g = match(#"^\(now (.+)\)$"#, in: s) {
            switch lang {
            case .es: return "(ahora \(g[0]))"
            case .de: return "(jetzt \(g[0]))"
            case .fr: return "(maintenant \(g[0]))"
            case .ja: return "（現在 \(g[0])）"
            case .zhHans: return "（当前 \(g[0])）"
            default: return nil
            }
        }
        if let g = match(#"^Restore All \((\d+)\)$"#, in: s) {
            switch lang {
            case .es: return "Restaurar todo (\(g[0]))"
            case .de: return "Alle wiederherstellen (\(g[0]))"
            case .fr: return "Tout restaurer (\(g[0]))"
            case .ja: return "すべて復元 (\(g[0]))"
            case .zhHans: return "全部恢复 (\(g[0]))"
            default: return nil
            }
        }
        if let g = match(#"^(\d+) excluded paths?$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) rutas excluidas"
            case .de: return "\(g[0]) ausgeschlossene Pfade"
            case .fr: return "\(g[0]) chemins exclus"
            case .ja: return "除外パス \(g[0])件"
            case .zhHans: return "已排除 \(g[0]) 个路径"
            default: return nil
            }
        }
        if let g = match(#"^(\d+)([yd]|mo) old$"#, in: s) {
            let (n, unit) = (g[0], g[1])
            switch lang {
            case .es: return unit == "y" ? "hace \(n)a" : (unit == "mo" ? "hace \(n)m" : "hace \(n)d")
            case .de: return unit == "y" ? "\(n) J. alt" : (unit == "mo" ? "\(n) Mon. alt" : "\(n) T. alt")
            case .fr: return unit == "y" ? "\(n) an(s)" : (unit == "mo" ? "\(n) mois" : "\(n) j")
            case .ja: return unit == "y" ? "\(n)年前" : (unit == "mo" ? "\(n)か月前" : "\(n)日前")
            case .zhHans: return unit == "y" ? "\(n) 年前" : (unit == "mo" ? "\(n) 个月前" : "\(n) 天前")
            default: return nil
            }
        }
        if let g = match(#"^(\d+)([yd]) untouched$"#, in: s) {
            let (n, unit) = (g[0], g[1])
            switch lang {
            case .es: return unit == "y" ? "\(n)a sin tocar" : "\(n)d sin tocar"
            case .de: return unit == "y" ? "\(n) J. unberührt" : "\(n) T. unberührt"
            case .fr: return unit == "y" ? "inactif \(n)a" : "inactif \(n)j"
            case .ja: return unit == "y" ? "\(n)年未更新" : "\(n)日未更新"
            case .zhHans: return unit == "y" ? "闲置 \(n) 年" : "闲置 \(n) 天"
            default: return nil
            }
        }
        if let g = match(#"^Active \((\d+)d ago\)$"#, in: s) {
            switch lang {
            case .es: return "Activo (hace \(g[0])d)"
            case .de: return "Aktiv (vor \(g[0]) T.)"
            case .fr: return "Actif (il y a \(g[0])j)"
            case .ja: return "アクティブ（\(g[0])日前）"
            case .zhHans: return "近期活跃（\(g[0]) 天前）"
            default: return nil
            }
        }
        if let g = match(#"^(\d+) similar shots · (.+) reclaimable$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) tomas similares · \(g[1]) recuperables"
            case .de: return "\(g[0]) ähnliche Fotos · \(g[1]) freigebbar"
            case .fr: return "\(g[0]) prises similaires · \(g[1]) récupérables"
            case .ja: return "類似ショット \(g[0])枚 · \(g[1]) 回収可能"
            case .zhHans: return "\(g[0]) 张相似照片 · 可省 \(g[1])"
            default: return nil
            }
        }
        if let g = match(#"^Save ~(.+)$"#, in: s) {
            switch lang {
            case .es: return "Ahorra ~\(g[0])"
            case .de: return "Spart ~\(g[0])"
            case .fr: return "Gain ~\(g[0])"
            case .ja: return "約\(g[0])削減"
            case .zhHans: return "预计省 ~\(g[0])"
            default: return nil
            }
        }
        if let g = match(#"^(.+) removed$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) eliminados"
            case .de: return "\(g[0]) entfernt"
            case .fr: return "\(g[0]) supprimés"
            case .ja: return "\(g[0]) を削除しました"
            case .zhHans: return "已移除 \(g[0])"
            default: return nil
            }
        }
        if let g = match(#"^(.+) freed$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) liberados"
            case .de: return "\(g[0]) freigegeben"
            case .fr: return "\(g[0]) libérés"
            case .ja: return "\(g[0]) 解放済み"
            case .zhHans: return "已释放 \(g[0])"
            default: return nil
            }
        }
        if let g = match(#"^(.+) until full$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) para carga completa"
            case .de: return "\(g[0]) bis voll"
            case .fr: return "\(g[0]) avant charge complète"
            case .ja: return "満充電まで \(g[0])"
            case .zhHans: return "充满还需 \(g[0])"
            default: return nil
            }
        }
        if let g = match(#"^(.+) remaining$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) restantes"
            case .de: return "\(g[0]) verbleibend"
            case .fr: return "\(g[0]) restant"
            case .ja: return "残り \(g[0])"
            case .zhHans: return "剩余 \(g[0])"
            default: return nil
            }
        }
        if let g = match(#"^in (\d+) files of 100 MB or more$"#, in: s) {
            switch lang {
            case .es: return "en \(g[0]) archivos de 100 MB o más"
            case .de: return "in \(g[0]) Dateien ab 100 MB"
            case .fr: return "dans \(g[0]) fichiers de 100 Mo ou plus"
            case .ja: return "（100 MB以上のファイル \(g[0])個）"
            case .zhHans: return "共 \(g[0]) 个 100 MB 及以上大文件"
            default: return nil
            }
        }
        if let g = match(#"^in (.+)$"#, in: s) {
            let inner = translate(g[0], into: lang)
            switch lang {
            case .es: return "en \(inner)"
            case .de: return "in \(inner)"
            case .fr: return "dans \(inner)"
            case .ja: return "（\(inner)）"
            case .zhHans: return "位于 \(inner)"
            default: return nil
            }
        }
        if let g = match(#"^Show all (\d+) items…$"#, in: s) {
            switch lang {
            case .es: return "Mostrar los \(g[0]) elementos…"
            case .de: return "Alle \(g[0]) Elemente anzeigen…"
            case .fr: return "Afficher les \(g[0]) éléments…"
            case .ja: return "全 \(g[0]) 項目を表示…"
            case .zhHans: return "显示全部 \(g[0]) 个项目…"
            default: return nil
            }
        }
        if let g = match(#"^(\d+) items? shown$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) elementos mostrados"
            case .de: return "\(g[0]) Elemente angezeigt"
            case .fr: return "\(g[0]) éléments affichés"
            case .ja: return "\(g[0]) 項目を表示中"
            case .zhHans: return "当前显示 \(g[0]) 项"
            default: return nil
            }
        }
        if let g = match(#"^(.+) \((\d+)\)$"#, in: s) {
            let base = translate(g[0], into: lang)
            if base != g[0] {
                return "\(base) (\(g[1]))"
            }
        }
        if let g = match(#"^Branch: (.+)$"#, in: s) {
            switch lang {
            case .es: return "Rama: \(g[0])"
            case .de: return "Branch: \(g[0])"
            case .fr: return "Branche : \(g[0])"
            case .ja: return "ブランチ: \(g[0])"
            case .zhHans: return "分支：\(g[0])"
            default: return nil
            }
        }
        if let g = match(#"^(\d+) system apps hidden$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) apps del sistema ocultas"
            case .de: return "\(g[0]) Systemprogramme ausgeblendet"
            case .fr: return "\(g[0]) apps système masquées"
            case .ja: return "システムアプリ \(g[0])個を非表示（保護）"
            case .zhHans: return "已隐藏 \(g[0]) 个受保护系统应用"
            default: return nil
            }
        }
        if let g = match(#"^(.+) total$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) en total"
            case .de: return "\(g[0]) gesamt"
            case .fr: return "\(g[0]) au total"
            case .ja: return "合計 \(g[0])"
            case .zhHans: return "共 \(g[0])"
            default: return nil
            }
        }
        if let g = match(#"^(.+) including related files$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) incluyendo archivos relacionados"
            case .de: return "\(g[0]) inkl. zugehöriger Dateien"
            case .fr: return "\(g[0]) fichiers associés inclus"
            case .ja: return "関連ファイル込みで \(g[0])"
            case .zhHans: return "含关联文件共 \(g[0])"
            default: return nil
            }
        }
        if let g = match(#"^Remove (\d+) Selected \((.+)\)$"#, in: s) {
            switch lang {
            case .es: return "Eliminar \(g[0]) seleccionados (\(g[1]))"
            case .de: return "\(g[0]) Ausgewählte entfernen (\(g[1]))"
            case .fr: return "Supprimer \(g[0]) sélectionnés (\(g[1]))"
            case .ja: return "選択した\(g[0])件を削除 (\(g[1]))"
            case .zhHans: return "移除所选 \(g[0]) 项 (\(g[1]))"
            default: return nil
            }
        }
        if let g = match(#"^Remove (\d+) \((.+)\)$"#, in: s) {
            switch lang {
            case .es: return "Eliminar \(g[0]) (\(g[1]))"
            case .de: return "\(g[0]) entfernen (\(g[1]))"
            case .fr: return "Supprimer \(g[0]) (\(g[1]))"
            case .ja: return "\(g[0])件を削除 (\(g[1]))"
            case .zhHans: return "移除 \(g[0]) 项 (\(g[1]))"
            default: return nil
            }
        }
        if let g = match(#"^Uninstall (\d+) Apps?$"#, in: s) {
            switch lang {
            case .es: return "Desinstalar \(g[0]) apps"
            case .de: return "\(g[0]) Programme deinstallieren"
            case .fr: return "Désinstaller \(g[0]) apps"
            case .ja: return "\(g[0])個のアプリをアンインストール"
            case .zhHans: return "卸载 \(g[0]) 个应用"
            default: return nil
            }
        }
        if let g = match(#"^Uninstalling (.+)…$"#, in: s) {
            switch lang {
            case .es: return "Desinstalando \(g[0])…"
            case .de: return "\(g[0]) wird deinstalliert…"
            case .fr: return "Désinstallation de \(g[0])…"
            case .ja: return "\(g[0]) をアンインストール中…"
            case .zhHans: return "正在卸载 \(g[0])…"
            default: return nil
            }
        }
        if let g = match(#"^\+ (.+) smaller files?$"#, in: s) {
            switch lang {
            case .es: return "+ \(g[0]) archivos pequeños"
            case .de: return "+ \(g[0]) kleinere Dateien"
            case .fr: return "+ \(g[0]) petits fichiers"
            case .ja: return "ほか小さなファイル \(g[0])個"
            case .zhHans: return "+ \(g[0]) 个较小文件"
            default: return nil
            }
        }
        if let g = match(#"^(\d+) % of (.+)$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) % de \(g[1])"
            case .de: return "\(g[0]) % von \(g[1])"
            case .fr: return "\(g[0]) % de \(g[1])"
            case .ja: return "\(g[1]) の \(g[0])%"
            case .zhHans: return "占 \(g[1]) 的 \(g[0])%"
            default: return nil
            }
        }
        if let g = match(#"^(\d+) identical copies$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) copias idénticas"
            case .de: return "\(g[0]) identische Kopien"
            case .fr: return "\(g[0]) copies identiques"
            case .ja: return "完全一致コピー \(g[0])個"
            case .zhHans: return "\(g[0]) 份完全相同的副本"
            default: return nil
            }
        }
        if let g = match(#"^(.+) each$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) cada uno"
            case .de: return "je \(g[0])"
            case .fr: return "\(g[0]) chacun"
            case .ja: return "各 \(g[0])"
            case .zhHans: return "每份 \(g[0])"
            default: return nil
            }
        }
        if let g = match(#"^(.+) wasted$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) desperdiciados"
            case .de: return "\(g[0]) doppelt belegt"
            case .fr: return "\(g[0]) gaspillés"
            case .ja: return "\(g[0]) 重複"
            case .zhHans: return "浪费 \(g[0])"
            default: return nil
            }
        }
        if let g = match(#"^From (\d+) providers?$"#, in: s) {
            switch lang {
            case .es: return "De \(g[0]) proveedores"
            case .de: return "Von \(g[0]) Anbietern"
            case .fr: return "De \(g[0]) fournisseurs"
            case .ja: return "\(g[0])つのクラウドサービス"
            case .zhHans: return "来自 \(g[0]) 个云盘服务"
            default: return nil
            }
        }
        if let g = match(#"^(.+) of sync caches can be cleared$"#, in: s) {
            switch lang {
            case .es: return "se pueden limpiar \(g[0]) de cachés de sincronización"
            case .de: return "\(g[0]) Sync-Caches können geleert werden"
            case .fr: return "\(g[0]) de caches de synchro peuvent être vidés"
            case .ja: return "同期キャッシュ \(g[0]) をクリーン可能"
            case .zhHans: return "可安全清理 \(g[0]) 同步缓存"
            default: return nil
            }
        }
        if let g = match(#"^kept locally by (\d+) providers?$"#, in: s) {
            switch lang {
            case .es: return "guardados localmente por \(g[0]) proveedores"
            case .de: return "lokal gespeichert von \(g[0]) Anbietern"
            case .fr: return "stockés localement par \(g[0]) fournisseurs"
            case .ja: return "\(g[0])つのプロバイダがローカル保持中"
            case .zhHans: return "由 \(g[0]) 个云服务保存在本地"
            default: return nil
            }
        }
        if let g = match(#"^(.+) on disk$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) en disco"
            case .de: return "\(g[0]) auf Festplatte"
            case .fr: return "\(g[0]) sur le disque"
            case .ja: return "ディスク上 \(g[0])"
            case .zhHans: return "本地占用 \(g[0])"
            default: return nil
            }
        }
        if let g = match(#"^(.+) local$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) locales"
            case .de: return "\(g[0]) lokal"
            case .fr: return "\(g[0]) en local"
            case .ja: return "ローカル \(g[0])"
            case .zhHans: return "本地 \(g[0])"
            default: return nil
            }
        }
        if let g = match(#"^(\d+) (?:dataless \(online-only\)|online-only)$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) solo en la nube"
            case .de: return "\(g[0]) nur online"
            case .fr: return "\(g[0]) en ligne uniquement"
            case .ja: return "オンライン専用 \(g[0])個"
            case .zhHans: return "\(g[0]) 个仅在线文件"
            default: return nil
            }
        }
        if let g = match(#"^Clear (\d+) Caches? \((.+)\)$"#, in: s) {
            switch lang {
            case .es: return "Vaciar \(g[0]) cachés (\(g[1]))"
            case .de: return "\(g[0]) Caches leeren (\(g[1]))"
            case .fr: return "Vider \(g[0]) caches (\(g[1]))"
            case .ja: return "\(g[0])件のキャッシュを消去 (\(g[1]))"
            case .zhHans: return "清理 \(g[0]) 项缓存 (\(g[1]))"
            default: return nil
            }
        }
        if let g = match(#"^(\d+) login items? · (\d+) agents? · (\d+) background services? from other apps\. Each one slows startup a little\.$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) elementos de inicio · \(g[1]) agentes · \(g[2]) servicios en segundo plano. Cada uno ralentiza un poco el arranque."
            case .de: return "\(g[0]) Anmeldeobjekte · \(g[1]) Agenten · \(g[2]) Hintergrunddienste von Drittanbietern. Jeder bremst den Start etwas."
            case .fr: return "\(g[0]) éléments d’ouverture · \(g[1]) agents · \(g[2]) services d’arrière-plan tiers. Chacun ralentit légèrement le démarrage."
            case .ja: return "ログイン項目 \(g[0]) · エージェント \(g[1]) · バックグラウンドサービス \(g[2])。増えるほど起動が遅くなります。"
            case .zhHans: return "\(g[0]) 个登录项 · \(g[1]) 个代理 · \(g[2]) 个第三方后台服务，每多一项都会略微拖慢开机速度。"
            default: return nil
            }
        }
        if let g = match(#"^(\d+) snapshots$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) instantáneas"
            case .de: return "\(g[0]) Schnappschüsse"
            case .fr: return "\(g[0]) instantanés"
            case .ja: return "スナップショット \(g[0])個"
            case .zhHans: return "\(g[0]) 个本地快照"
            default: return nil
            }
        }
        if let g = match(#"^(\d+) orphaned or unsigned$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) huérfanos o sin firma"
            case .de: return "\(g[0]) verwaist oder unsigniert"
            case .fr: return "\(g[0]) orphelins ou non signés"
            case .ja: return "孤立または未署名 \(g[0])件"
            case .zhHans: return "\(g[0]) 项孤立或未签名"
            default: return nil
            }
        }
        if let g = match(#"^(.+) combined$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) en conjunto"
            case .de: return "\(g[0]) zusammen"
            case .fr: return "\(g[0]) cumulés"
            case .ja: return "合計 \(g[0])"
            case .zhHans: return "合计占用 \(g[0])"
            default: return nil
            }
        }
        if let g = match(#"^(.+) in container & VM virtual disks$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) en discos virtuales de contenedores y VMs"
            case .de: return "\(g[0]) in Container- & VM-Laufwerken"
            case .fr: return "\(g[0]) dans les disques virtuels de conteneurs et VM"
            case .ja: return "コンテナ・VM仮想ディスク合計 \(g[0])"
            case .zhHans: return "容器与虚拟机磁盘共 \(g[0])"
            default: return nil
            }
        }
        if let g = match(#"^Remove (\d+) Startup Items?$"#, in: s) {
            switch lang {
            case .es: return "Eliminar \(g[0]) elementos de inicio"
            case .de: return "\(g[0]) Startobjekte entfernen"
            case .fr: return "Supprimer \(g[0]) éléments de démarrage"
            case .ja: return "\(g[0])件の起動項目を削除"
            case .zhHans: return "移除 \(g[0]) 个启动项"
            default: return nil
            }
        }
        if let g = match(#"^Quit (\d+) \(frees (.+)\)$"#, in: s) {
            switch lang {
            case .es: return "Cerrar \(g[0]) (libera \(g[1]))"
            case .de: return "\(g[0]) beenden (gibt \(g[1]) frei)"
            case .fr: return "Quitter \(g[0]) (libère \(g[1]))"
            case .ja: return "\(g[0])個を終了（\(g[1]) 解放）"
            case .zhHans: return "退出 \(g[0]) 个应用（释放 \(g[1])）"
            default: return nil
            }
        }
        if let g = match(#"^Thin (\d+) Local Snapshots?$"#, in: s) {
            switch lang {
            case .es: return "Reducir \(g[0]) instantáneas locales"
            case .de: return "\(g[0]) lokale Schnappschüsse ausdünnen"
            case .fr: return "Purger \(g[0]) instantanés locaux"
            case .ja: return "\(g[0])個のスナップショットを整理"
            case .zhHans: return "精简 \(g[0]) 个本地快照"
            default: return nil
            }
        }
        if let g = match(#"^(\d+) apps? quit$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) apps cerradas"
            case .de: return "\(g[0]) Programme beendet"
            case .fr: return "\(g[0]) apps quittées"
            case .ja: return "\(g[0])個のアプリを終了しました"
            case .zhHans: return "已退出 \(g[0]) 个应用"
            default: return nil
            }
        }
        if let g = match(#"^About (.+) of memory freed\.$"#, in: s) {
            switch lang {
            case .es: return "Aproximadamente \(g[0]) de memoria liberados."
            case .de: return "Rund \(g[0]) Arbeitsspeicher freigegeben."
            case .fr: return "Environ \(g[0]) de mémoire libérés."
            case .ja: return "約 \(g[0]) のメモリを解放しました。"
            case .zhHans: return "已释放约 \(g[0]) 内存。"
            default: return nil
            }
        }
        if let g = match(#"^(\d+) sites?$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) sitios"
            case .de: return "\(g[0]) Websites"
            case .fr: return "\(g[0]) sites"
            case .ja: return "\(g[0]) サイト"
            case .zhHans: return "\(g[0]) 个网站"
            default: return nil
            }
        }
        if let g = match(#"^(\d+) findings?$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) hallazgos"
            case .de: return "\(g[0]) Funde"
            case .fr: return "\(g[0]) éléments"
            case .ja: return "\(g[0]) 件の検出"
            case .zhHans: return "\(g[0]) 项发现"
            default: return nil
            }
        }
        if let g = match(#"^(\d+) flagged as scareware or high-spam · profile backups saved automatically$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) marcados como fraudulentos o spam · copia automática de perfil"
            case .de: return "\(g[0]) als Scareware oder Spam markiert · automatisches Profil-Backup"
            case .fr: return "\(g[0]) signalés comme frauduleux ou spam · sauvegarde auto du profil"
            case .ja: return "\(g[0])件を詐欺・スパム通知として検出 · 設定は自動バックアップ"
            case .zhHans: return "\(g[0]) 个被标记为欺诈或高频垃圾通知 · 自动备份浏览器配置"
            default: return nil
            }
        }
        if let g = match(#"^Block (\d+) Websites?$"#, in: s) {
            switch lang {
            case .es: return "Bloquear \(g[0]) sitios web"
            case .de: return "\(g[0]) Websites blockieren"
            case .fr: return "Bloquer \(g[0]) sites web"
            case .ja: return "\(g[0])サイトの通知をブロック"
            case .zhHans: return "拦截 \(g[0]) 个推送网站"
            default: return nil
            }
        }
        if let g = match(#"^Browser Policy Overrides Detected \((\d+)\)$"#, in: s) {
            switch lang {
            case .es: return "Políticas Forzadas de Navegador Detectadas (\(g[0]))"
            case .de: return "Erzwungene Browser-Richtlinien erkannt (\(g[0]))"
            case .fr: return "Stratégies navigateur forcées détectées (\(g[0]))"
            case .ja: return "ブラウザ強制ポリシーの上書きを検出 (\(g[0])件)"
            case .zhHans: return "检测到强制覆盖的浏览器策略 (\(g[0]))"
            default: return nil
            }
        }
        if let g = match(#"^Cleaned (\d+) trackers?$"#, in: s) {
            switch lang {
            case .es: return "\(g[0]) rastreadores eliminados"
            case .de: return "\(g[0]) Tracker entfernt"
            case .fr: return "\(g[0]) traceurs supprimés"
            case .ja: return "\(g[0])個の追跡タグを除去"
            case .zhHans: return "已清除 \(g[0]) 个追踪参数"
            default: return nil
            }
        }
        return nil
    }

    nonisolated private static func match(_ pattern: String, in text: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = text as NSString
        let range = NSRange(location: 0, length: ns.length)
        guard let res = regex.firstMatch(in: text, range: range), res.numberOfRanges > 1 else { return nil }
        var out: [String] = []
        for i in 1..<res.numberOfRanges {
            let r = res.range(at: i)
            out.append(r.location != NSNotFound ? ns.substring(with: r) : "")
        }
        return out
    }

    nonisolated public static let supportedConcreteLanguages: [AppLanguage] = [.en, .es, .de, .fr, .ja, .zhHans]

    nonisolated public static let allKeys: [String] = Array((catalog[.en] ?? [:]).keys).sorted()

    nonisolated private static let catalog: [AppLanguage: [String: String]] = [
        .en: [
            "action.clean": "Clean",
            "action.review": "Review",
            "action.scan": "Scan",
            "action.startOver": "Start Over",
            "badge.offlineByDefault": "OFFLINE BY DEFAULT · OPT-IN NETWORK",
            "nav.aiTools": "AI Tools",
            "nav.applications": "Applications",
            "nav.assistant": "Assistant",
            "nav.cloudCleanup": "Cloud Cleanup",
            "nav.myClutter": "My Clutter",
            "nav.performance": "Performance",
            "nav.protection": "Protection",
            "nav.settings": "Settings",
            "nav.smartCare": "Smart Care",
            "nav.spaceLens": "Space Lens",
            "settings.exclusions": "Exclusions",
            "settings.finderQuickActions": "Enable Finder Quick Actions (Space Lens & Uninstall)",
            "settings.general": "General",
            "settings.language": "Interface Language",
            "settings.optInUpdater": "Enable Opt-In App Update Checker (uses network only on Check)",
            "settings.schedule": "Schedule & Alerts",
            "top.history": "History",
            "top.systemData": "System Data",
            "4K Aerial Wallpaper Video Cache Bloat": "4K Aerial Wallpaper Video Cache Bloat",
            "4K Aerial Wallpapers & Screen Savers": "4K Aerial Wallpapers & Screen Savers",
            "A background process appears to be crash-looping and writing gigabytes of crash dumps into DiagnosticReports.": "A background process appears to be crash-looping and writing gigabytes of crash dumps into DiagnosticReports.",
            "A downloaded macOS Software Update installer is sitting in /Library/Updates.": "A downloaded macOS Software Update installer is sitting in /Library/Updates.",
            "A restart may help": "A restart may help",
            "AI Editors": "AI Editors",
            "Coding Agents": "Coding Agents",
            "AI Tools": "AI Tools",
            "AI Tools & Worktrees": "AI Tools & Worktrees",
            "Active": "Active",
            "Active today": "Active today",
            "Add Developer Folder…": "Add Developer Folder…",
            "Add to Exclusions": "Add to Exclusions",
            "Add-ons can read the pages you visit. Remove the ones you don't recognise.": "Add-ons can read the pages you visit. Remove the ones you don't recognise.",
            "Add…": "Add…",
            "Agent Git Worktrees": "Agent Git Worktrees",
            "Agent Worktrees": "Agent Worktrees",
            "Agent git worktrees & VM sandboxes": "Agent git worktrees & VM sandboxes",
            "Alert when free SSD space drops below threshold": "Alert when free SSD space drops below threshold",
            "All": "All",
            "All AI Artifacts": "All AI Artifacts",
            "All Categories": "All Categories",
            "All Junk": "All Junk",
            "All Tools": "All Tools",
            "All apps": "All apps",
            "All cleanup scanners run 100% offline. Headless CLI: ClearMyMac --cli --dry-run --json": "All cleanup scanners run 100% offline. Headless CLI: ClearMyMac --cli --dry-run --json",
            "All other ClearMyMac scanners remain 100% offline. Nothing is ever downloaded or installed automatically.": "All other ClearMyMac scanners remain 100% offline. Nothing is ever downloaded or installed automatically.",
            "Allow Opt-In Network Update Checks (Appcast XML Feeds & Homebrew Casks)": "Allow Opt-In Network Update Checks (Appcast XML Feeds & Homebrew Casks)",
            "Allowed": "Allowed",
            "Almost done…": "Almost done…",
            "Already lean": "Already lean",
            "App Databases & Sandboxed Containers": "App Databases & Sandboxed Containers",
            "App Languages": "App Languages",
            "App Updates (Opt-In)": "App Updates (Opt-In)",
            "App data": "App data",
            "App settings, offline databases, AI model weights, and leftover folders from uninstalled apps in ~/Library/Application Support & Containers.": "App settings, offline databases, AI model weights, and leftover folders from uninstalled apps in ~/Library/Application Support & Containers.",
            "Apple system items stay protected — orphaned & unsigned third-party agents are highlighted.": "Apple system items stay protected — orphaned & unsigned third-party agents are highlighted.",
            "Application Caches & Diagnostic Logs": "Application Caches & Diagnostic Logs",
            "Application Support": "Application Support",
            "Applications": "Applications",
            "Assistant": "Assistant",
            "Audit launch persistence, spot orphaned agents, free up RAM, and unmask APFS snapshots & VM disks.": "Audit launch persistence, spot orphaned agents, free up RAM, and unmask APFS snapshots & VM disks.",
            "Automatic backup saved before revoking browser push permissions.": "Automatic backup saved before revoking browser push permissions.",
            "Back to Map": "Back to Map",
            "Back to overview": "Back to overview",
            "Back to the start page": "Back to the start page",
            "Battery": "Battery",
            "Best Shot · Kept": "Best Shot · Kept",
            "Block rogue browser push alerts, wipe digital traces, and scrub hidden file & link trackers.": "Block rogue browser push alerts, wipe digital traces, and scrub hidden file & link trackers.",
            "Broken Preferences": "Broken Preferences",
            "Browser & app leftovers": "Browser & app leftovers",
            "Browser Extensions": "Browser Extensions",
            "Browser Policy": "Browser Policy",
            "Build caches, DerivedData and old simulators.": "Build caches, DerivedData and old simulators.",
            "CPU": "CPU",
            "Cache/Temp": "Cache/Temp",
            "Cached debug symbols and simulator caches; Xcode re-downloads them on demand when a device connects.": "Cached debug symbols and simulator caches; Xcode re-downloads them on demand when a device connects.",
            "Cached local preview & simulator bundles": "Cached local preview & simulator bundles",
            "Cached weights & datasets in ~/.cache/huggingface/hub (opt-in)": "Cached weights & datasets in ~/.cache/huggingface/hub (opt-in)",
            "Caches": "Caches",
            "Caches & Logs": "Caches & Logs",
            "Caches, Logs & Sandboxes": "Caches, Logs & Sandboxes",
            "Caches, logs and temp files apps rebuild on their own.": "Caches, logs and temp files apps rebuild on their own.",
            "Caches, logs, Trash & dev toolchains ready to scan": "Caches, logs, Trash & dev toolchains ready to scan",
            "Cancel": "Cancel",
            "Charging…": "Charging…",
            "Check Without Installing": "Check Without Installing",
            "Check-only by default via the app's official HTTPS release feed; nothing installs automatically.": "Check-only by default via the app's official HTTPS release feed; nothing installs automatically.",
            "Checking app usage…": "Checking app usage…",
            "Checking cloud storage…": "Checking cloud storage…",
            "Checking what slows you down…": "Checking what slows you down…",
            "Checking…": "Checking…",
            "Choose Files…": "Choose Files…",
            "Claude Code, Codex, Gemini, Grok & agent worktrees": "Claude Code, Codex, Gemini, Grok & agent worktrees",
            "Claude, ChatGPT, Codex, Gemini & Grok caches": "Claude, ChatGPT, Codex, Gemini & Grok caches",
            "Clean": "Clean",
            "Clean Copied Link": "Clean Copied Link",
            "Clean Logs in Smart Care and check Performance → Startup Items for orphaned LaunchAgents.": "Clean Logs in Smart Care and check Performance → Startup Items for orphaned LaunchAgents.",
            "Clean selected AI tool items?": "Clean selected AI tool items?",
            "Clean — no embedded GPS/EXIF/author tags detected": "Clean — no embedded GPS/EXIF/author tags detected",
            "Cleaned caches, leftovers, and compressed originals move to Trash first and are logged in Cleanup History for 1-click restore.": "Cleaned caches, leftovers, and compressed originals move to Trash first and are logged in Cleanup History for 1-click restore.",
            "Cleaning selected AI artifacts…": "Cleaning selected AI artifacts…",
            "Cleaning up…": "Cleaning up…",
            "Cleanup History & Storage Trends": "Cleanup History & Storage Trends",
            "Cleanup history, 1-click Trash restore & storage growth trends": "Cleanup history, 1-click Trash restore & storage growth trends",
            "Clear All": "Clear All",
            "Clear List": "Clear List",
            "Clear Selection": "Clear Selection",
            "Click Add… or right-click any item in a scan list to exclude it.": "Click Add… or right-click any item in a scan list to exclude it.",
            "Click Refresh Local App List (Offline) or Check Without Installing": "Click Refresh Local App List (Offline) or Check Without Installing",
            "Click a slice or a folder to go inside · click the centre to go back": "Click a slice or a folder to go inside · click the centre to go back",
            "Clipboard Tracking-Link Sanitizer": "Clipboard Tracking-Link Sanitizer",
            "Clipboard URL Tracker Cleaner": "Clipboard URL Tracker Cleaner",
            "Clipboard already clean": "Clipboard already clean",
            "Clipboard cleared.": "Clipboard cleared.",
            "Clipboard runs 100% offline — nothing leaves your Mac.": "Clipboard runs 100% offline — nothing leaves your Mac.",
            "Cloud Cleanup": "Cloud Cleanup",
            "Compiled bundler output recreated on next build; source components and configs stay untouched.": "Compiled bundler output recreated on next build; source components and configs stay untouched.",
            "Compiled target artifacts recreated by cargo build or mvn package; source code is untouched.": "Compiled target artifacts recreated by cargo build or mvn package; source code is untouched.",
            "Complete app + ~/Library leftover removal": "Complete app + ~/Library leftover removal",
            "Compresses image on-device via Apple ImageIO and moves the untouched original to macOS Trash first for 1-click restore.": "Compresses image on-device via Apple ImageIO and moves the untouched original to macOS Trash first for 1-click restore.",
            "Configuration Profile": "Configuration Profile",
            "Container & VM disk images are read-only insights so active volumes stay safe.": "Container & VM disk images are read-only insights so active volumes stay safe.",
            "Container & Virtual Machine Disk Images": "Container & Virtual Machine Disk Images",
            "Container & Virtual Machine Disks": "Container & Virtual Machine Disks",
            "Containers": "Containers",
            "Cookies & Website Data": "Cookies & Website Data",
            "Copy Path": "Copy Path",
            "Corrupt settings files and dead symlinks.": "Corrupt settings files and dead symlinks.",
            "Creative & Messaging Caches": "Creative & Messaging Caches",
            "Daily": "Daily",
            "Delete Local Snapshots": "Delete Local Snapshots",
            "Dependency tree recreated anytime via npm, pnpm, yarn, or bun install; package.json & lockfiles stay untouched.": "Dependency tree recreated anytime via npm, pnpm, yarn, or bun install; package.json & lockfiles stay untouched.",
            "DerivedData, iOS/watchOS simulator runtimes, and device debug symbols in ~/Library/Developer — often the #1 hidden culprit behind 50–200 GB System Data on developer Macs.": "DerivedData, iOS/watchOS simulator runtimes, and device debug symbols in ~/Library/Developer — often the #1 hidden culprit behind 50–200 GB System Data on developer Macs.",
            "Deselect All": "Deselect All",
            "Deselect Shown": "Deselect Shown",
            "Deselect all": "Deselect all",
            "Desktop Codex app cache & update bundles": "Desktop Codex app cache & update bundles",
            "Detect ~/Library leftovers when an app is moved to Trash": "Detect ~/Library leftovers when an app is moved to Trash",
            "Dev Build Folders": "Dev Build Folders",
            "Dev project purge (node_modules, target, .venv)": "Dev project purge (node_modules, target, .venv)",
            "Development Junk": "Development Junk",
            "Diagnostic and crash log history; apps create fresh log files automatically when needed.": "Diagnostic and crash log history; apps create fresh log files automatically when needed.",
            "Diagnostic logs & crash reports": "Diagnostic logs & crash reports",
            "Digging through your files…": "Digging through your files…",
            "Disk": "Disk",
            "Do NOT delete session/db manually while syncing — let iCloud finish syncing or toggle Optimize Mac Storage in System Settings → Apple Account → iCloud.": "Do NOT delete session/db manually while syncing — let iCloud finish syncing or toggle Optimize Mac Storage in System Settings → Apple Account → iCloud.",
            "Done": "Done",
            "Downloaded HuggingFace, Ollama & LM Studio model weights.": "Downloaded HuggingFace, Ollama & LM Studio model weights.",
            "Downloaded package archive cache; package managers fetch needed versions again automatically.": "Downloaded package archive cache; package managers fetch needed versions again automatically.",
            "Downloads History": "Downloads History",
            "Drag & drop any .app onto this window to inspect instantly": "Drag & drop any .app onto this window to inspect instantly",
            "Drop Application to Inspect & Uninstall": "Drop Application to Inspect & Uninstall",
            "Drop JPEG, PNG, HEIC, TIFF, WebP, or PDF files to strip GPS coordinates, camera serials, device maker notes, and PDF author/creator history.": "Drop JPEG, PNG, HEIC, TIFF, WebP, or PDF files to strip GPS coordinates, camera serials, device maker notes, and PDF author/creator history.",
            "Drop photos or PDFs here, or click Choose Files…": "Drop photos or PDFs here, or click Choose Files…",
            "Duplicates": "Duplicates",
            "EXIF / PDF metadata & tracking-link scrubber": "EXIF / PDF metadata & tracking-link scrubber",
            "Enable Finder Quick Actions (Space Lens & Uninstall)": "Enable Finder Quick Actions (Space Lens & Uninstall)",
            "Enable Opt-In App Update Checker (uses network only on Check)": "Enable Opt-In App Update Checker (uses network only on Check)",
            "Estimating…": "Estimating…",
            "Ethernet": "Ethernet",
            "Every Smart Care, AI Tools, Clutter, or CLI cleanup session appears here with paths, safety reasons, and 1-click Trash restore.": "Every Smart Care, AI Tools, Clutter, or CLI cleanup session appears here with paths, safety reasons, and 1-click Trash restore.",
            "Every app is in use": "Every app is in use",
            "Every file is one of a kind.": "Every file is one of a kind.",
            "Everything goes to the Trash, so you can still restore it.": "Everything goes to the Trash, so you can still restore it.",
            "Everything was touched this year.": "Everything was touched this year.",
            "Exact SHA-256 duplicates & large downloads": "Exact SHA-256 duplicates & large downloads",
            "Excellent": "Excellent",
            "Exclude": "Exclude",
            "Excluded Paths & Applications": "Excluded Paths & Applications",
            "Exclusions": "Exclusions",
            "Explain System Data": "Explain System Data",
            "Export Log (.txt)": "Export Log (.txt)",
            "Fair": "Fair",
            "Files already sitting in your Trash.": "Files already sitting in your Trash.",
            "Files are deleted permanently. This cannot be undone.": "Files are deleted permanently. This cannot be undone.",
            "Files outside the app bundle (matched by bundle id + name)": "Files outside the app bundle (matched by bundle id + name)",
            "Files you previously moved to the Trash bin.": "Files you previously moved to the Trash bin.",
            "Filter AI artifacts…": "Filter AI artifacts…",
            "Filter apps…": "Filter apps…",
            "Filter items…": "Filter items…",
            "Filter leftovers…": "Filter leftovers…",
            "Finder Integration, Sentinel & Interface": "Finder Integration, Sentinel & Interface",
            "Folder-by-folder map": "Folder-by-folder map",
            "Forgotten .dmg & .pkg installers": "Forgotten .dmg & .pkg installers",
            "Free Up": "Free Up",
            "Freeing cloud cache…": "Freeing cloud cache…",
            "Freeing…": "Freeing…",
            "Full device backups created by Finder live in ~/Library/Application Support/MobileSync/Backup under System Data.": "Full device backups created by Finder live in ~/Library/Application Support/MobileSync/Backup under System Data.",
            "General": "General",
            "Good": "Good",
            "Grant Full Disk Access to also audit Safari notification permissions.": "Grant Full Disk Access to also audit Safari notification permissions.",
            "Group Containers": "Group Containers",
            "Headless Cowork VM image; recreated on demand if Cowork runs": "Headless Cowork VM image; recreated on demand if Cowork runs",
            "Heaviest apps": "Heaviest apps",
            "Heaviest right now": "Heaviest right now",
            "Heavy Consumers": "Heavy Consumers",
            "Heavy apps & memory hogs": "Heavy apps & memory hogs",
            "High Risk": "High Risk",
            "History": "History",
            "Home": "Home",
            "Home Folder": "Home Folder",
            "Homebrew Cask": "Homebrew Cask",
            "In Downloads, Documents, Desktop and your media folders · nothing is selected until you choose": "In Downloads, Documents, Desktop and your media folders · nothing is selected until you choose",
            "Include": "Include",
            "Include Apple Photos Library": "Include Apple Photos Library",
            "Info": "Info",
            "Inspect Leftovers": "Inspect Leftovers",
            "Installers": "Installers",
            "Installs a lightweight user LaunchAgent that runs Smart Care in preview-only mode (--dry-run) and posts a local macOS summary notification. It never deletes files automatically.": "Installs a lightweight user LaunchAgent that runs Smart Care in preview-only mode (--dry-run) and posts a local macOS summary notification. It never deletes files automatically.",
            "Interactive visual map of folders filling your drive": "Interactive visual map of folders filling your drive",
            "Interface Language": "Interface Language",
            "Isolated Python virtual environment recreated from pyproject.toml or requirements.txt.": "Isolated Python virtual environment recreated from pyproject.toml or requirements.txt.",
            "Items already in the Trash are deleted permanently.": "Items already in the Trash are deleted permanently.",
            "Empty the Trash when you are ready to get this space back.": "Empty the Trash when you are ready to get this space back.",
            "Items are deleted permanently. This cannot be undone.": "Items are deleted permanently. This cannot be undone.",
            "Items are moved to the Trash & logged in History so you can restore them in 1 click.": "Items are moved to the Trash & logged in History so you can restore them in 1 click.",
            "Items are moved to the Trash so you can restore them if needed.": "Items are moved to the Trash so you can restore them if needed.",
            "Items are moved to the Trash — you can still restore them.": "Items are moved to the Trash — you can still restore them.",
            "Items inside these folders or app bundles are hidden from cleanup scans.": "Items inside these folders or app bundles are hidden from cleanup scans.",
            "Keep cloud storage light on disk without touching what's synced.": "Keep cloud storage light on disk without touching what's synced.",
            "Kept protected from automated deletion; prune unused images inside Docker/OrbStack.": "Kept protected from automated deletion; prune unused images inside Docker/OrbStack.",
            "Large": "Large",
            "Large Files": "Large Files",
            "Large, old, and duplicate files in your home folders": "Large, old, and duplicate files in your home folders",
            "Launch Agent": "Launch Agent",
            "Launch Agents": "Launch Agents",
            "User Data & Settings": "User Data & Settings",
            "Selected": "Selected",
            "Not selected": "Not selected",
            "Select": "Select",
            "Deselect": "Deselect",
            "Folders": "Folders",
            "Enclosing Folder": "Enclosing Folder",
            "Space Lens map": "Space Lens map",
            "The list beside the map has one row per item.": "The list beside the map has one row per item.",
            "Launch Daemon": "Launch Daemon",
            "Launch Daemons": "Launch Daemons",
            "Leftovers": "Leftovers",
            "Local APFS snapshots & virtual disks": "Local APFS snapshots & virtual disks",
            "Local LLMs": "Local LLMs",
            "Local Model Weights": "Local Model Weights",
            "Local Scrubber": "Local Scrubber",
            "Local Time Machine APFS snapshots and virtual machine disk images hidden inside System Data.": "Local Time Machine APFS snapshots and virtual machine disk images hidden inside System Data.",
            "Attachments you opened from Mail. One you edited afterwards may be saved only here, so look before you remove it.": "Attachments you opened from Mail. One you edited afterwards may be saved only here, so look before you remove it.",
            "Local iOS backups, Mail downloads and Messages attachments.": "Local iOS backups, Mail downloads and Messages attachments.",
            "Local iPhone & iPad Backups": "Local iPhone & iPad Backups",
            "Local images generated during Codex sessions": "Local images generated during Codex sessions",
            "Local prompt transcripts, auto-memories & generated media.": "Local prompt transcripts, auto-memories & generated media.",
            "Login Item": "Login Item",
            "Login items & orphaned launch agents": "Login items & orphaned launch agents",
            "Login items, orphaned agents, active RAM hogs & APFS snapshots": "Login items, orphaned agents, active RAM hogs & APFS snapshots",
            "Logins, API keys, settings.json, config.toml and CLAUDE.md/AGENTS.md rules are never touched.": "Logins, API keys, settings.json, config.toml and CLAUDE.md/AGENTS.md rules are never touched.",
            "Logs": "Logs",
            "Looking for installers…": "Looking for installers…",
            "Looking for traces…": "Looking for traces…",
            "Low-storage threshold:": "Low-storage threshold:",
            "Mac Health:": "Mac Health:",
            "Macintosh HD": "Macintosh HD",
            "Look through both before you remove anything: an attachment you opened and edited may be saved only here.": "Look through both before you remove anything: an attachment you opened and edited may be saved only here.",
            "Malformed or broken settings file; moving it to Trash lets the app write clean defaults.": "Malformed or broken settings file; moving it to Trash lets the app write clean defaults.",
            "Manage All Apps": "Manage All Apps",
            "Managed by macOS": "Managed by macOS",
            "Managed by macOS idleassetsd; switch to a static wallpaper if disk space is tight.": "Managed by macOS idleassetsd; switch to a static wallpaper if disk space is tight.",
            "Managed by your local Homebrew Caskroom; preview updates first or upgrade on demand.": "Managed by your local Homebrew Caskroom; preview updates first or upgrade on demand.",
            "Map": "Map",
            "Map My Space": "Map My Space",
            "Mapping your space…": "Mapping your space…",
            "Measuring ~/Library & known macOS storage bug paths…": "Measuring ~/Library & known macOS storage bug paths…",
            "Measuring…": "Measuring…",
            "Media Squeezer": "Media Squeezer",
            "Memories & Transcripts": "Memories & Transcripts",
            "Memories, Sessions & Media": "Memories, Sessions & Media",
            "Memory": "Memory",
            "Messages & Mail Downloaded Attachments": "Messages & Mail Downloaded Attachments",
            "Metadata & Link Scrubber": "Metadata & Link Scrubber",
            "Metadata & Links": "Metadata & Links",
            "Move items to macOS Trash by default (recommended)": "Move items to macOS Trash by default (recommended)",
            "Move to Trash (safe removal)": "Move to Trash (safe removal)",
            "Move to Trash (safer)": "Move to Trash (safer)",
            "Moved safely to macOS Trash first so you can restore it anytime.": "Moved safely to macOS Trash first so you can restore it anytime.",
            "My Clutter": "My Clutter",
            "Needs care": "Needs care",
            "Network": "Network",
            "Network Proxy": "Network Proxy",
            "No .dmg or .pkg files in Downloads or on the Desktop.": "No .dmg or .pkg files in Downloads or on the Desktop.",
            "No AI artifacts match this filter": "No AI artifacts match this filter",
            "No Docker, OrbStack, UTM, or Parallels virtual disk images detected.": "No Docker, OrbStack, UTM, or Parallels virtual disk images detected.",
            "No browser extensions found": "No browser extensions found",
            "No build folders": "No build folders",
            "No cleanup sessions recorded yet": "No cleanup sessions recorded yet",
            "No cloud storage found": "No cloud storage found",
            "No cloud storage providers found": "No cloud storage providers found",
            "No duplicates": "No duplicates",
            "No exact duplicates found — files are hashed by content": "No exact duplicates found — files are hashed by content",
            "No exclusions configured": "No exclusions configured",
            "No extensions": "No extensions",
            "No files of 100 MB or more here": "No files of 100 MB or more here",
            "No files untouched in over a year": "No files untouched in over a year",
            "No installer files": "No installer files",
            "No installer files in Downloads or on the Desktop": "No installer files in Downloads or on the Desktop",
            "No large files": "No large files",
            "No large files over 100 MB": "No large files over 100 MB",
            "No leftovers": "No leftovers",
            "No leftovers — every app's files are accounted for": "No leftovers — every app's files are accounted for",
            "No local APFS snapshots are currently holding space.": "No local APFS snapshots are currently holding space.",
            "No local Time Machine snapshots currently mounted on /.": "No local Time Machine snapshots currently mounted on /.",
            "No local snapshots": "No local snapshots",
            "No local sync caches worth clearing": "No local sync caches worth clearing",
            "No near-duplicate photo bursts found.": "No near-duplicate photo bursts found.",
            "No node_modules, target, .venv, .next, or Pods folders found — click Add Developer Folder… to scan custom paths.": "No node_modules, target, .venv, .next, or Pods folders found — click Add Developer Folder… to scan custom paths.",
            "No node_modules, target, or .venv found.": "No node_modules, target, or .venv found.",
            "No old files": "No old files",
            "No oversized unoptimized images or high-bitrate videos found in ~/Pictures, ~/Movies, Desktop, or Downloads": "No oversized unoptimized images or high-bitrate videos found in ~/Pictures, ~/Movies, Desktop, or Downloads",
            "No privacy traces left": "No privacy traces left",
            "No related files outside the bundle — removing the app covers everything.": "No related files outside the bundle — removing the app covers everything.",
            "No removable applications found": "No removable applications found",
            "No running processes measured": "No running processes measured",
            "No similar photos": "No similar photos",
            "No startup items found": "No startup items found",
            "No suspicious persistence plists, proxy hijacks, or policy overrides found": "No suspicious persistence plists, proxy hijacks, or policy overrides found",
            "No sync cache worth clearing": "No sync cache worth clearing",
            "No traces left": "No traces left",
            "No tracking query parameters detected.": "No tracking query parameters detected.",
            "No visually similar photo bursts found in ~/Pictures, Desktop, or Downloads": "No visually similar photo bursts found in ~/Pictures, Desktop, or Downloads",
            "No web push sites": "No web push sites",
            "No websites are allowed to push desktop alerts": "No websites are allowed to push desktop alerts",
            "No websites are permitted to send desktop push alerts.": "No websites are permitted to send desktop push alerts.",
            "None": "None",
            "Nothing has sat unopened for two months.": "Nothing has sat unopened for two months.",
            "Nothing inside this folder was mapped.": "Nothing inside this folder was mapped.",
            "Nothing lingering in this category": "Nothing lingering in this category",
            "Nothing over 100 MB.": "Nothing over 100 MB.",
            "Nothing to clean — your Mac is already spotless.": "Nothing to clean — your Mac is already spotless.",
            "Nothing to wipe.": "Nothing to wipe.",
            "OFFLINE BY DEFAULT · OPT-IN NETWORK": "OFFLINE BY DEFAULT · OPT-IN NETWORK",
            "Off": "Off",
            "Official Appcast": "Official Appcast",
            "Official Gemini desktop app cache": "Official Gemini desktop app cache",
            "Offline": "Offline",
            "Old Files": "Old Files",
            "Old packaged .xcarchive build bundles; remove once distributed or backed up.": "Old packaged .xcarchive build bundles; remove once distributed or backed up.",
            "On power adapter": "On power adapter",
            "One scan that sweeps away system junk, developer toolchain caches, logs, and Trash bins.": "One scan that sweeps away system junk, developer toolchain caches, logs, and Trash bins.",
            "One-click removal": "One-click removal",
            "Only Apple starts up": "Only Apple starts up",
            "Only projects untouched for 30+ days and clean in Git are pre-selected by default.": "Only projects untouched for 30+ days and clean in Git are pre-selected by default.",
            "Open ClearMyMac": "Open ClearMyMac",
            "Open Photo & PDF Metadata Scrubber": "Open Photo & PDF Metadata Scrubber",
            "Open Scrubber": "Open Scrubber",
            "Open System Settings → General → Software Update and install the pending update — macOS purges the installer automatically afterward.": "Open System Settings → General → Software Update and install the pending update — macOS purges the installer automatically afterward.",
            "Opt-In Non-App-Store Update Checker": "Opt-In Non-App-Store Update Checker",
            "Opt-in": "Opt-in",
            "Opt-in check-only mode · zero background network activity when closed": "Opt-in check-only mode · zero background network activity when closed",
            "Opt-in local Messages media archive; kept unselected by default to protect chat photos.": "Opt-in local Messages media archive; kept unselected by default to protect chat photos.",
            "Opt-in local iOS/iPadOS backup; kept unselected by default so you only remove old device backups.": "Opt-in local iOS/iPadOS backup; kept unselected by default so you only remove old device backups.",
            "Opt-in memories, transcripts & local models": "Opt-in memories, transcripts & local models",
            "Opt-in update checker for non-App-Store apps (offline by default)": "Opt-in update checker for non-App-Store apps (offline by default)",
            "Orphan leftovers from previously deleted apps": "Orphan leftovers from previously deleted apps",
            "Orphaned — binary missing": "Orphaned — binary missing",
            "Other": "Other",
            "PDF Author & Producer Scrubber": "PDF Author & Producer Scrubber",
            "Parallel git checkouts from Claude Code, Codex & Cursor.": "Parallel git checkouts from Claude Code, Codex & Cursor.",
            "Paste or inspect a URL with tracking parameters…": "Paste or inspect a URL with tracking parameters…",
            "Pending macOS Update Package Staged on Disk": "Pending macOS Update Package Staged on Disk",
            "Perceptual similar & burst photos": "Perceptual similar & burst photos",
            "Performance": "Performance",
            "Persistence Audit": "Persistence Audit",
            "Photo & PDF Metadata Scrubber": "Photo & PDF Metadata Scrubber",
            "Photo EXIF & GPS Stripper": "Photo EXIF & GPS Stripper",
            "Pixel resolution & color profiles stay intact.": "Pixel resolution & color profiles stay intact.",
            "Plain-Language \"System Data\" Explainer": "Plain-Language \"System Data\" Explainer",
            "Plain-language breakdown of macOS System Data & known storage bugs": "Plain-language breakdown of macOS System Data & known storage bugs",
            "Play macOS sound effects on scan & cleanup completion": "Play macOS sound effects on scan & cleanup completion",
            "Power": "Power",
            "Power adapter": "Power adapter",
            "Preferences": "Preferences",
            "Preparing AI tools scan…": "Preparing AI tools scan…",
            "Preparing map…": "Preparing map…",
            "Preparing removal…": "Preparing removal…",
            "Preparing…": "Preparing…",
            "Privacy": "Privacy",
            "Privacy Traces": "Privacy Traces",
            "Privacy traces & hijacker policy audit": "Privacy traces & hijacker policy audit",
            "Protection": "Protection",
            "Pulled Ollama models in ~/.ollama/models (opt-in)": "Pulled Ollama models in ~/.ollama/models (opt-in)",
            "Quit": "Quit",
            "Quit ClearMyMac": "Quit ClearMyMac",
            "Quit asks apps to exit first, then force-quits stubborn ones — unsaved work may be lost.": "Quit asks apps to exit first, then force-quits stubborn ones — unsaved work may be lost.",
            "Rarely changed": "Rarely changed",
            "Read Clipboard": "Read Clipboard",
            "Read-only footprint of virtual Linux & macOS disks hidden inside ~/Library/Containers. Kept protected from automated deletion so container volumes are never wiped by accident.": "Read-only footprint of virtual Linux & macOS disks hidden inside ~/Library/Containers. Kept protected from automated deletion so container volumes are never wiped by accident.",
            "Reading your apps…": "Reading your apps…",
            "Rebuildable developer toolchain cache; source repositories and credentials remain untouched.": "Rebuildable developer toolchain cache; source repositories and credentials remain untouched.",
            "Rebuilt automatically by Xcode on your next build; source code and project settings are untouched.": "Rebuilt automatically by Xcode on your next build; source code and project settings are untouched.",
            "Rebuilt automatically by apps & CLIs — never logs you out.": "Rebuilt automatically by apps & CLIs — never logs you out.",
            "Recent": "Recent",
            "Recent Items": "Recent Items",
            "Recent items, download history and website data apps keep about you.": "Recent items, download history and website data apps keep about you.",
            "Reclaim gigabytes from Claude Code, ChatGPT & Codex, Gemini, Grok, AI editors, and agent git worktrees — without touching logins, API keys, or rules.": "Reclaim gigabytes from Claude Code, ChatGPT & Codex, Gemini, Grok, AI editors, and agent git worktrees — without touching logins, API keys, or rules.",
            "Refresh": "Refresh",
            "Refresh Local App List (Offline)": "Refresh Local App List (Offline)",
            "Regenerable media preview/render cache; project files and chat histories are never touched.": "Regenerable media preview/render cache; project files and chat histories are never touched.",
            "Regenerable video render caches and messaging media caches.": "Regenerable video render caches and messaging media caches.",
            "Release Page ↗": "Release Page ↗",
            "Remove": "Remove",
            "Remove All Leftovers": "Remove All Leftovers",
            "Remove Selected": "Remove Selected",
            "Remove Startup Items": "Remove Startup Items",
            "Remove exclusion": "Remove exclusion",
            "Remove selected items?": "Remove selected items?",
            "Removed apps left nothing behind.": "Removed apps left nothing behind.",
            "Removing selected items…": "Removing selected items…",
            "Restore": "Restore",
            "Restore items still in macOS Trash, review why each item was safe, or export a plain-text log.": "Restore items still in macOS Trash, review why each item was safe, or export a plain-text log.",
            "Restored": "Restored",
            "Restored item back to its original path.": "Restored item back to its original path.",
            "Retry": "Retry",
            "Reveal": "Reveal",
            "Reveal in Finder": "Reveal in Finder",
            "Reveals the .app bundle alongside all ~/Library caches, preferences, and containers": "Reveals the .app bundle alongside all ~/Library caches, preferences, and containers",
            "Review": "Review",
            "Review All": "Review All",
            "Review Caches": "Review Caches",
            "Review Manually": "Review Manually",
            "Review Startup Items": "Review Startup Items",
            "Review Traces": "Review Traces",
            "Review Web Push Alerts": "Review Web Push Alerts",
            "Review in Smart Care → System Data & Backups if you already use iCloud Backup.": "Review in Smart Care → System Data & Backups if you already use iCloud Backup.",
            "Right-click to reveal or exclude": "Right-click to reveal or exclude",
            "Rule-based 100% offline audit of LaunchAgents, LaunchDaemons, Browser Managed Policies, PAC Proxies, and Configuration Profiles. Every flag discloses its exact rule ID and reason.": "Rule-based 100% offline audit of LaunchAgents, LaunchDaemons, Browser Managed Policies, PAC Proxies, and Configuration Profiles. Every flag discloses its exact rule ID and reason.",
            "Run Smart Care": "Run Smart Care",
            "Run two or more Smart Care scans over time to see which caches or folders grew since your previous scan.": "Run two or more Smart Care scans over time to see which caches or folders grew since your previous scan.",
            "Runaway Crash Report Log Accumulation": "Runaway Crash Report Log Accumulation",
            "Safari extensions need Full Disk Access to be listed": "Safari extensions need Full Disk Access to be listed",
            "Safe in Smart Care": "Safe in Smart Care",
            "Safe to Thin": "Safe to Thin",
            "Safe to clean DerivedData & old DeviceSupport in Smart Care.": "Safe to clean DerivedData & old DeviceSupport in Smart Care.",
            "Safe to clean via Smart Care — apps rebuild active caches automatically.": "Safe to clean via Smart Care — apps rebuild active caches automatically.",
            "Safe to rebuild": "Safe to rebuild",
            "Safety & Cleanup": "Safety & Cleanup",
            "Sanitize & Copy Clean Link": "Sanitize & Copy Clean Link",
            "Save Clean Copies": "Save Clean Copies",
            "Saved Application State": "Saved Application State",
            "Scam browser push alert revoker": "Scam browser push alert revoker",
            "Scan": "Scan",
            "Scan Again": "Scan Again",
            "Scan Current Tool": "Scan Current Tool",
            "Scan complete": "Scan complete",
            "Scanning AI tools & worktrees…": "Scanning AI tools & worktrees…",
            "Scanning Photos Library…": "Scanning Photos Library…",
            "Scans ~/Pictures, Desktop & Downloads offline. Optionally include your macOS Apple Photos Library via PhotoKit.": "Scans ~/Pictures, Desktop & Downloads offline. Optionally include your macOS Apple Photos Library via PhotoKit.",
            "Schedule & Alerts": "Schedule & Alerts",
            "Scheduled Preview Scans": "Scheduled Preview Scans",
            "Scrub EXIF": "Scrub EXIF",
            "Scrub In-Place (Trash Originals)": "Scrub In-Place (Trash Originals)",
            "Searching related files…": "Searching related files…",
            "See exactly what fills your disk, folder by folder — then dig in and remove in one click.": "See exactly what fills your disk, folder by folder — then dig in and remove in one click.",
            "Select 30d+ Clean Only": "Select 30d+ Clean Only",
            "Select All": "Select All",
            "Select Items": "Select Items",
            "Select Items to Clean": "Select Items to Clean",
            "Select Leftovers": "Select Leftovers",
            "Select Orphaned/Flagged": "Select Orphaned/Flagged",
            "Select Risky Only": "Select Risky Only",
            "Select Safe": "Select Safe",
            "Select all": "Select all",
            "Select apps to quit": "Select apps to quit",
            "Select caches first": "Select caches first",
            "Select items first": "Select items first",
            "Select items to remove": "Select items to remove",
            "Select push sites first": "Select push sites first",
            "Select snapshots to thin": "Select snapshots to thin",
            "Settings": "Settings",
            "Settings & Exclusions (⌘,)": "Settings & Exclusions (⌘,)",
            "Sharpest Best Shot stays protected": "Sharpest Best Shot stays protected",
            "Show Wi-Fi name": "Show Wi-Fi name",
            "Show in Finder": "Show in Finder",
            "Show or hide the sidebar (⌃⌘S)": "Show or hide the sidebar (⌃⌘S)",
            "Shrink oversized images (ImageIO) and high-bitrate videos (hardware HEVC) 100% on-device. Every untouched original is moved to macOS Trash first and logged in Cleanup History.": "Shrink oversized images (ImageIO) and high-bitrate videos (hardware HEVC) 100% on-device. Every untouched original is moved to macOS Trash first and logged in Cleanup History.",
            "Similar Photos": "Similar Photos",
            "Size bars at a glance": "Size bars at a glance",
            "Smaller items": "Smaller items",
            "Smart Care": "Smart Care",
            "Smart Care is running…": "Smart Care is running…",
            "Snapshots & VMs": "Snapshots & VMs",
            "Sound effects on/off": "Sound effects on/off",
            "Space Lens": "Space Lens",
            "Sparse Linux & VM disk images (such as Docker.raw, OrbStack, UTM, or Parallels) grow inside ~/Library/Containers and appear as System Data.": "Sparse Linux & VM disk images (such as Docker.raw, OrbStack, UTM, or Parallels) grow inside ~/Library/Containers and appear as System Data.",
            "Speed Test": "Speed Test",
            "Squeeze": "Squeeze",
            "Stale metadata": "Stale metadata",
            "Start Over": "Start Over",
            "Start over — back to the Space Lens start page": "Start over — back to the Space Lens start page",
            "Startup Items": "Startup Items",
            "Stop": "Stop",
            "Storage map ready to explore": "Storage map ready to explore",
            "Strip GPS coordinates, camera serials and PDF author tags locally, or clean utm_* & fbclid trackers from copied links.": "Strip GPS coordinates, camera serials and PDF author tags locally, or clean utm_* & fbclid trackers from copied links.",
            "Strip utm_*, fbclid, gclid & tracking tags from clipboard URL": "Strip utm_*, fbclid, gclid & tracking tags from clipboard URL",
            "Strips hidden tracking parameters (utm_*, fbclid, gclid, igshid, si, mc_eid, mkt_tok, ref_) locally before you share links.": "Strips hidden tracking parameters (utm_*, fbclid, gclid, igshid, si, mc_eid, mkt_tok, ref_) locally before you share links.",
            "Suspicious": "Suspicious",
            "Suspicious path": "Suspicious path",
            "Sweep large & old downloads, exact duplicates, stale developer build folders (node_modules, target, .venv), and similar photos.": "Sweep large & old downloads, exact duplicates, stale developer build folders (node_modules, target, .venv), and similar photos.",
            "Sweeping for junk…": "Sweeping for junk…",
            "Switch to a non-video wallpaper in System Settings → Wallpaper if you need this SSD space back permanently.": "Switch to a non-video wallpaper in System Settings → Wallpaper if you need this SSD space back permanently.",
            "Sync cache": "Sync cache",
            "Sync caches": "Sync caches",
            "System": "System",
            "System Data": "System Data",
            "System Data & Backups": "System Data & Backups",
            "System Default": "System Default",
            "System Junk": "System Junk",
            "System LaunchAgent": "System LaunchAgent",
            "System LaunchDaemon": "System LaunchDaemon",
            "System caches & Trash bins": "System caches & Trash bins",
            "Temporary application cache; macOS and apps regenerate needed cache files automatically.": "Temporary application cache; macOS and apps regenerate needed cache files automatically.",
            "Temporary thumbnails, web caches, and diagnostic logs stored in ~/Library/Caches and ~/Library/Logs. macOS counts all of ~/Library inside System Data.": "Temporary thumbnails, web caches, and diagnostic logs stored in ~/Library/Caches and ~/Library/Logs. macOS counts all of ~/Library inside System Data.",
            "Test Again": "Test Again",
            "Testing…": "Testing…",
            "The app and its traces are gone.": "The app and its traces are gone.",
            "Thin older snapshots safely in Performance → Snapshots & VMs.": "Thin older snapshots safely in Performance → Snapshots & VMs.",
            "Tick apps to uninstall several at once · expand one to review its related files": "Tick apps to uninstall several at once · expand one to review its related files",
            "Tools": "Tools",
            "Transcodes high-bitrate video on-device to hardware HEVC and moves the original to macOS Trash first.": "Transcodes high-bitrate video on-device to hardware HEVC and moves the original to macOS Trash first.",
            "Translations for languages you don't use.": "Translations for languages you don't use.",
            "Trash Bins": "Trash Bins",
            "Try Again": "Try Again",
            "Uncommitted edits": "Uncommitted edits",
            "Uncommitted git edits": "Uncommitted git edits",
            "Uninstall": "Uninstall",
            "Uninstall Selected": "Uninstall Selected",
            "Uninstall apps cleanly together with hidden ~/Library preferences, caches, and containers.": "Uninstall apps cleanly together with hidden ~/Library preferences, caches, and containers.",
            "Uninstall apps or drop any .app to inspect leftovers": "Uninstall apps or drop any .app to inspect leftovers",
            "Unsigned": "Unsigned",
            "Unused apps": "Unused apps",
            "Updates (Opt-In)": "Updates (Opt-In)",
            "Upgrade Cask": "Upgrade Cask",
            "Uptime": "Uptime",
            "Use Applications → Leftovers and AI Tools to remove orphaned data safely.": "Use Applications → Leftovers and AI Tools to remove orphaned data safely.",
            "User LaunchAgent": "User LaunchAgent",
            "VM & Sandboxes": "VM & Sandboxes",
            "Versioned Electron V8 snapshots & downloaded extension packages": "Versioned Electron V8 snapshots & downloaded extension packages",
            "Videos, archives, and photos received in Messages or opened in Mail are cached inside ~/Library.": "Videos, archives, and photos received in Messages or opened in Mail are cached inside ~/Library.",
            "Web Push Alerts": "Web Push Alerts",
            "Web push alerts, privacy traces, extensions & EXIF/link scrubber": "Web push alerts, privacy traces, extensions & EXIF/link scrubber",
            "Websites permitted to send desktop notifications across Safari, Chrome, Brave, Edge, Arc and Firefox.": "Websites permitted to send desktop notifications across Safari, Chrome, Brave, Edge, Arc and Firefox.",
            "Weekly": "Weekly",
            "What Changed Since Last Scan": "What Changed Since Last Scan",
            "Why safe: SHA-256 content-verified copies — one original copy is always preserved.": "Why safe: SHA-256 content-verified copies — one original copy is always preserved.",
            "Wi-Fi": "Wi-Fi",
            "Wipe Clipboard": "Wipe Clipboard",
            "Working…": "Working…",
            "Xcode, Simulators & Device Symbols": "Xcode, Simulators & Device Symbols",
            "Xcode, SwiftPM, npm, pnpm, Cargo, Gradle & uv": "Xcode, SwiftPM, npm, pnpm, Cargo, Gradle & uv",
            "Your Mac has breathing room again.": "Your Mac has breathing room again.",
            "Your browsers run without add-ons.": "Your browsers run without add-ons.",
            "Your heaviest apps": "Your heaviest apps",
            "Your space map has been updated.": "Your space map has been updated.",
            "all categories": "all categories",
            "allowed to send browser desktop push alerts": "allowed to send browser desktop push alerts",
            "app starts with your Mac": "app starts with your Mac",
            "apps not opened in over 2 months": "apps not opened in over 2 months",
            "apps start with your Mac": "apps start with your Mac",
            "apps you can manage": "apps you can manage",
            "apps, largest first": "apps, largest first",
            "click to go back": "click to go back",
            "estimated savings from on-device ImageIO & hardware HEVC compression": "estimated savings from on-device ImageIO & hardware HEVC compression",
            "extensions installed across your browsers · click to remove": "extensions installed across your browsers · click to remove",
            "found": "found",
            "hover a slice": "hover a slice",
            "iCloud Drive Sync Metadata Bloat": "iCloud Drive Sync Metadata Bloat",
            "iCloud Drive, Dropbox, Google Drive & OneDrive caches": "iCloud Drive, Dropbox, Google Drive & OneDrive caches",
            "iCloud Drive, Dropbox, Google Drive and OneDrive aren't set up on this Mac.": "iCloud Drive, Dropbox, Google Drive and OneDrive aren't set up on this Mac.",
            "iCloud's background sync daemon (bird) has accumulated an oversized local session database.": "iCloud's background sync daemon (bird) has accumulated an oversized local session database.",
            "in AI tools & agents": "in AI tools & agents",
            "in Macintosh HD": "in Macintosh HD",
            "in files over 100 MB": "in files over 100 MB",
            "in files untouched for 365+ days": "in files untouched for 365+ days",
            "in installer files (Downloads and Desktop)": "in installer files (Downloads and Desktop)",
            "in leftovers from uninstalled apps": "in leftovers from uninstalled apps",
            "in rebuildable node_modules, target, .venv, .next & Pods folders": "in rebuildable node_modules, target, .venv, .next & Pods folders",
            "in visually similar burst & near-duplicate photos (64-bit dHash)": "in visually similar burst & near-duplicate photos (64-bit dHash)",
            "in your home folder": "in your home folder",
            "kept": "kept",
            "macOS downloads 4K live wallpaper videos into /Library/Application Support/com.apple.idleassetsd/Customer and counts them as System Data.": "macOS downloads 4K live wallpaper videos into /Library/Application Support/com.apple.idleassetsd/Customer and counts them as System Data.",
            "macOS groups caches, developer runtimes, VM disks, iOS backups, and APFS snapshots into one grey bar. Here is what is inside yours.": "macOS groups caches, developer runtimes, VM disks, iOS backups, and APFS snapshots into one grey bar. Here is what is inside yours.",
            "macOS idleassetsd has cached multiple gigabytes of 4K aerial screen-saver videos under System Data.": "macOS idleassetsd has cached multiple gigabytes of 4K aerial screen-saver videos under System Data.",
            "macOS keeps hourly APFS point-in-time snapshots on your internal SSD even when your backup drive isn't plugged in, preventing deleted files from freeing disk blocks immediately.": "macOS keeps hourly APFS point-in-time snapshots on your internal SSD even when your backup drive isn't plugged in, preventing deleted files from freeing disk blocks immediately.",
            "macOS shares Wi-Fi names only with apps allowed to use Location": "macOS shares Wi-Fi names only with apps allowed to use Location",
            "no sync caches need clearing": "no sync caches need clearing",
            "of cloud files on this Mac": "of cloud files on this Mac",
            "of clutter found": "of clutter found",
            "of junk found": "of junk found",
            "offline rule-based audit across LaunchAgents, Daemons, browser policies & PAC proxies": "offline rule-based audit across LaunchAgents, Daemons, browser policies & PAC proxies",
            "privacy trace found": "privacy trace found",
            "privacy traces found": "privacy traces found",
            "removable apps": "removable apps",
            "removed": "removed",
            "retrievable privacy traces on this Mac": "retrievable privacy traces on this Mac",
            "running processes": "running processes",
            "startup items": "startup items",
            "strip photo GPS/EXIF, PDF author history, and URL tracking tags 100% offline": "strip photo GPS/EXIF, PDF author history, and URL tracking tags 100% offline",
            "suspicious push alert site": "suspicious push alert site",
            "suspicious push alert sites": "suspicious push alert sites",
            "updates found · check-only by default": "updates found · check-only by default",
            "wasted by exact duplicate copies": "wasted by exact duplicate copies",
            "~/.grok/cache (preserves auth.json & config.toml)": "~/.grok/cache (preserves auth.json & config.toml)"
        ],
        .es: [
            "action.clean": "Limpiar",
            "action.review": "Revisar",
            "action.scan": "Analizar",
            "action.startOver": "Empezar de nuevo",
            "badge.offlineByDefault": "SIN CONEXIÓN POR DEFECTO · RED OPCIONAL",
            "nav.aiTools": "Herramientas IA",
            "nav.applications": "Aplicaciones",
            "nav.assistant": "Asistente",
            "nav.cloudCleanup": "Nube Local",
            "nav.myClutter": "Mis Archivos",
            "nav.performance": "Rendimiento",
            "nav.protection": "Protección",
            "nav.settings": "Ajustes",
            "nav.smartCare": "Cuidado Inteligente",
            "nav.spaceLens": "Mapa de Disco",
            "settings.exclusions": "Exclusiones",
            "settings.finderQuickActions": "Activar Acciones Rápidas de Finder (Mapa de Disco y Desinstalar)",
            "settings.general": "General",
            "settings.language": "Idioma de la interfaz",
            "settings.optInUpdater": "Activar comprobador opcional de actualizaciones (usa red solo al pulsar Comprobar)",
            "settings.schedule": "Programación y Alertas",
            "top.history": "Historial",
            "top.systemData": "Datos del Sistema",
            "4K Aerial Wallpaper Video Cache Bloat": "Exceso de Caché de Vídeos de Fondos Aéreos 4K",
            "4K Aerial Wallpapers & Screen Savers": "Fondos y Salvapantallas Aéreos 4K",
            "A background process appears to be crash-looping and writing gigabytes of crash dumps into DiagnosticReports.": "Un proceso en segundo plano parece fallar en bucle escribiendo gigabytes en DiagnosticReports.",
            "A downloaded macOS Software Update installer is sitting in /Library/Updates.": "Hay un instalador descargado de Actualización de Software ocupando espacio en /Library/Updates.",
            "A restart may help": "Un reinicio puede ayudar",
            "AI Editors": "Editores IA",
            "Coding Agents": "Agentes de código",
            "AI Tools": "Herramientas IA",
            "AI Tools & Worktrees": "Herramientas IA y Worktrees",
            "Active": "Activo",
            "Active today": "Activo hoy",
            "Add Developer Folder…": "Añadir carpeta de proyectos…",
            "Add to Exclusions": "Añadir a exclusiones",
            "Add-ons can read the pages you visit. Remove the ones you don't recognise.": "Las extensiones pueden leer las páginas que visitas. Elimina las que no reconozcas.",
            "Add…": "Añadir…",
            "Agent Git Worktrees": "Worktrees Git de Agentes",
            "Agent Worktrees": "Worktrees de Agentes",
            "Agent git worktrees & VM sandboxes": "Worktrees git de agentes y sandboxes VM",
            "Alert when free SSD space drops below threshold": "Avisar cuando el espacio libre del SSD baje del límite",
            "All": "Todo",
            "All AI Artifacts": "Todos los artefactos IA",
            "All Categories": "Todas las categorías",
            "All Junk": "Toda la basura",
            "All Tools": "Todas las herramientas",
            "All apps": "Todas las apps",
            "All cleanup scanners run 100% offline. Headless CLI: ClearMyMac --cli --dry-run --json": "Todos los escáneres de limpieza funcionan 100% sin conexión. CLI: ClearMyMac --cli --dry-run --json",
            "All other ClearMyMac scanners remain 100% offline. Nothing is ever downloaded or installed automatically.": "Todos los demás escáneres de ClearMyMac siguen 100% sin conexión. Nada se descarga ni instala automáticamente.",
            "Allow Opt-In Network Update Checks (Appcast XML Feeds & Homebrew Casks)": "Permitir comprobación opcional de actualizaciones en red (feeds XML Appcast y Homebrew Casks)",
            "Allowed": "Permitido",
            "Almost done…": "Casi listo…",
            "Already lean": "Ya optimizada",
            "App Databases & Sandboxed Containers": "Bases de Datos de Apps y Contenedores",
            "App Languages": "Idiomas de Apps",
            "App Updates (Opt-In)": "Actualizaciones de Apps (Opcional)",
            "App data": "Datos de app",
            "App settings, offline databases, AI model weights, and leftover folders from uninstalled apps in ~/Library/Application Support & Containers.": "Datos de apps, modelos IA sin conexión y carpetas huérfanas de apps desinstaladas en ~/Library/Application Support y Containers.",
            "Apple system items stay protected — orphaned & unsigned third-party agents are highlighted.": "Los elementos de Apple quedan protegidos; se resaltan los agentes huérfanos o sin firma.",
            "Application Caches & Diagnostic Logs": "Cachés de Aplicaciones y Registros de Diagnóstico",
            "Application Support": "Soporte de Aplicaciones",
            "Applications": "Aplicaciones",
            "Assistant": "Asistente",
            "Audit launch persistence, spot orphaned agents, free up RAM, and unmask APFS snapshots & VM disks.": "Audita elementos de inicio, detecta agentes huérfanos, cierra procesos pesados y gestiona instantáneas APFS y discos VM.",
            "Automatic backup saved before revoking browser push permissions.": "Se guarda una copia de seguridad automática antes de revocar permisos Web Push.",
            "Back to Map": "Volver al mapa",
            "Back to overview": "Volver al resumen",
            "Back to the start page": "Volver a la página inicial",
            "Battery": "Batería",
            "Best Shot · Kept": "Mejor toma · Conservada",
            "Block rogue browser push alerts, wipe digital traces, and scrub hidden file & link trackers.": "Bloquea alertas Web Push fraudulentas, audita persistencia sin conexión, borra rastros y limpia metadatos EXIF/PDF y enlaces.",
            "Broken Preferences": "Preferencias Dañadas",
            "Browser & app leftovers": "Restos de navegadores y aplicaciones",
            "Browser Extensions": "Extensiones Web",
            "Browser Policy": "Política de navegador",
            "Build caches, DerivedData and old simulators.": "Cachés de compilación, DerivedData y simuladores antiguos.",
            "CPU": "CPU",
            "Cache/Temp": "Caché/Temp",
            "Cached debug symbols and simulator caches; Xcode re-downloads them on demand when a device connects.": "Símbolos de depuración y cachés de simulador; Xcode los vuelve a descargar cuando conectas un dispositivo.",
            "Cached local preview & simulator bundles": "Paquetes locales en caché de vista previa y simulador",
            "Cached weights & datasets in ~/.cache/huggingface/hub (opt-in)": "Pesos y datasets en caché en ~/.cache/huggingface/hub (opcional)",
            "Caches": "Cachés",
            "Caches & Logs": "Cachés y Registros",
            "Caches, Logs & Sandboxes": "Cachés, Registros y Sandboxes",
            "Caches, logs and temp files apps rebuild on their own.": "Cachés, registros y archivos temporales que las apps recrean automáticamente.",
            "Caches, logs, Trash & dev toolchains ready to scan": "Cachés, registros, Papelera y herramientas dev listos para analizar",
            "Cancel": "Cancelar",
            "Charging…": "Cargando…",
            "Check Without Installing": "Comprobar sin instalar",
            "Check-only by default via the app's official HTTPS release feed; nothing installs automatically.": "Solo consulta por defecto mediante el feed HTTPS oficial de la app; nada se instala solo.",
            "Checking app usage…": "Comprobando uso de aplicaciones…",
            "Checking cloud storage…": "Revisando almacenamiento en la nube…",
            "Checking what slows you down…": "Comprobando el rendimiento…",
            "Checking…": "Comprobando…",
            "Choose Files…": "Elegir archivos…",
            "Claude Code, Codex, Gemini, Grok & agent worktrees": "Claude Code, Codex, Gemini, Grok y worktrees de agentes",
            "Claude, ChatGPT, Codex, Gemini & Grok caches": "Cachés de Claude, ChatGPT, Codex, Gemini y Grok",
            "Clean": "Limpiar",
            "Clean Copied Link": "Limpiar enlace copiado",
            "Clean Logs in Smart Care and check Performance → Startup Items for orphaned LaunchAgents.": "Limpia los registros en Cuidado Inteligente y revisa Rendimiento → Elementos de Inicio en busca de agentes huérfanos.",
            "Clean selected AI tool items?": "¿Limpiar elementos seleccionados de herramientas IA?",
            "Clean — no embedded GPS/EXIF/author tags detected": "Limpio — sin etiquetas GPS/EXIF ni autor incrustadas",
            "Cleaned caches, leftovers, and compressed originals move to Trash first and are logged in Cleanup History for 1-click restore.": "Las cachés limpiadas, restos y originales comprimidos van primero a la Papelera y se registran en el Historial para restaurarlos en 1 clic.",
            "Cleaning selected AI artifacts…": "Limpiando artefactos de IA seleccionados…",
            "Cleaning up…": "Limpiando…",
            "Cleanup History & Storage Trends": "Historial de Limpieza y Tendencias de Espacio",
            "Cleanup history, 1-click Trash restore & storage growth trends": "Historial de limpieza, restauración en 1 clic desde la Papelera y tendencias",
            "Clear All": "Borrar todo",
            "Clear List": "Vaciar lista",
            "Clear Selection": "Borrar selección",
            "Click Add… or right-click any item in a scan list to exclude it.": "Haz clic en Añadir… o clic derecho sobre cualquier elemento analizado para excluirlo.",
            "Click Refresh Local App List (Offline) or Check Without Installing": "Haz clic en Actualizar lista local (Sin conexión) o en Comprobar sin instalar",
            "Click a slice or a folder to go inside · click the centre to go back": "Haz clic en un sector o carpeta para entrar · clic en el centro para volver",
            "Clipboard Tracking-Link Sanitizer": "Limpiador de Enlaces con Rastreadores en Portapapeles",
            "Clipboard URL Tracker Cleaner": "Limpiador de Enlaces en Portapapeles",
            "Clipboard already clean": "Portapapeles ya limpio",
            "Clipboard cleared.": "Portapapeles vaciado.",
            "Clipboard runs 100% offline — nothing leaves your Mac.": "El portapapeles se procesa 100% sin conexión: nada sale de tu Mac.",
            "Cloud Cleanup": "Nube Local",
            "Compiled bundler output recreated on next build; source components and configs stay untouched.": "Salida compilada recreada en el próximo build; componentes fuente y configuración intactos.",
            "Compiled target artifacts recreated by cargo build or mvn package; source code is untouched.": "Artefactos compilados recreados con cargo build o mvn package; el código fuente queda intacto.",
            "Complete app + ~/Library leftover removal": "Eliminación completa de app + restos en ~/Library",
            "Compresses image on-device via Apple ImageIO and moves the untouched original to macOS Trash first for 1-click restore.": "Comprime la imagen localmente con Apple ImageIO y mueve el original intacto a la Papelera para restaurarlo en 1 clic.",
            "Configuration Profile": "Perfil de configuración",
            "Container & VM disk images are read-only insights so active volumes stay safe.": "Las imágenes de contenedores y VMs se muestran en solo lectura para proteger tus volúmenes activos.",
            "Container & Virtual Machine Disk Images": "Imágenes de Disco de Contenedores y Máquinas Virtuales",
            "Container & Virtual Machine Disks": "Discos de Contenedores y Máquinas Virtuales",
            "Containers": "Contenedores",
            "Cookies & Website Data": "Cookies y Datos de Sitios",
            "Copy Path": "Copiar ruta",
            "Corrupt settings files and dead symlinks.": "Archivos de configuración dañados y enlaces simbólicos rotos.",
            "Creative & Messaging Caches": "Cachés Creativas y de Mensajería",
            "Daily": "Diario",
            "Delete Local Snapshots": "Eliminar instantáneas locales",
            "Dependency tree recreated anytime via npm, pnpm, yarn, or bun install; package.json & lockfiles stay untouched.": "Dependencias recreables con npm, pnpm, yarn o bun install; package.json y lockfiles quedan intactos.",
            "DerivedData, iOS/watchOS simulator runtimes, and device debug symbols in ~/Library/Developer — often the #1 hidden culprit behind 50–200 GB System Data on developer Macs.": "DerivedData, simuladores iOS/watchOS y símbolos en ~/Library/Developer: a menudo el culpable nº 1 de 50–200 GB en Datos del Sistema.",
            "Deselect All": "Deseleccionar todo",
            "Deselect Shown": "Deseleccionar visibles",
            "Deselect all": "Deseleccionar todo",
            "Desktop Codex app cache & update bundles": "Caché de la app Codex de escritorio y paquetes de actualización",
            "Detect ~/Library leftovers when an app is moved to Trash": "Detectar restos en ~/Library al mover una app a la Papelera",
            "Dev Build Folders": "Carpetas Build Dev",
            "Dev project purge (node_modules, target, .venv)": "Purga de proyectos dev (node_modules, target, .venv)",
            "Development Junk": "Basura de Desarrollo",
            "Diagnostic and crash log history; apps create fresh log files automatically when needed.": "Historial de registros de diagnóstico y fallos; las apps crean registros nuevos cuando hace falta.",
            "Diagnostic logs & crash reports": "Registros de diagnóstico e informes de fallos",
            "Digging through your files…": "Analizando tus archivos…",
            "Disk": "Disco",
            "Do NOT delete session/db manually while syncing — let iCloud finish syncing or toggle Optimize Mac Storage in System Settings → Apple Account → iCloud.": "NO borres session/db manualmente mientras sincroniza; deja que iCloud termine o ajusta Optimizar almacenamiento del Mac.",
            "Done": "Listo",
            "Downloaded HuggingFace, Ollama & LM Studio model weights.": "Pesos de modelos descargados de HuggingFace, Ollama y LM Studio.",
            "Downloaded package archive cache; package managers fetch needed versions again automatically.": "Caché de paquetes descargados; el gestor de paquetes vuelve a descargar las versiones necesarias.",
            "Downloads History": "Historial de Descargas",
            "Drag & drop any .app onto this window to inspect instantly": "Arrastra cualquier .app a esta ventana para inspeccionarla al instante",
            "Drop Application to Inspect & Uninstall": "Suelta una aplicación para inspeccionar y desinstalar",
            "Drop JPEG, PNG, HEIC, TIFF, WebP, or PDF files to strip GPS coordinates, camera serials, device maker notes, and PDF author/creator history.": "Arrastra archivos JPEG, PNG, HEIC, TIFF, WebP o PDF para eliminar coordenadas GPS, número de serie de cámara y autoría de PDF.",
            "Drop photos or PDFs here, or click Choose Files…": "Suelta fotos o PDFs aquí, o haz clic en Elegir archivos…",
            "Duplicates": "Duplicados",
            "EXIF / PDF metadata & tracking-link scrubber": "Limpiador de metadatos EXIF/PDF y enlaces con rastreadores",
            "Enable Finder Quick Actions (Space Lens & Uninstall)": "Activar Acciones Rápidas de Finder (Mapa de Disco y Desinstalar)",
            "Enable Opt-In App Update Checker (uses network only on Check)": "Activar comprobador opcional de actualizaciones (usa red solo al pulsar Comprobar)",
            "Estimating…": "Calculando…",
            "Ethernet": "Ethernet",
            "Every Smart Care, AI Tools, Clutter, or CLI cleanup session appears here with paths, safety reasons, and 1-click Trash restore.": "Cada limpieza de Cuidado Inteligente, IA, Archivos o CLI aparece aquí con rutas, razones de seguridad y restauración en 1 clic.",
            "Every app is in use": "Todas las apps están en uso",
            "Every file is one of a kind.": "Cada archivo es único.",
            "Everything goes to the Trash, so you can still restore it.": "Todo pasa a la Papelera, así que aún podrás restaurarlo.",
            "Everything was touched this year.": "Todos los archivos se abrieron este año.",
            "Exact SHA-256 duplicates & large downloads": "Duplicados exactos SHA-256 y descargas grandes",
            "Excellent": "Excelente",
            "Exclude": "Excluir",
            "Excluded Paths & Applications": "Rutas y Aplicaciones Excluidas",
            "Exclusions": "Exclusiones",
            "Explain System Data": "Explicar Datos del Sistema",
            "Export Log (.txt)": "Exportar registro (.txt)",
            "Fair": "Aceptable",
            "Files already sitting in your Trash.": "Archivos que ya están en tu Papelera.",
            "Files are deleted permanently. This cannot be undone.": "Los archivos se eliminarán permanentemente. No se puede deshacer.",
            "Files outside the app bundle (matched by bundle id + name)": "Archivos fuera del paquete de la app (por identificador y nombre)",
            "Files you previously moved to the Trash bin.": "Archivos que ya habías movido previamente a la Papelera.",
            "Filter AI artifacts…": "Filtrar artefactos de IA…",
            "Filter apps…": "Filtrar apps…",
            "Filter items…": "Filtrar elementos…",
            "Filter leftovers…": "Filtrar restos…",
            "Finder Integration, Sentinel & Interface": "Integración con Finder, Monitor de Papelera e Interfaz",
            "Folder-by-folder map": "Mapa carpeta por carpeta",
            "Forgotten .dmg & .pkg installers": "Instaladores .dmg y .pkg olvidados",
            "Free Up": "Liberar",
            "Freeing cloud cache…": "Liberando caché de nube…",
            "Freeing…": "Liberando…",
            "Full device backups created by Finder live in ~/Library/Application Support/MobileSync/Backup under System Data.": "Las copias completas creadas con Finder se guardan en ~/Library/Application Support/MobileSync/Backup dentro de Datos del Sistema.",
            "General": "General",
            "Good": "Bueno",
            "Grant Full Disk Access to also audit Safari notification permissions.": "Concede Acceso total al disco para auditar también los permisos de notificaciones de Safari.",
            "Group Containers": "Contenedores de Grupo",
            "Headless Cowork VM image; recreated on demand if Cowork runs": "Imagen VM sin interfaz de Cowork; se recrea bajo demanda si usas Cowork",
            "Heaviest apps": "Apps más pesadas",
            "Heaviest right now": "Más pesados ahora mismo",
            "Heavy Consumers": "Consumo Elevado",
            "Heavy apps & memory hogs": "Apps pesadas y procesos que consumen RAM",
            "High Risk": "Alto Riesgo",
            "History": "Historial",
            "Home": "Inicio",
            "Home Folder": "Carpeta personal",
            "Homebrew Cask": "Homebrew Cask",
            "In Downloads, Documents, Desktop and your media folders · nothing is selected until you choose": "En Descargas, Documentos, Escritorio y carpetas multimedia · nada se selecciona sin tu permiso",
            "Include": "Incluir",
            "Include Apple Photos Library": "Incluir Fototeca de Fotos de Apple",
            "Info": "Info",
            "Inspect Leftovers": "Inspeccionar restos",
            "Installers": "Instaladores",
            "Installs a lightweight user LaunchAgent that runs Smart Care in preview-only mode (--dry-run) and posts a local macOS summary notification. It never deletes files automatically.": "Instala un LaunchAgent ligero de usuario que ejecuta Cuidado Inteligente en modo vista previa (--dry-run) y muestra una notificación local. Nunca borra archivos automáticamente.",
            "Interactive visual map of folders filling your drive": "Mapa visual interactivo de las carpetas que ocupan tu disco",
            "Interface Language": "Idioma de la interfaz",
            "Isolated Python virtual environment recreated from pyproject.toml or requirements.txt.": "Entorno virtual Python recreable desde pyproject.toml o requirements.txt.",
            "Items already in the Trash are deleted permanently.": "Los elementos que ya están en la Papelera se eliminan definitivamente.",
            "Empty the Trash when you are ready to get this space back.": "Vacía la Papelera cuando quieras recuperar este espacio.",
            "Items are deleted permanently. This cannot be undone.": "Los elementos se eliminarán permanentemente. Esta acción no se puede deshacer.",
            "Items are moved to the Trash & logged in History so you can restore them in 1 click.": "Los elementos van a la Papelera y se guardan en el Historial para restaurarlos en 1 clic.",
            "Items are moved to the Trash so you can restore them if needed.": "Los elementos se mueven a la Papelera para que puedas restaurarlos si hace falta.",
            "Items are moved to the Trash — you can still restore them.": "Los elementos se mueven a la Papelera: aún puedes restaurarlos.",
            "Items inside these folders or app bundles are hidden from cleanup scans.": "Los elementos dentro de estas carpetas o paquetes de apps se ocultan de los análisis.",
            "Keep cloud storage light on disk without touching what's synced.": "Mantén ligeras las cachés locales de tus nubes sin tocar tus archivos sincronizados.",
            "Kept protected from automated deletion; prune unused images inside Docker/OrbStack.": "Protegidos contra borrado automático; limpia imágenes no usadas desde Docker u OrbStack.",
            "Large": "Grande",
            "Large Files": "Archivos Grandes",
            "Large, old, and duplicate files in your home folders": "Archivos grandes, antiguos, duplicados y carpetas build en tu usuario",
            "Launch Agent": "Agente Launch",
            "Launch Agents": "Agentes Launch",
            "User Data & Settings": "Datos y ajustes del usuario",
            "Selected": "Seleccionado",
            "Not selected": "No seleccionado",
            "Select": "Seleccionar",
            "Deselect": "Deseleccionar",
            "Folders": "Carpetas",
            "Enclosing Folder": "Carpeta contenedora",
            "Space Lens map": "Mapa de Space Lens",
            "The list beside the map has one row per item.": "La lista junto al mapa tiene una fila por elemento.",
            "Launch Daemon": "Demonio Launch",
            "Launch Daemons": "Demonios Launch",
            "Leftovers": "Restos",
            "Local APFS snapshots & virtual disks": "Instantáneas APFS locales y discos virtuales",
            "Local LLMs": "LLMs Locales",
            "Local Model Weights": "Modelos LLM Locales",
            "Local Scrubber": "Limpiador Local",
            "Local Time Machine APFS snapshots and virtual machine disk images hidden inside System Data.": "Instantáneas locales APFS de Time Machine e imágenes de máquinas virtuales ocultas en Datos del Sistema.",
            "Attachments you opened from Mail. One you edited afterwards may be saved only here, so look before you remove it.": "Adjuntos que abriste desde Mail. Si editaste alguno después, puede estar guardado solo aquí, así que revísalos antes de eliminarlos.",
            "Local iOS backups, Mail downloads and Messages attachments.": "Copias locales de iOS, descargas de Mail y adjuntos de Mensajes.",
            "Local iPhone & iPad Backups": "Copias de Seguridad Locales de iPhone y iPad",
            "Local images generated during Codex sessions": "Imágenes locales generadas durante sesiones de Codex",
            "Local prompt transcripts, auto-memories & generated media.": "Transcripciones locales, memorias automáticas y medios generados.",
            "Login Item": "Elemento de inicio",
            "Login items & orphaned launch agents": "Elementos de inicio y agentes huérfanos",
            "Login items, orphaned agents, active RAM hogs & APFS snapshots": "Inicio, agentes huérfanos, consumo de RAM e instantáneas APFS",
            "Logins, API keys, settings.json, config.toml and CLAUDE.md/AGENTS.md rules are never touched.": "Los inicios de sesión, claves API, settings.json, config.toml y reglas CLAUDE.md/AGENTS.md nunca se tocan.",
            "Logs": "Registros",
            "Looking for installers…": "Buscando instaladores…",
            "Looking for traces…": "Buscando rastros de privacidad…",
            "Low-storage threshold:": "Umbral de poco espacio:",
            "Mac Health:": "Salud del Mac:",
            "Macintosh HD": "Macintosh HD",
            "Look through both before you remove anything: an attachment you opened and edited may be saved only here.": "Revisa ambos antes de eliminar nada: un adjunto que abriste y editaste puede estar guardado solo aquí.",
            "Malformed or broken settings file; moving it to Trash lets the app write clean defaults.": "Archivo de preferencias dañado; moverlo a la Papelera permite que la app cree ajustes limpios.",
            "Manage All Apps": "Gestionar todas las apps",
            "Managed by macOS": "Gestionado por macOS",
            "Managed by macOS idleassetsd; switch to a static wallpaper if disk space is tight.": "Gestionado por idleassetsd de macOS; cambia a un fondo estático si necesitas espacio.",
            "Managed by your local Homebrew Caskroom; preview updates first or upgrade on demand.": "Gestionado por Homebrew Caskroom local; previsualiza actualizaciones o actualiza bajo demanda.",
            "Map": "Mapa",
            "Map My Space": "Mapear mi disco",
            "Mapping your space…": "Mapeando tu disco…",
            "Measuring ~/Library & known macOS storage bug paths…": "Midiendo ~/Library y rutas de errores conocidos de almacenamiento en macOS…",
            "Measuring…": "Midiendo…",
            "Media Squeezer": "Compresor Multimedia",
            "Memories & Transcripts": "Memorias y Transcripciones",
            "Memories, Sessions & Media": "Memorias, Sesiones y Medios",
            "Memory": "Memoria",
            "Messages & Mail Downloaded Attachments": "Adjuntos Descargados de Mensajes y Mail",
            "Metadata & Link Scrubber": "Limpiador de Metadatos y Enlaces",
            "Metadata & Links": "Metadatos y Enlaces",
            "Move items to macOS Trash by default (recommended)": "Mover elementos a la Papelera de macOS por defecto (recomendado)",
            "Move to Trash (safe removal)": "Mover a la Papelera (eliminación segura)",
            "Move to Trash (safer)": "Mover a la Papelera (más seguro)",
            "Moved safely to macOS Trash first so you can restore it anytime.": "Se mueve primero a la Papelera de macOS para que puedas restaurarlo cuando quieras.",
            "My Clutter": "Mis Archivos",
            "Needs care": "Requiere atención",
            "Network": "Red",
            "Network Proxy": "Proxy de red",
            "No .dmg or .pkg files in Downloads or on the Desktop.": "No hay archivos .dmg o .pkg en Descargas ni en el Escritorio.",
            "No AI artifacts match this filter": "Ningún artefacto de IA coincide con este filtro",
            "No Docker, OrbStack, UTM, or Parallels virtual disk images detected.": "No se detectaron discos virtuales de Docker, OrbStack, UTM ni Parallels.",
            "No browser extensions found": "No se encontraron extensiones de navegador",
            "No build folders": "Sin carpetas de compilación",
            "No cleanup sessions recorded yet": "Aún no hay sesiones de limpieza registradas",
            "No cloud storage found": "No se detectó almacenamiento en la nube",
            "No cloud storage providers found": "No se encontraron proveedores de nube configurados",
            "No duplicates": "Sin duplicados",
            "No exact duplicates found — files are hashed by content": "No se encontraron duplicados exactos (verificados por contenido SHA-256)",
            "No exclusions configured": "No hay exclusiones configuradas",
            "No extensions": "Sin extensiones",
            "No files of 100 MB or more here": "Aquí no hay archivos de 100 MB o más",
            "No files untouched in over a year": "No hay archivos sin usar desde hace más de un año",
            "No installer files": "Sin archivos instaladores",
            "No installer files in Downloads or on the Desktop": "No hay instaladores en Descargas ni en el Escritorio",
            "No large files": "Sin archivos grandes",
            "No large files over 100 MB": "No hay archivos grandes de más de 100 MB",
            "No leftovers": "Sin restos",
            "No leftovers — every app's files are accounted for": "Sin restos: todos los archivos pertenecen a apps instaladas",
            "No local APFS snapshots are currently holding space.": "Actualmente no hay instantáneas APFS locales reteniendo espacio.",
            "No local Time Machine snapshots currently mounted on /.": "No hay instantáneas locales de Time Machine montadas actualmente en /.",
            "No local snapshots": "Sin instantáneas locales",
            "No local sync caches worth clearing": "No hay cachés de sincronización locales que limpiar",
            "No near-duplicate photo bursts found.": "No se encontraron ráfagas ni fotos casi idénticas.",
            "No node_modules, target, .venv, .next, or Pods folders found — click Add Developer Folder… to scan custom paths.": "No se encontraron carpetas node_modules, target, .venv, .next ni Pods — haz clic en Añadir carpeta de proyectos… para analizar otras rutas.",
            "No node_modules, target, or .venv found.": "No se encontraron carpetas node_modules, target ni .venv.",
            "No old files": "Sin archivos antiguos",
            "No oversized unoptimized images or high-bitrate videos found in ~/Pictures, ~/Movies, Desktop, or Downloads": "No se encontraron imágenes sin optimizar ni vídeos pesados en ~/Pictures, ~/Movies, Escritorio o Descargas",
            "No privacy traces left": "No quedan rastros de privacidad",
            "No related files outside the bundle — removing the app covers everything.": "No hay archivos asociados fuera del paquete: eliminar la app lo cubre todo.",
            "No removable applications found": "No se encontraron aplicaciones eliminables",
            "No running processes measured": "No se midieron procesos en ejecución",
            "No similar photos": "Sin fotos similares",
            "No startup items found": "No se encontraron elementos de inicio",
            "No suspicious persistence plists, proxy hijacks, or policy overrides found": "No se encontraron plists persistentes sospechosos, proxies secuestrados ni políticas forzadas",
            "No sync cache worth clearing": "Sin caché de sincronización que limpiar",
            "No traces left": "Sin rastros pendientes",
            "No tracking query parameters detected.": "No se detectaron parámetros de rastreo en el enlace.",
            "No visually similar photo bursts found in ~/Pictures, Desktop, or Downloads": "No se encontraron ráfagas ni fotos similares en ~/Pictures, Escritorio o Descargas",
            "No web push sites": "Sin sitios Web Push",
            "No websites are allowed to push desktop alerts": "Ningún sitio web tiene permiso para enviar alertas de escritorio",
            "No websites are permitted to send desktop push alerts.": "Ningún sitio web tiene permiso para enviar notificaciones de escritorio.",
            "None": "Ninguno",
            "Nothing has sat unopened for two months.": "Ninguna aplicación lleva más de dos meses sin abrirse.",
            "Nothing inside this folder was mapped.": "No se encontraron elementos mapeables en esta carpeta.",
            "Nothing lingering in this category": "No hay elementos pendientes en esta categoría",
            "Nothing over 100 MB.": "Ningún archivo supera los 100 MB.",
            "Nothing to clean — your Mac is already spotless.": "Nada que limpiar: tu Mac ya está impecable.",
            "Nothing to wipe.": "Nada que borrar.",
            "OFFLINE BY DEFAULT · OPT-IN NETWORK": "SIN CONEXIÓN POR DEFECTO · RED OPCIONAL",
            "Off": "Desactivado",
            "Official Appcast": "Appcast Oficial",
            "Official Gemini desktop app cache": "Caché de la aplicación oficial Gemini de escritorio",
            "Offline": "Sin conexión",
            "Old Files": "Archivos Antiguos",
            "Old packaged .xcarchive build bundles; remove once distributed or backed up.": "Paquetes antiguos de compilación .xcarchive; elimínalos una vez distribuidos o respaldados.",
            "On power adapter": "Conectado a corriente",
            "One scan that sweeps away system junk, developer toolchain caches, logs, and Trash bins.": "Un solo análisis que limpia cachés del sistema, herramientas de desarrollo, registros y la Papelera.",
            "One-click removal": "Eliminación en un clic",
            "Only Apple starts up": "Solo inician servicios de Apple",
            "Only projects untouched for 30+ days and clean in Git are pre-selected by default.": "Por defecto solo se preseleccionan proyectos sin tocar durante más de 30 días y sin cambios pendientes en Git.",
            "Open ClearMyMac": "Abrir ClearMyMac",
            "Open Photo & PDF Metadata Scrubber": "Abrir limpiador de metadatos de fotos y PDF",
            "Open Scrubber": "Abrir limpiador",
            "Open System Settings → General → Software Update and install the pending update — macOS purges the installer automatically afterward.": "Abre Ajustes del Sistema → General → Actualización de software e instala la actualización; macOS borrará el instalador después.",
            "Opt-In Non-App-Store Update Checker": "Comprobador Opcional de Actualizaciones (Fuera del App Store)",
            "Opt-in": "Opcional",
            "Opt-in check-only mode · zero background network activity when closed": "Modo opcional de solo consulta · cero actividad de red en segundo plano",
            "Opt-in local Messages media archive; kept unselected by default to protect chat photos.": "Archivo multimedia local de Mensajes (opcional); desmarcado por defecto para proteger tus fotos.",
            "Opt-in local iOS/iPadOS backup; kept unselected by default so you only remove old device backups.": "Copia local opcional de iOS/iPadOS; desmarcada por defecto para que solo borres copias antiguas.",
            "Opt-in memories, transcripts & local models": "Memorias, transcripciones y modelos locales opcionales",
            "Opt-in update checker for non-App-Store apps (offline by default)": "Comprobador opcional de actualizaciones fuera del App Store (sin conexión por defecto)",
            "Orphan leftovers from previously deleted apps": "Restos huérfanos de aplicaciones ya eliminadas",
            "Orphaned — binary missing": "Huérfano — falta el ejecutable",
            "Other": "Otros",
            "PDF Author & Producer Scrubber": "Limpiador de Autor en PDF",
            "Parallel git checkouts from Claude Code, Codex & Cursor.": "Copias git paralelas de Claude Code, Codex y Cursor.",
            "Paste or inspect a URL with tracking parameters…": "Pega o inspecciona una URL con parámetros de rastreo…",
            "Pending macOS Update Package Staged on Disk": "Instalador de Actualización de macOS Pendiente en Disco",
            "Perceptual similar & burst photos": "Fotos similares y ráfagas (dHash perceptual)",
            "Performance": "Rendimiento",
            "Persistence Audit": "Auditoría de Persistencia",
            "Photo & PDF Metadata Scrubber": "Limpiador de Metadatos de Fotos y PDF",
            "Photo EXIF & GPS Stripper": "Eliminador de EXIF y GPS en Fotos",
            "Pixel resolution & color profiles stay intact.": "La resolución en píxeles y los perfiles de color se mantienen intactos.",
            "Plain-Language \"System Data\" Explainer": "Explicación Clara de \"Datos del Sistema\"",
            "Plain-language breakdown of macOS System Data & known storage bugs": "Desglose claro de Datos del Sistema de macOS y errores conocidos de almacenamiento",
            "Play macOS sound effects on scan & cleanup completion": "Reproducir efectos de sonido al terminar de analizar o limpiar",
            "Power": "Alimentación",
            "Power adapter": "Adaptador de corriente",
            "Preferences": "Preferencias",
            "Preparing AI tools scan…": "Preparando análisis de IA…",
            "Preparing map…": "Preparando mapa…",
            "Preparing removal…": "Preparando eliminación…",
            "Preparing…": "Preparando…",
            "Privacy": "Privacidad",
            "Privacy Traces": "Rastros de Privacidad",
            "Privacy traces & hijacker policy audit": "Auditoría de rastros de privacidad y políticas secuestradas",
            "Protection": "Protección",
            "Pulled Ollama models in ~/.ollama/models (opt-in)": "Modelos descargados de Ollama en ~/.ollama/models (opcional)",
            "Quit": "Salir",
            "Quit ClearMyMac": "Salir de ClearMyMac",
            "Quit asks apps to exit first, then force-quits stubborn ones — unsaved work may be lost.": "Salir pide primero a las apps cerrarse normalmente y fuerza las que no respondan (guarda tus cambios antes).",
            "Rarely changed": "Casi sin cambios",
            "Read Clipboard": "Leer portapapeles",
            "Read-only footprint of virtual Linux & macOS disks hidden inside ~/Library/Containers. Kept protected from automated deletion so container volumes are never wiped by accident.": "Tamaño en solo lectura de discos virtuales Linux y macOS en ~/Library/Containers. Protegidos contra borrado automático para no perder volúmenes de contenedores.",
            "Reading your apps…": "Analizando tus aplicaciones…",
            "Rebuildable developer toolchain cache; source repositories and credentials remain untouched.": "Caché regenerable de herramientas de desarrollo; repositorios y credenciales quedan intactos.",
            "Rebuilt automatically by Xcode on your next build; source code and project settings are untouched.": "Xcode lo reconstruye automáticamente en la próxima compilación; tu código fuente queda intacto.",
            "Rebuilt automatically by apps & CLIs — never logs you out.": "Recreados automáticamente por apps y CLIs — nunca cierran tu sesión.",
            "Recent": "Reciente",
            "Recent Items": "Elementos Recientes",
            "Recent items, download history and website data apps keep about you.": "Elementos recientes, historial de descargas y datos web guardados localmente.",
            "Reclaim gigabytes from Claude Code, ChatGPT & Codex, Gemini, Grok, AI editors, and agent git worktrees — without touching logins, API keys, or rules.": "Recupera gigabytes de Claude Code, ChatGPT y Codex, Gemini, Grok, editores IA y worktrees git — sin tocar sesiones, claves API ni reglas.",
            "Refresh": "Actualizar",
            "Refresh Local App List (Offline)": "Actualizar lista local (Sin conexión)",
            "Regenerable media preview/render cache; project files and chat histories are never touched.": "Caché regenerable de vista previa/render; proyectos e historiales de chat nunca se tocan.",
            "Regenerable video render caches and messaging media caches.": "Cachés regenerables de renderizado de vídeo y multimedia de mensajería.",
            "Release Page ↗": "Página de versión ↗",
            "Remove": "Eliminar",
            "Remove All Leftovers": "Eliminar todos los restos",
            "Remove Selected": "Eliminar seleccionados",
            "Remove Startup Items": "Eliminar elementos de inicio",
            "Remove exclusion": "Quitar exclusión",
            "Remove selected items?": "¿Eliminar elementos seleccionados?",
            "Removed apps left nothing behind.": "Las aplicaciones eliminadas no dejaron restos.",
            "Removing selected items…": "Eliminando elementos seleccionados…",
            "Restore": "Restaurar",
            "Restore items still in macOS Trash, review why each item was safe, or export a plain-text log.": "Restaura elementos que sigan en la Papelera, revisa por qué cada elemento era seguro o exporta el registro en texto.",
            "Restored": "Restaurado",
            "Restored item back to its original path.": "Elemento restaurado en su ubicación original.",
            "Retry": "Reintentar",
            "Reveal": "Mostrar",
            "Reveal in Finder": "Mostrar en Finder",
            "Reveals the .app bundle alongside all ~/Library caches, preferences, and containers": "Muestra el paquete .app junto con cachés, preferencias y contenedores en ~/Library",
            "Review": "Revisar",
            "Review All": "Revisar todo",
            "Review Caches": "Revisar cachés",
            "Review Manually": "Revisar manualmente",
            "Review Startup Items": "Revisar inicio",
            "Review Traces": "Revisar rastros",
            "Review Web Push Alerts": "Revisar alertas Web Push",
            "Review in Smart Care → System Data & Backups if you already use iCloud Backup.": "Revísalas en Cuidado Inteligente → Datos del Sistema y Copias si ya usas Copia en iCloud.",
            "Right-click to reveal or exclude": "Clic derecho para mostrar o excluir",
            "Rule-based 100% offline audit of LaunchAgents, LaunchDaemons, Browser Managed Policies, PAC Proxies, and Configuration Profiles. Every flag discloses its exact rule ID and reason.": "Auditoría 100% sin conexión basada en reglas de LaunchAgents, LaunchDaemons, políticas de navegador, proxies PAC y perfiles. Cada alerta muestra su código de regla y motivo.",
            "Run Smart Care": "Ejecutar Cuidado Inteligente",
            "Run two or more Smart Care scans over time to see which caches or folders grew since your previous scan.": "Ejecuta dos o más análisis de Cuidado Inteligente para ver qué cachés o carpetas crecieron desde la vez anterior.",
            "Runaway Crash Report Log Accumulation": "Acumulación Excesiva de Informes de Fallos",
            "Safari extensions need Full Disk Access to be listed": "Las extensiones de Safari requieren Acceso total al disco para listarse",
            "Safe in Smart Care": "Seguro en Cuidado Inteligente",
            "Safe to Thin": "Seguro de reducir",
            "Safe to clean DerivedData & old DeviceSupport in Smart Care.": "Es seguro limpiar DerivedData y DeviceSupport antiguos en Cuidado Inteligente.",
            "Safe to clean via Smart Care — apps rebuild active caches automatically.": "Seguro de limpiar con Cuidado Inteligente: las apps recrean las cachés necesarias.",
            "Safe to rebuild": "Seguro de reconstruir",
            "Safety & Cleanup": "Seguridad y Limpieza",
            "Sanitize & Copy Clean Link": "Limpiar y copiar enlace limpio",
            "Save Clean Copies": "Guardar copias limpias",
            "Saved Application State": "Estado Guardado",
            "Scam browser push alert revoker": "Bloqueador de alertas Web Push fraudulentas",
            "Scan": "Analizar",
            "Scan Again": "Analizar de nuevo",
            "Scan Current Tool": "Analizar herramienta actual",
            "Scan complete": "Análisis completado",
            "Scanning AI tools & worktrees…": "Analizando herramientas IA y worktrees…",
            "Scanning Photos Library…": "Analizando Fototeca…",
            "Scans ~/Pictures, Desktop & Downloads offline. Optionally include your macOS Apple Photos Library via PhotoKit.": "Analiza ~/Pictures, Escritorio y Descargas sin conexión. Opcionalmente incluye tu Fototeca de Apple mediante PhotoKit.",
            "Schedule & Alerts": "Programación y Alertas",
            "Scheduled Preview Scans": "Análisis Preventivos Programados",
            "Scrub EXIF": "Limpiar EXIF",
            "Scrub In-Place (Trash Originals)": "Limpiar en el sitio (Originales a Papelera)",
            "Searching related files…": "Buscando archivos relacionados…",
            "See exactly what fills your disk, folder by folder — then dig in and remove in one click.": "Visualiza exactamente qué llena tu disco, carpeta por carpeta, y elimina en un clic.",
            "Select 30d+ Clean Only": "Solo inactivos 30d+ y limpios en Git",
            "Select All": "Seleccionar todo",
            "Select Items": "Seleccionar elementos",
            "Select Items to Clean": "Selecciona elementos para limpiar",
            "Select Leftovers": "Seleccionar restos",
            "Select Orphaned/Flagged": "Seleccionar huérfanos/marcados",
            "Select Risky Only": "Seleccionar solo riesgosos",
            "Select Safe": "Seleccionar seguros",
            "Select all": "Seleccionar todo",
            "Select apps to quit": "Selecciona apps para cerrar",
            "Select caches first": "Selecciona cachés primero",
            "Select items first": "Selecciona elementos primero",
            "Select items to remove": "Selecciona elementos para eliminar",
            "Select push sites first": "Selecciona sitios push primero",
            "Select snapshots to thin": "Selecciona instantáneas para reducir",
            "Settings": "Ajustes",
            "Settings & Exclusions (⌘,)": "Ajustes y Exclusiones (⌘,)",
            "Sharpest Best Shot stays protected": "La toma más nítida queda protegida",
            "Show Wi-Fi name": "Mostrar nombre Wi-Fi",
            "Show in Finder": "Mostrar en Finder",
            "Show or hide the sidebar (⌃⌘S)": "Mostrar u ocultar barra lateral (⌃⌘S)",
            "Shrink oversized images (ImageIO) and high-bitrate videos (hardware HEVC) 100% on-device. Every untouched original is moved to macOS Trash first and logged in Cleanup History.": "Comprime imágenes pesadas (ImageIO) y vídeos de alto bitrate (HEVC por hardware) 100% en tu Mac. Cada original intacto pasa primero a la Papelera y queda registrado en el Historial.",
            "Similar Photos": "Fotos Similares",
            "Size bars at a glance": "Barras de tamaño de un vistazo",
            "Smaller items": "Elementos menores",
            "Smart Care": "Cuidado Inteligente",
            "Smart Care is running…": "Cuidado Inteligente en curso…",
            "Snapshots & VMs": "Instantáneas y VMs",
            "Sound effects on/off": "Activar/desactivar efectos de sonido",
            "Space Lens": "Mapa de Disco",
            "Sparse Linux & VM disk images (such as Docker.raw, OrbStack, UTM, or Parallels) grow inside ~/Library/Containers and appear as System Data.": "Las imágenes de disco de Linux y VMs (Docker.raw, OrbStack, UTM o Parallels) crecen dentro de ~/Library/Containers y cuentan como Datos del Sistema.",
            "Speed Test": "Test de velocidad",
            "Squeeze": "Comprimir",
            "Stale metadata": "Metadatos obsoletos",
            "Start Over": "Empezar de nuevo",
            "Start over — back to the Space Lens start page": "Empezar de nuevo — volver al inicio de Mapa de Disco",
            "Startup Items": "Elementos de Inicio",
            "Stop": "Detener",
            "Storage map ready to explore": "Mapa de almacenamiento listo para explorar",
            "Strip GPS coordinates, camera serials and PDF author tags locally, or clean utm_* & fbclid trackers from copied links.": "Elimina coordenadas GPS, números de serie de cámara y autor en PDF localmente, o limpia utm_* y fbclid de tus enlaces.",
            "Strip utm_*, fbclid, gclid & tracking tags from clipboard URL": "Eliminar utm_*, fbclid, gclid y etiquetas de rastreo del enlace copiado",
            "Strips hidden tracking parameters (utm_*, fbclid, gclid, igshid, si, mc_eid, mkt_tok, ref_) locally before you share links.": "Elimina parámetros de rastreo ocultos (utm_*, fbclid, gclid, igshid, si, mc_eid, mkt_tok, ref_) localmente antes de compartir enlaces.",
            "Suspicious": "Sospechoso",
            "Suspicious path": "Ruta sospechosa",
            "Sweep large & old downloads, exact duplicates, stale developer build folders (node_modules, target, .venv), and similar photos.": "Limpia descargas grandes y antiguas, duplicados exactos, carpetas de compilación inactivas (node_modules, target, .venv) y fotos similares.",
            "Sweeping for junk…": "Buscando archivos basura…",
            "Switch to a non-video wallpaper in System Settings → Wallpaper if you need this SSD space back permanently.": "Cambia a un fondo estático en Ajustes del Sistema → Fondo de pantalla para recuperar este espacio SSD.",
            "Sync cache": "Caché de sincronización",
            "Sync caches": "Cachés de sincronización",
            "System": "Sistema",
            "System Data": "Datos del Sistema",
            "System Data & Backups": "Datos del Sistema y Copias Locales",
            "System Default": "Predeterminado del sistema",
            "System Junk": "Basura del Sistema",
            "System LaunchAgent": "LaunchAgent del sistema",
            "System LaunchDaemon": "LaunchDaemon del sistema",
            "System caches & Trash bins": "Cachés del sistema y Papeleras",
            "Temporary application cache; macOS and apps regenerate needed cache files automatically.": "Caché temporal de aplicación; macOS y las apps regeneran los archivos necesarios automáticamente.",
            "Temporary thumbnails, web caches, and diagnostic logs stored in ~/Library/Caches and ~/Library/Logs. macOS counts all of ~/Library inside System Data.": "Miniaturas temporales, cachés web y registros guardados en ~/Library/Caches y ~/Library/Logs. macOS contabiliza todo ~/Library dentro de Datos del Sistema.",
            "Test Again": "Probar de nuevo",
            "Testing…": "Probando…",
            "The app and its traces are gone.": "La aplicación y sus rastros se han eliminado.",
            "Thin older snapshots safely in Performance → Snapshots & VMs.": "Reduce instantáneas antiguas con seguridad en Rendimiento → Instantáneas y VMs.",
            "Tick apps to uninstall several at once · expand one to review its related files": "Marca apps para desinstalar varias a la vez · despliega una para revisar sus archivos",
            "Tools": "Herramientas",
            "Transcodes high-bitrate video on-device to hardware HEVC and moves the original to macOS Trash first.": "Transcodifica vídeo de alto bitrate a HEVC por hardware en tu Mac y mueve el original a la Papelera primero.",
            "Translations for languages you don't use.": "Traducciones de idiomas que no utilizas.",
            "Trash Bins": "Papeleras",
            "Try Again": "Reintentar",
            "Uncommitted edits": "Cambios sin confirmar",
            "Uncommitted git edits": "Cambios Git sin confirmar",
            "Uninstall": "Desinstalar",
            "Uninstall Selected": "Desinstalar seleccionadas",
            "Uninstall apps cleanly together with hidden ~/Library preferences, caches, and containers.": "Desinstala aplicaciones por completo junto con sus preferencias, cachés y contenedores ocultos en ~/Library.",
            "Uninstall apps or drop any .app to inspect leftovers": "Desinstala apps o suelta cualquier .app para ver sus restos",
            "Unsigned": "Sin firma",
            "Unused apps": "Apps sin usar",
            "Updates (Opt-In)": "Actualizaciones (Opcional)",
            "Upgrade Cask": "Actualizar Cask",
            "Uptime": "Tiempo activo",
            "Use Applications → Leftovers and AI Tools to remove orphaned data safely.": "Usa Aplicaciones → Restos y Herramientas IA para eliminar datos huérfanos con seguridad.",
            "User LaunchAgent": "LaunchAgent de usuario",
            "VM & Sandboxes": "VM y Sandboxes",
            "Versioned Electron V8 snapshots & downloaded extension packages": "Instantáneas Electron V8 y paquetes de extensiones descargados",
            "Videos, archives, and photos received in Messages or opened in Mail are cached inside ~/Library.": "Los vídeos, archivos y fotos recibidos en Mensajes o abiertos en Mail se guardan en caché dentro de ~/Library.",
            "Web Push Alerts": "Alertas Web Push",
            "Web push alerts, privacy traces, extensions & EXIF/link scrubber": "Alertas Web Push, persistencia, rastros, extensiones y limpiador EXIF/URL",
            "Websites permitted to send desktop notifications across Safari, Chrome, Brave, Edge, Arc and Firefox.": "Sitios autorizados para enviar notificaciones en Safari, Chrome, Brave, Edge, Arc y Firefox.",
            "Weekly": "Semanal",
            "What Changed Since Last Scan": "Qué Cambió Desde el Último Análisis",
            "Why safe: SHA-256 content-verified copies — one original copy is always preserved.": "Por qué es seguro: copias verificadas por hash SHA-256 — siempre se conserva una copia original.",
            "Wi-Fi": "Wi-Fi",
            "Wipe Clipboard": "Vaciar portapapeles",
            "Working…": "Procesando…",
            "Xcode, Simulators & Device Symbols": "Xcode, Simuladores y Símbolos de Dispositivos",
            "Xcode, SwiftPM, npm, pnpm, Cargo, Gradle & uv": "Xcode, SwiftPM, npm, pnpm, Cargo, Gradle y uv",
            "Your Mac has breathing room again.": "Tu Mac vuelve a tener espacio libre.",
            "Your browsers run without add-ons.": "Tus navegadores funcionan sin complementos.",
            "Your heaviest apps": "Tus aplicaciones más pesadas",
            "Your space map has been updated.": "Tu mapa de espacio se ha actualizado.",
            "all categories": "todas las categorías",
            "allowed to send browser desktop push alerts": "autorizados para enviar alertas push de escritorio",
            "app starts with your Mac": "app arranca con tu Mac",
            "apps not opened in over 2 months": "apps sin abrir en más de 2 meses",
            "apps start with your Mac": "apps arrancan con tu Mac",
            "apps you can manage": "aplicaciones gestionables",
            "apps, largest first": "apps, de mayor a menor tamaño",
            "click to go back": "clic para volver",
            "estimated savings from on-device ImageIO & hardware HEVC compression": "ahorro estimado mediante compresión local ImageIO y HEVC por hardware",
            "extensions installed across your browsers · click to remove": "extensiones instaladas en tus navegadores · marca para eliminar",
            "found": "encontrados",
            "hover a slice": "pasa el cursor por un sector",
            "iCloud Drive Sync Metadata Bloat": "Base de Datos de Sincronización de iCloud Drive Inflada",
            "iCloud Drive, Dropbox, Google Drive & OneDrive caches": "Cachés locales de iCloud Drive, Dropbox, Google Drive y OneDrive",
            "iCloud Drive, Dropbox, Google Drive and OneDrive aren't set up on this Mac.": "iCloud Drive, Dropbox, Google Drive y OneDrive no están configurados en este Mac.",
            "iCloud's background sync daemon (bird) has accumulated an oversized local session database.": "El demonio de sincronización de iCloud (bird) ha acumulado una base de datos de sesión demasiado grande.",
            "in AI tools & agents": "en herramientas y agentes de IA",
            "in Macintosh HD": "en Macintosh HD",
            "in files over 100 MB": "en archivos de más de 100 MB",
            "in files untouched for 365+ days": "en archivos sin abrir durante más de 365 días",
            "in installer files (Downloads and Desktop)": "en archivos instaladores (Descargas y Escritorio)",
            "in leftovers from uninstalled apps": "en restos de aplicaciones desinstaladas",
            "in rebuildable node_modules, target, .venv, .next & Pods folders": "en carpetas regenerables node_modules, target, .venv, .next y Pods",
            "in visually similar burst & near-duplicate photos (64-bit dHash)": "en ráfagas y fotos visualmente similares (dHash de 64 bits)",
            "in your home folder": "en tu carpeta personal",
            "kept": "conservado",
            "macOS downloads 4K live wallpaper videos into /Library/Application Support/com.apple.idleassetsd/Customer and counts them as System Data.": "macOS descarga vídeos 4K de fondos animados en /Library/Application Support/com.apple.idleassetsd/Customer y los cuenta como Datos del Sistema.",
            "macOS groups caches, developer runtimes, VM disks, iOS backups, and APFS snapshots into one grey bar. Here is what is inside yours.": "macOS agrupa cachés, entornos de desarrollo, discos VM, copias de iOS e instantáneas APFS en una sola barra gris. Esto es lo que contiene la tuya.",
            "macOS idleassetsd has cached multiple gigabytes of 4K aerial screen-saver videos under System Data.": "El proceso idleassetsd de macOS ha almacenado varios gigabytes de vídeos aéreos 4K dentro de Datos del Sistema.",
            "macOS keeps hourly APFS point-in-time snapshots on your internal SSD even when your backup drive isn't plugged in, preventing deleted files from freeing disk blocks immediately.": "macOS conserva instantáneas APFS cada hora en tu SSD interno incluso sin disco externo conectado, reteniendo bloques de archivos borrados.",
            "macOS shares Wi-Fi names only with apps allowed to use Location": "macOS solo comparte el nombre Wi-Fi con apps con permiso de Ubicación",
            "no sync caches need clearing": "ninguna caché de sincronización requiere limpieza",
            "of cloud files on this Mac": "de archivos cloud en este Mac",
            "of clutter found": "de archivos acumulados",
            "of junk found": "de basura encontrada",
            "offline rule-based audit across LaunchAgents, Daemons, browser policies & PAC proxies": "auditoría 100% sin conexión de LaunchAgents, Daemons, políticas de navegador y proxies PAC",
            "privacy trace found": "rastro de privacidad encontrado",
            "privacy traces found": "rastros de privacidad encontrados",
            "removable apps": "apps eliminables",
            "removed": "eliminado",
            "retrievable privacy traces on this Mac": "rastros de privacidad recuperables en este Mac",
            "running processes": "procesos en ejecución",
            "startup items": "elementos de inicio",
            "strip photo GPS/EXIF, PDF author history, and URL tracking tags 100% offline": "elimina GPS/EXIF de fotos, autoría de PDF y rastreadores de enlaces 100% sin conexión",
            "suspicious push alert site": "sitio sospechoso de alertas push",
            "suspicious push alert sites": "sitios sospechosos de alertas push",
            "updates found · check-only by default": "actualizaciones encontradas · solo comprobación por defecto",
            "wasted by exact duplicate copies": "ocupados por copias duplicadas exactas",
            "~/.grok/cache (preserves auth.json & config.toml)": "~/.grok/cache (conserva auth.json y config.toml)"
        ],
        .de: [
            "action.clean": "Bereinigen",
            "action.review": "Prüfen",
            "action.scan": "Scannen",
            "action.startOver": "Neu starten",
            "badge.offlineByDefault": "STANDARDMÄSSIG OFFLINE · NETZWERK OPTIONAL",
            "nav.aiTools": "KI-Werkzeuge",
            "nav.applications": "Programme",
            "nav.assistant": "Assistent",
            "nav.cloudCleanup": "Cloud-Caches",
            "nav.myClutter": "Dateiballast",
            "nav.performance": "Leistung",
            "nav.protection": "Schutz",
            "nav.settings": "Einstellungen",
            "nav.smartCare": "Smart-Pflege",
            "nav.spaceLens": "Speicher-Linse",
            "settings.exclusions": "Ausnahmen",
            "settings.finderQuickActions": "Finder-Schnellaktionen aktivieren (Speicher-Linse & Deinstallieren)",
            "settings.general": "Allgemein",
            "settings.language": "Oberflächensprache",
            "settings.optInUpdater": "Optionale App-Update-Prüfung aktivieren (Netzwerk nur bei Klick auf Prüfen)",
            "settings.schedule": "Zeitplan & Warnungen",
            "top.history": "Verlauf",
            "top.systemData": "Systemdaten",
            "4K Aerial Wallpaper Video Cache Bloat": "4K-Hintergrundvideo-Cache-Aufblähung",
            "4K Aerial Wallpapers & Screen Savers": "4K-Luftaufnahmen-Hintergründe & Bildschirmschoner",
            "A background process appears to be crash-looping and writing gigabytes of crash dumps into DiagnosticReports.": "Ein Hintergrundprozess stürzt offenbar wiederholt ab und schreibt Gigabyte an Berichten nach DiagnosticReports.",
            "A downloaded macOS Software Update installer is sitting in /Library/Updates.": "Ein heruntergeladenes macOS-Softwareupdate liegt bereit in /Library/Updates.",
            "A restart may help": "Ein Neustart kann helfen",
            "AI Editors": "KI-Editoren",
            "Coding Agents": "Coding-Agenten",
            "AI Tools": "KI-Werkzeuge",
            "AI Tools & Worktrees": "KI-Werkzeuge & Worktrees",
            "Active": "Aktiv",
            "Active today": "Heute aktiv",
            "Add Developer Folder…": "Entwicklerordner hinzufügen…",
            "Add to Exclusions": "Zu Ausnahmen hinzufügen",
            "Add-ons can read the pages you visit. Remove the ones you don't recognise.": "Erweiterungen können besuchte Seiten mitlesen. Entferne unbekannte Add-ons.",
            "Add…": "Hinzufügen…",
            "Agent Git Worktrees": "Agenten-Git-Worktrees",
            "Agent Worktrees": "Agenten-Worktrees",
            "Agent git worktrees & VM sandboxes": "Agenten-Git-Worktrees & VM-Sandboxes",
            "Alert when free SSD space drops below threshold": "Warnen, wenn freier SSD-Speicher unter Schwellenwert fällt",
            "All": "Alle",
            "All AI Artifacts": "Alle KI-Artefakte",
            "All Categories": "Alle Kategorien",
            "All Junk": "Gesamter Datenmüll",
            "All Tools": "Alle Werkzeuge",
            "All apps": "Alle Programme",
            "All cleanup scanners run 100% offline. Headless CLI: ClearMyMac --cli --dry-run --json": "Alle Bereinigungs-Scanner arbeiten 100 % offline. Terminal-CLI: ClearMyMac --cli --dry-run --json",
            "All other ClearMyMac scanners remain 100% offline. Nothing is ever downloaded or installed automatically.": "Alle anderen ClearMyMac-Scanner bleiben zu 100 % offline. Es wird niemals automatisch heruntergeladen oder installiert.",
            "Allow Opt-In Network Update Checks (Appcast XML Feeds & Homebrew Casks)": "Optionale Netzwerk-Update-Prüfung erlauben (Appcast-XML-Feeds & Homebrew Casks)",
            "Allowed": "Erlaubt",
            "Almost done…": "Fast fertig…",
            "Already lean": "Bereits optimal",
            "App Databases & Sandboxed Containers": "App-Datenbanken & Sandbox-Container",
            "App Languages": "Programmsprachen",
            "App Updates (Opt-In)": "App-Updates (Optional)",
            "App data": "App-Daten",
            "App settings, offline databases, AI model weights, and leftover folders from uninstalled apps in ~/Library/Application Support & Containers.": "App-Einstellungen, Offline-Datenbanken, KI-Modelle und verwaiste Ordner deinstallierter Apps in ~/Library/Application Support & Containers.",
            "Apple system items stay protected — orphaned & unsigned third-party agents are highlighted.": "Apple-Systemobjekte bleiben geschützt — verwaiste & unsignierte Drittanbieter-Agenten sind markiert.",
            "Application Caches & Diagnostic Logs": "Programm-Caches & Diagnoseprotokolle",
            "Application Support": "Application Support",
            "Applications": "Programme",
            "Assistant": "Assistent",
            "Audit launch persistence, spot orphaned agents, free up RAM, and unmask APFS snapshots & VM disks.": "Prüfe Startobjekte, finde verwaiste Agenten, gib RAM frei und verwalte lokale APFS-Schnappschüsse & VM-Images.",
            "Automatic backup saved before revoking browser push permissions.": "Vor dem Entziehen von Push-Rechten wird automatisch ein Profil-Backup angelegt.",
            "Back to Map": "Zurück zur Karte",
            "Back to overview": "Zurück zur Übersicht",
            "Back to the start page": "Zurück zur Startseite",
            "Battery": "Batterie",
            "Best Shot · Kept": "Bester Treffer · Behalten",
            "Block rogue browser push alerts, wipe digital traces, and scrub hidden file & link trackers.": "Blockiere betrügerische Browser-Push-Warnungen, prüfe Persistenz offline, lösche Spuren und entferne EXIF-/PDF-Metadaten & Link-Tracker.",
            "Broken Preferences": "Defekte Einstellungen",
            "Browser & app leftovers": "Browser- & Programmreste",
            "Browser Extensions": "Browser-Erweiterungen",
            "Browser Policy": "Browser-Richtlinie",
            "Build caches, DerivedData and old simulators.": "Build-Caches, DerivedData und alte Simulatoren.",
            "CPU": "CPU",
            "Cache/Temp": "Cache/Temp",
            "Cached debug symbols and simulator caches; Xcode re-downloads them on demand when a device connects.": "Zwischengespeicherte Debug-Symbole & Simulator-Caches; Xcode lädt sie bei Bedarf erneut.",
            "Cached local preview & simulator bundles": "Zwischengespeicherte lokale Vorschau- & Simulator-Pakete",
            "Cached weights & datasets in ~/.cache/huggingface/hub (opt-in)": "Zwischengespeicherte Modelle & Datasets in ~/.cache/huggingface/hub (optional)",
            "Caches": "Caches",
            "Caches & Logs": "Caches & Protokolle",
            "Caches, Logs & Sandboxes": "Caches, Protokolle & Sandboxes",
            "Caches, logs and temp files apps rebuild on their own.": "Caches, Protokolle und temporäre Dateien, die Apps automatisch neu anlegen.",
            "Caches, logs, Trash & dev toolchains ready to scan": "Caches, Protokolle, Papierkorb & Dev-Tools bereit zum Scannen",
            "Cancel": "Abbrechen",
            "Charging…": "Lädt…",
            "Check Without Installing": "Prüfen ohne Installation",
            "Check-only by default via the app's official HTTPS release feed; nothing installs automatically.": "Standardmäßig reine Versionsprüfung über den offiziellen HTTPS-Feed der App; keine automatische Installation.",
            "Checking app usage…": "Programmnutzung wird geprüft…",
            "Checking cloud storage…": "Cloud-Speicher wird geprüft…",
            "Checking what slows you down…": "Leistungsbremsen werden geprüft…",
            "Checking…": "Prüfe…",
            "Choose Files…": "Dateien wählen…",
            "Claude Code, Codex, Gemini, Grok & agent worktrees": "Claude Code, Codex, Gemini, Grok & Agenten-Worktrees",
            "Claude, ChatGPT, Codex, Gemini & Grok caches": "Caches von Claude, ChatGPT, Codex, Gemini & Grok",
            "Clean": "Bereinigen",
            "Clean Copied Link": "Kopierten Link bereinigen",
            "Clean Logs in Smart Care and check Performance → Startup Items for orphaned LaunchAgents.": "Bereinige Protokolle in Smart-Pflege und prüfe Leistung → Startobjekte auf verwaiste LaunchAgents.",
            "Clean selected AI tool items?": "Ausgewählte KI-Elemente bereinigen?",
            "Clean — no embedded GPS/EXIF/author tags detected": "Sauber — keine eingebetteten GPS-/EXIF-/Autoren-Tags erkannt",
            "Cleaned caches, leftovers, and compressed originals move to Trash first and are logged in Cleanup History for 1-click restore.": "Bereinigte Caches, Programmreste und komprimierte Originale landen zuerst im Papierkorb und können im Verlauf mit 1 Klick wiederhergestellt werden.",
            "Cleaning selected AI artifacts…": "Ausgewählte KI-Artefakte werden bereinigt…",
            "Cleaning up…": "Bereinigung läuft…",
            "Cleanup History & Storage Trends": "Bereinigungsverlauf & Speichertrends",
            "Cleanup history, 1-click Trash restore & storage growth trends": "Bereinigungsverlauf, 1-Klick-Papierkorb-Wiederherstellung & Speichertrends",
            "Clear All": "Alle löschen",
            "Clear List": "Liste leeren",
            "Clear Selection": "Auswahl löschen",
            "Click Add… or right-click any item in a scan list to exclude it.": "Klicke auf Hinzufügen… oder rechtsklicke auf ein Scan-Ergebnis, um es auszuschließen.",
            "Click Refresh Local App List (Offline) or Check Without Installing": "Klicke auf Lokale Appliste aktualisieren (Offline) oder Prüfen ohne Installation",
            "Click a slice or a folder to go inside · click the centre to go back": "Auf Segment oder Ordner klicken zum Öffnen · Mitte klicken für Zurück",
            "Clipboard Tracking-Link Sanitizer": "Zwischenablage-Tracking-Link-Reiniger",
            "Clipboard URL Tracker Cleaner": "Zwischenablage-URL-Tracker-Reiniger",
            "Clipboard already clean": "Zwischenablage bereits sauber",
            "Clipboard cleared.": "Zwischenablage geleert.",
            "Clipboard runs 100% offline — nothing leaves your Mac.": "Die Zwischenablage arbeitet zu 100 % offline — nichts verlässt deinen Mac.",
            "Cloud Cleanup": "Cloud-Caches",
            "Compiled bundler output recreated on next build; source components and configs stay untouched.": "Kompilierte Build-Ausgabe wird beim nächsten Build neu erzeugt; Quellcode bleibt unberührt.",
            "Compiled target artifacts recreated by cargo build or mvn package; source code is untouched.": "Kompilierte Zielartefakte werden per cargo build oder mvn package neu erstellt; Quellcode bleibt erhalten.",
            "Complete app + ~/Library leftover removal": "Komplette App- & ~/Library-Reste-Entfernung",
            "Compresses image on-device via Apple ImageIO and moves the untouched original to macOS Trash first for 1-click restore.": "Komprimiert das Bild lokal über Apple ImageIO und legt das Original zur 1-Klick-Wiederherstellung in den Papierkorb.",
            "Configuration Profile": "Konfigurationsprofil",
            "Container & VM disk images are read-only insights so active volumes stay safe.": "Container- & VM-Images werden schreibgeschützt angezeigt, damit aktive Volumes sicher bleiben.",
            "Container & Virtual Machine Disk Images": "Container- & Virtuelle-Maschinen-Images",
            "Container & Virtual Machine Disks": "Container- & Virtuelle-Maschinen-Laufwerke",
            "Containers": "Container",
            "Cookies & Website Data": "Cookies & Website-Daten",
            "Copy Path": "Pfad kopieren",
            "Corrupt settings files and dead symlinks.": "Beschädigte Einstellungsdateien und tote Symlinks.",
            "Creative & Messaging Caches": "Kreativ- & Messenger-Caches",
            "Daily": "Täglich",
            "Delete Local Snapshots": "Lokale Schnappschüsse löschen",
            "Dependency tree recreated anytime via npm, pnpm, yarn, or bun install; package.json & lockfiles stay untouched.": "Abhängigkeiten jederzeit per npm, pnpm, yarn oder bun install neu installierbar; package.json & Lockfiles bleiben erhalten.",
            "DerivedData, iOS/watchOS simulator runtimes, and device debug symbols in ~/Library/Developer — often the #1 hidden culprit behind 50–200 GB System Data on developer Macs.": "DerivedData, iOS-/watchOS-Simulatoren und Debug-Symbole in ~/Library/Developer — oft Ursache Nr. 1 für 50–200 GB Systemdaten auf Entwickler-Macs.",
            "Deselect All": "Auswahl aufheben",
            "Deselect Shown": "Angezeigte abwählen",
            "Deselect all": "Auswahl aufheben",
            "Desktop Codex app cache & update bundles": "Desktop-Codex-App-Cache & Update-Pakete",
            "Detect ~/Library leftovers when an app is moved to Trash": "~/Library-Reste erkennen, sobald ein Programm in den Papierkorb gelegt wird",
            "Dev Build Folders": "Dev-Build-Ordner",
            "Dev project purge (node_modules, target, .venv)": "Entwickler-Build-Ordner (node_modules, target, .venv)",
            "Development Junk": "Entwickler-Caches",
            "Diagnostic and crash log history; apps create fresh log files automatically when needed.": "Diagnose- und Absturzprotokolle; Programme legen bei Bedarf automatisch neue Logdateien an.",
            "Diagnostic logs & crash reports": "Diagnoseprotokolle & Absturzberichte",
            "Digging through your files…": "Dateien werden durchsucht…",
            "Disk": "Festplatte",
            "Do NOT delete session/db manually while syncing — let iCloud finish syncing or toggle Optimize Mac Storage in System Settings → Apple Account → iCloud.": "Lösche session/db NICHT manuell während der Synchronisierung — warte den Abschluss ab oder prüfe „Mac-Speicher optimieren“ in den iCloud-Einstellungen.",
            "Done": "Fertig",
            "Downloaded HuggingFace, Ollama & LM Studio model weights.": "Heruntergeladene Modellgewichte von HuggingFace, Ollama & LM Studio.",
            "Downloaded package archive cache; package managers fetch needed versions again automatically.": "Zwischengespeicherte Paketarchive; Paketmanager laden benötigte Versionen bei Bedarf neu.",
            "Downloads History": "Download-Verlauf",
            "Drag & drop any .app onto this window to inspect instantly": "Ziehe eine beliebige .app zum sofortigen Prüfen in dieses Fenster",
            "Drop Application to Inspect & Uninstall": "Programm zum Prüfen & Deinstallieren hier ablegen",
            "Drop JPEG, PNG, HEIC, TIFF, WebP, or PDF files to strip GPS coordinates, camera serials, device maker notes, and PDF author/creator history.": "Ziehe JPEG-, PNG-, HEIC-, TIFF-, WebP- oder PDF-Dateien hierher, um GPS-Daten, Kameraseriennummern und PDF-Autoren zu entfernen.",
            "Drop photos or PDFs here, or click Choose Files…": "Fotos oder PDFs hier ablegen oder Dateien wählen… klicken",
            "Duplicates": "Duplikate",
            "EXIF / PDF metadata & tracking-link scrubber": "EXIF-/PDF-Metadaten- & Tracking-Link-Bereiniger",
            "Enable Finder Quick Actions (Space Lens & Uninstall)": "Finder-Schnellaktionen aktivieren (Speicher-Linse & Deinstallieren)",
            "Enable Opt-In App Update Checker (uses network only on Check)": "Optionale App-Update-Prüfung aktivieren (Netzwerk nur bei Klick auf Prüfen)",
            "Estimating…": "Berechne…",
            "Ethernet": "Ethernet",
            "Every Smart Care, AI Tools, Clutter, or CLI cleanup session appears here with paths, safety reasons, and 1-click Trash restore.": "Jede Bereinigung aus Smart-Pflege, KI-Werkzeugen, Dateiballast oder CLI erscheint hier samt Pfaden, Begründung und 1-Klick-Wiederherstellung.",
            "Every app is in use": "Jedes Programm wird genutzt",
            "Every file is one of a kind.": "Jede Datei ist einzigartig.",
            "Everything goes to the Trash, so you can still restore it.": "Alles landet im Papierkorb und kann wiederhergestellt werden.",
            "Everything was touched this year.": "Alle Dateien wurden dieses Jahr genutzt.",
            "Exact SHA-256 duplicates & large downloads": "Exakte SHA-256-Duplikate & große Downloads",
            "Excellent": "Ausgezeichnet",
            "Exclude": "Ausschließen",
            "Excluded Paths & Applications": "Ausgeschlossene Pfade & Programme",
            "Exclusions": "Ausnahmen",
            "Explain System Data": "Systemdaten erklären",
            "Export Log (.txt)": "Protokoll exportieren (.txt)",
            "Fair": "Mittel",
            "Files already sitting in your Trash.": "Dateien, die bereits im Papierkorb liegen.",
            "Files are deleted permanently. This cannot be undone.": "Dateien werden endgültig gelöscht. Dies kann nicht rückgängig gemacht werden.",
            "Files outside the app bundle (matched by bundle id + name)": "Dateien außerhalb des App-Pakets (per Bundle-ID & Name erkannt)",
            "Files you previously moved to the Trash bin.": "Dateien, die du zuvor bereits in den Papierkorb gelegt hast.",
            "Filter AI artifacts…": "KI-Artefakte filtern…",
            "Filter apps…": "Programme filtern…",
            "Filter items…": "Elemente filtern…",
            "Filter leftovers…": "Reste filtern…",
            "Finder Integration, Sentinel & Interface": "Finder-Integration, Papierkorb-Wächter & Oberfläche",
            "Folder-by-folder map": "Ordner-für-Ordner-Karte",
            "Forgotten .dmg & .pkg installers": "Vergessene .dmg- & .pkg-Installationsdateien",
            "Free Up": "Freigeben",
            "Freeing cloud cache…": "Cloud-Cache wird geleert…",
            "Freeing…": "Wird freigegeben…",
            "Full device backups created by Finder live in ~/Library/Application Support/MobileSync/Backup under System Data.": "Vollständige Finder-Gerätebackups liegen unter ~/Library/Application Support/MobileSync/Backup in den Systemdaten.",
            "General": "Allgemein",
            "Good": "Gut",
            "Grant Full Disk Access to also audit Safari notification permissions.": "Gewähre Festplattenvollzugriff, um auch Safari-Mitteilungsrechte zu prüfen.",
            "Group Containers": "Gruppen-Container",
            "Headless Cowork VM image; recreated on demand if Cowork runs": "Headless-Cowork-VM-Image; wird bei Bedarf automatisch neu erstellt",
            "Heaviest apps": "Größte Programme",
            "Heaviest right now": "Aktuell am speicherintensivsten",
            "Heavy Consumers": "Speicherfresser",
            "Heavy apps & memory hogs": "Speicherintensive Programme & Prozesse",
            "High Risk": "Hohes Risiko",
            "History": "Verlauf",
            "Home": "Benutzer",
            "Home Folder": "Benutzerordner",
            "Homebrew Cask": "Homebrew Cask",
            "In Downloads, Documents, Desktop and your media folders · nothing is selected until you choose": "In Downloads, Dokumente, Schreibtisch & Medienordnern · sichere Vorauswahl unter deiner Kontrolle",
            "Include": "Einbeziehen",
            "Include Apple Photos Library": "Apple-Fotos-Mediathek einbeziehen",
            "Info": "Info",
            "Inspect Leftovers": "Reste prüfen",
            "Installers": "Installer",
            "Installs a lightweight user LaunchAgent that runs Smart Care in preview-only mode (--dry-run) and posts a local macOS summary notification. It never deletes files automatically.": "Installiert einen leichtgewichtigen Benutzer-LaunchAgent, der Smart-Pflege im reinen Vorschaumodus (--dry-run) ausführt und eine lokale Mitteilung sendet. Es wird niemals automatisch gelöscht.",
            "Interactive visual map of folders filling your drive": "Interaktive visuelle Karte der Ordner auf deinem Laufwerk",
            "Interface Language": "Oberflächensprache",
            "Isolated Python virtual environment recreated from pyproject.toml or requirements.txt.": "Isolierte Python-Umgebung, jederzeit aus pyproject.toml oder requirements.txt neu erstellbar.",
            "Items already in the Trash are deleted permanently.": "Elemente, die bereits im Papierkorb liegen, werden endgültig gelöscht.",
            "Empty the Trash when you are ready to get this space back.": "Leere den Papierkorb, sobald du diesen Speicherplatz zurückhaben möchtest.",
            "Items are deleted permanently. This cannot be undone.": "Elemente werden endgültig gelöscht. Dies kann nicht rückgängig gemacht werden.",
            "Items are moved to the Trash & logged in History so you can restore them in 1 click.": "Elemente landen im Papierkorb & werden im Verlauf protokolliert (1-Klick-Wiederherstellung).",
            "Items are moved to the Trash so you can restore them if needed.": "Elemente werden in den Papierkorb gelegt, sodass du sie bei Bedarf wiederherstellen kannst.",
            "Items are moved to the Trash — you can still restore them.": "Elemente werden in den Papierkorb gelegt — du kannst sie jederzeit wiederherstellen.",
            "Items inside these folders or app bundles are hidden from cleanup scans.": "Objekte in diesen Ordnern oder App-Paketen werden bei Scans übersprungen.",
            "Keep cloud storage light on disk without touching what's synced.": "Halte lokalen Cloud-Speicher schlank, ohne synchronisierte Dateien anzutasten.",
            "Kept protected from automated deletion; prune unused images inside Docker/OrbStack.": "Vor automatischem Löschen geschützt; ungenutzte Images direkt in Docker/OrbStack bereinigen.",
            "Large": "Groß",
            "Large Files": "Große Dateien",
            "Large, old, and duplicate files in your home folders": "Große, alte & doppelte Dateien sowie Build-Ordner in deinen Ordnern",
            "Launch Agent": "Launch-Agent",
            "Launch Agents": "Launch-Agenten",
            "User Data & Settings": "Benutzerdaten & Einstellungen",
            "Selected": "Ausgewählt",
            "Not selected": "Nicht ausgewählt",
            "Select": "Auswählen",
            "Deselect": "Auswahl aufheben",
            "Folders": "Ordner",
            "Enclosing Folder": "Übergeordneter Ordner",
            "Space Lens map": "Space-Lens-Karte",
            "The list beside the map has one row per item.": "Die Liste neben der Karte hat eine Zeile pro Objekt.",
            "Launch Daemon": "Launch-Daemon",
            "Launch Daemons": "Launch-Daemons",
            "Leftovers": "Programmreste",
            "Local APFS snapshots & virtual disks": "Lokale APFS-Schnappschüsse & virtuelle Laufwerke",
            "Local LLMs": "Lokale LLMs",
            "Local Model Weights": "Lokale Modellgewichte",
            "Local Scrubber": "Lokaler Bereiniger",
            "Local Time Machine APFS snapshots and virtual machine disk images hidden inside System Data.": "Lokale Time-Machine-APFS-Schnappschüsse und virtuelle Festplatten innerhalb der Systemdaten.",
            "Attachments you opened from Mail. One you edited afterwards may be saved only here, so look before you remove it.": "Anhänge, die du aus Mail geöffnet hast. Ein danach bearbeiteter Anhang ist vielleicht nur hier gespeichert, also vor dem Entfernen ansehen.",
            "Local iOS backups, Mail downloads and Messages attachments.": "Lokale iOS-Backups, Mail-Downloads und Nachrichten-Anhänge.",
            "Local iPhone & iPad Backups": "Lokale iPhone- & iPad-Backups",
            "Local images generated during Codex sessions": "Während Codex-Sitzungen lokal generierte Bilder",
            "Local prompt transcripts, auto-memories & generated media.": "Lokale Gesprächsverläufe, Auto-Erinnerungen & generierte Medien.",
            "Login Item": "Anmeldeobjekt",
            "Login items & orphaned launch agents": "Anmeldeobjekte & verwaiste Launch-Agenten",
            "Login items, orphaned agents, active RAM hogs & APFS snapshots": "Anmeldeobjekte, verwaiste Agenten, RAM-Verbraucher & APFS-Snapshots",
            "Logins, API keys, settings.json, config.toml and CLAUDE.md/AGENTS.md rules are never touched.": "Logins, API-Schlüssel, settings.json, config.toml und CLAUDE.md/AGENTS.md-Regeln bleiben stets unangetastet.",
            "Logs": "Protokolle",
            "Looking for installers…": "Suche nach Installationsdateien…",
            "Looking for traces…": "Suche nach Datenspuren…",
            "Low-storage threshold:": "Speicher-Warnschwelle:",
            "Mac Health:": "Mac-Zustand:",
            "Macintosh HD": "Macintosh HD",
            "Look through both before you remove anything: an attachment you opened and edited may be saved only here.": "Sieh beide durch, bevor du etwas entfernst: Ein geöffneter und bearbeiteter Anhang ist vielleicht nur hier gespeichert.",
            "Malformed or broken settings file; moving it to Trash lets the app write clean defaults.": "Beschädigte Einstellungsdatei; nach Verschieben in den Papierkorb legt die App saubere Standardwerte an.",
            "Manage All Apps": "Alle Programme verwalten",
            "Managed by macOS": "Von macOS verwaltet",
            "Managed by macOS idleassetsd; switch to a static wallpaper if disk space is tight.": "Von macOS idleassetsd verwaltet; wechsle bei knappem Speicher zu einem statischen Hintergrundbild.",
            "Managed by your local Homebrew Caskroom; preview updates first or upgrade on demand.": "Verwaltet über dein lokales Homebrew Caskroom; Updates erst prüfen oder gezielt aktualisieren.",
            "Map": "Karte",
            "Map My Space": "Speicher kartieren",
            "Mapping your space…": "Speicherplatz wird kartiert…",
            "Measuring ~/Library & known macOS storage bug paths…": "~/Library und bekannte macOS-Speicherfehler-Pfade werden vermessen…",
            "Measuring…": "Messung läuft…",
            "Media Squeezer": "Medien-Kompressor",
            "Memories & Transcripts": "Erinnerungen & Transkripte",
            "Memories, Sessions & Media": "Erinnerungen, Sitzungen & Medien",
            "Memory": "Speicher",
            "Messages & Mail Downloaded Attachments": "Geladene Anhänge aus Nachrichten & Mail",
            "Metadata & Link Scrubber": "Metadaten- & Link-Bereiniger",
            "Metadata & Links": "Metadaten & Links",
            "Move items to macOS Trash by default (recommended)": "Elemente standardmäßig in den macOS-Papierkorb legen (empfohlen)",
            "Move to Trash (safe removal)": "In den Papierkorb legen (sicher)",
            "Move to Trash (safer)": "In den Papierkorb legen (sicherer)",
            "Moved safely to macOS Trash first so you can restore it anytime.": "Wird zuerst sicher in den macOS-Papierkorb gelegt und kann jederzeit wiederhergestellt werden.",
            "My Clutter": "Dateiballast",
            "Needs care": "Pflege empfohlen",
            "Network": "Netzwerk",
            "Network Proxy": "Netzwerk-Proxy",
            "No .dmg or .pkg files in Downloads or on the Desktop.": "Keine .dmg- oder .pkg-Dateien in Downloads oder auf dem Schreibtisch.",
            "No AI artifacts match this filter": "Keine passenden KI-Artefakte gefunden",
            "No Docker, OrbStack, UTM, or Parallels virtual disk images detected.": "Keine virtuellen Laufwerke von Docker, OrbStack, UTM oder Parallels erkannt.",
            "No browser extensions found": "Keine Browser-Erweiterungen gefunden",
            "No build folders": "Keine Build-Ordner",
            "No cleanup sessions recorded yet": "Noch keine Bereinigungen aufgezeichnet",
            "No cloud storage found": "Kein Cloud-Speicher gefunden",
            "No cloud storage providers found": "Keine Cloud-Anbieter auf diesem Mac gefunden",
            "No duplicates": "Keine Duplikate",
            "No exact duplicates found — files are hashed by content": "Keine exakten Duplikate gefunden (Inhaltsprüfung per SHA-256)",
            "No exclusions configured": "Keine Ausnahmen festgelegt",
            "No extensions": "Keine Erweiterungen",
            "No files of 100 MB or more here": "Keine Dateien ab 100 MB vorhanden",
            "No files untouched in over a year": "Keine Dateien seit über einem Jahr unberührt",
            "No installer files": "Keine Installationsdateien",
            "No installer files in Downloads or on the Desktop": "Keine Installationsdateien in Downloads oder auf dem Schreibtisch",
            "No large files": "Keine großen Dateien",
            "No large files over 100 MB": "Keine großen Dateien über 100 MB",
            "No leftovers": "Keine Programmreste",
            "No leftovers — every app's files are accounted for": "Keine Reste — alle Dateien gehören zu installierten Programmen",
            "No local APFS snapshots are currently holding space.": "Aktuell belegen keine lokalen APFS-Schnappschüsse Speicherplatz.",
            "No local Time Machine snapshots currently mounted on /.": "Derzeit sind keine lokalen Time-Machine-Schnappschüsse auf / eingehängt.",
            "No local snapshots": "Keine lokalen Schnappschüsse",
            "No local sync caches worth clearing": "Keine lokalen Sync-Caches zum Bereinigen vorhanden",
            "No near-duplicate photo bursts found.": "Keine ähnlichen Foto-Serien gefunden.",
            "No node_modules, target, .venv, .next, or Pods folders found — click Add Developer Folder… to scan custom paths.": "Keine Ordner wie node_modules, target, .venv, .next oder Pods gefunden — klicke auf Entwicklerordner hinzufügen… für eigene Pfade.",
            "No node_modules, target, or .venv found.": "Keine node_modules-, target- oder .venv-Ordner gefunden.",
            "No old files": "Keine alten Dateien",
            "No oversized unoptimized images or high-bitrate videos found in ~/Pictures, ~/Movies, Desktop, or Downloads": "Keine übergroßen Bilder oder Videos mit hoher Bitrate in ~/Pictures, ~/Movies, Schreibtisch oder Downloads gefunden",
            "No privacy traces left": "Keine Datenspuren vorhanden",
            "No related files outside the bundle — removing the app covers everything.": "Keine zugehörigen Dateien außerhalb des Pakets — das Entfernen der App genügt.",
            "No removable applications found": "Keine entfernbaren Programme gefunden",
            "No running processes measured": "Keine laufenden Prozesse gemessen",
            "No similar photos": "Keine ähnlichen Fotos",
            "No startup items found": "Keine Startobjekte gefunden",
            "No suspicious persistence plists, proxy hijacks, or policy overrides found": "Keine verdächtigen Persistenz-Plists, Proxy-Umleitungen oder erzwungenen Richtlinien gefunden",
            "No sync cache worth clearing": "Kein nennenswerter Sync-Cache",
            "No traces left": "Keine Spuren vorhanden",
            "No tracking query parameters detected.": "Keine Tracking-Parameter in der URL erkannt.",
            "No visually similar photo bursts found in ~/Pictures, Desktop, or Downloads": "Keine optisch ähnlichen Fotos in ~/Pictures, Schreibtisch oder Downloads gefunden",
            "No web push sites": "Keine Web-Push-Websites",
            "No websites are allowed to push desktop alerts": "Keine Websites dürfen Desktop-Mitteilungen senden",
            "No websites are permitted to send desktop push alerts.": "Keine Website darf Desktop-Push-Mitteilungen senden.",
            "None": "Keine",
            "Nothing has sat unopened for two months.": "Kein Programm blieb länger als zwei Monate ungeöffnet.",
            "Nothing inside this folder was mapped.": "In diesem Ordner wurde nichts kartiert.",
            "Nothing lingering in this category": "Keine Rückstände in dieser Kategorie",
            "Nothing over 100 MB.": "Nichts über 100 MB.",
            "Nothing to clean — your Mac is already spotless.": "Nichts zu bereinigen — dein Mac ist bereits makellos.",
            "Nothing to wipe.": "Nichts zu löschen.",
            "OFFLINE BY DEFAULT · OPT-IN NETWORK": "STANDARDMÄSSIG OFFLINE · NETZWERK OPTIONAL",
            "Off": "Aus",
            "Official Appcast": "Offizieller Appcast",
            "Official Gemini desktop app cache": "Cache der offiziellen Gemini-Desktop-App",
            "Offline": "Offline",
            "Old Files": "Alte Dateien",
            "Old packaged .xcarchive build bundles; remove once distributed or backed up.": "Alte .xcarchive-Build-Pakete; nach Verteilung oder Backup sicher entfernbar.",
            "On power adapter": "Am Netzteil",
            "One scan that sweeps away system junk, developer toolchain caches, logs, and Trash bins.": "Ein einziger Scan für Systemmüll, Entwickler-Caches, Protokolle und Papierkörbe.",
            "One-click removal": "Ein-Klick-Entfernung",
            "Only Apple starts up": "Nur Apple-Dienste starten mit",
            "Only projects untouched for 30+ days and clean in Git are pre-selected by default.": "Standardmäßig sind nur Projekte vorausgewählt, die seit 30+ Tagen unberührt und in Git sauber sind.",
            "Open ClearMyMac": "ClearMyMac öffnen",
            "Open Photo & PDF Metadata Scrubber": "Foto- & PDF-Metadaten-Bereiniger öffnen",
            "Open Scrubber": "Bereiniger öffnen",
            "Open System Settings → General → Software Update and install the pending update — macOS purges the installer automatically afterward.": "Öffne Systemeinstellungen → Allgemein → Softwareupdate und installiere das Update — macOS löscht das Paket danach automatisch.",
            "Opt-In Non-App-Store Update Checker": "Optionale Update-Prüfung (Nicht-App-Store-Programme)",
            "Opt-in": "Optional",
            "Opt-in check-only mode · zero background network activity when closed": "Optionaler Nur-Prüfmodus · keinerlei Hintergrund-Netzwerkaktivität",
            "Opt-in local Messages media archive; kept unselected by default to protect chat photos.": "Optionales lokales Nachrichten-Medienarchiv; zum Schutz von Chat-Fotos standardmäßig abgewählt.",
            "Opt-in local iOS/iPadOS backup; kept unselected by default so you only remove old device backups.": "Optionales lokales iOS-/iPadOS-Backup; standardmäßig abgewählt zum Schutz aktueller Sicherungen.",
            "Opt-in memories, transcripts & local models": "Optionale Erinnerungen, Transkripte & lokale Modelle",
            "Opt-in update checker for non-App-Store apps (offline by default)": "Optionale Update-Prüfung für Nicht-App-Store-Apps (standardmäßig offline)",
            "Orphan leftovers from previously deleted apps": "Verwaiste Reste bereits gelöschter Programme",
            "Orphaned — binary missing": "Verwaist — Programmdatei fehlt",
            "Other": "Sonstige",
            "PDF Author & Producer Scrubber": "PDF-Autor- & Metadaten-Bereiniger",
            "Parallel git checkouts from Claude Code, Codex & Cursor.": "Parallele Git-Checkouts von Claude Code, Codex & Cursor.",
            "Paste or inspect a URL with tracking parameters…": "URL mit Tracking-Parametern einfügen oder prüfen…",
            "Pending macOS Update Package Staged on Disk": "Bereitgestelltes macOS-Update-Paket auf dem Laufwerk",
            "Perceptual similar & burst photos": "Ähnliche Fotos & Serienaufnahmen (dHash)",
            "Performance": "Leistung",
            "Persistence Audit": "Persistenz-Prüfung",
            "Photo & PDF Metadata Scrubber": "Foto- & PDF-Metadaten-Bereiniger",
            "Photo EXIF & GPS Stripper": "Foto-EXIF- & GPS-Entferner",
            "Pixel resolution & color profiles stay intact.": "Pixelauflösung und Farbprofile bleiben vollständig erhalten.",
            "Plain-Language \"System Data\" Explainer": "Verständliche „Systemdaten“-Erklärung",
            "Plain-language breakdown of macOS System Data & known storage bugs": "Verständliche Aufschlüsselung der macOS-Systemdaten & bekannter Speicherfehler",
            "Play macOS sound effects on scan & cleanup completion": "macOS-Soundeffekte nach Scan & Bereinigung abspielen",
            "Power": "Stromversorgung",
            "Power adapter": "Netzteilbetrieb",
            "Preferences": "Einstellungen",
            "Preparing AI tools scan…": "KI-Scan wird vorbereitet…",
            "Preparing map…": "Karte wird vorbereitet…",
            "Preparing removal…": "Entfernen wird vorbereitet…",
            "Preparing…": "Vorbereiten…",
            "Privacy": "Datenschutz",
            "Privacy Traces": "Datenspuren",
            "Privacy traces & hijacker policy audit": "Datenspuren- & Browser-Richtlinien-Prüfung",
            "Protection": "Schutz",
            "Pulled Ollama models in ~/.ollama/models (opt-in)": "Geladene Ollama-Modelle in ~/.ollama/models (optional)",
            "Quit": "Beenden",
            "Quit ClearMyMac": "ClearMyMac beenden",
            "Quit asks apps to exit first, then force-quits stubborn ones — unsaved work may be lost.": "Beenden bittet Apps erst normal zu schließen und erzwingt es bei Hängern — ungesicherte Arbeit kann verloren gehen.",
            "Rarely changed": "Selten geändert",
            "Read Clipboard": "Zwischenablage lesen",
            "Read-only footprint of virtual Linux & macOS disks hidden inside ~/Library/Containers. Kept protected from automated deletion so container volumes are never wiped by accident.": "Schreibgeschützte Übersicht virtueller Linux- & macOS-Laufwerke in ~/Library/Containers — vor automatischem Löschen geschützt.",
            "Reading your apps…": "Programme werden gelesen…",
            "Rebuildable developer toolchain cache; source repositories and credentials remain untouched.": "Neu erstellbarer Entwickler-Toolchain-Cache; Quellcode-Repos und Zugangsdaten bleiben unberührt.",
            "Rebuilt automatically by Xcode on your next build; source code and project settings are untouched.": "Wird beim nächsten Build automatisch von Xcode neu erstellt; Quellcode bleibt unangetastet.",
            "Rebuilt automatically by apps & CLIs — never logs you out.": "Werden von Apps & CLIs automatisch neu erstellt — kein Logout.",
            "Recent": "Kürzlich",
            "Recent Items": "Benutzte Objekte",
            "Recent items, download history and website data apps keep about you.": "Zuletzt benutzte Objekte, Download-Verlauf und lokale Website-Daten.",
            "Reclaim gigabytes from Claude Code, ChatGPT & Codex, Gemini, Grok, AI editors, and agent git worktrees — without touching logins, API keys, or rules.": "Gewinne Gigabyte von Claude Code, ChatGPT & Codex, Gemini, Grok, KI-Editoren und Git-Worktrees zurück — ohne Logins, API-Schlüssel oder Regeln anzutasten.",
            "Refresh": "Aktualisieren",
            "Refresh Local App List (Offline)": "Lokale Appliste aktualisieren (Offline)",
            "Regenerable media preview/render cache; project files and chat histories are never touched.": "Neu generierbarer Medien-/Render-Cache; Projektdateien und Chatverläufe bleiben unangetastet.",
            "Regenerable video render caches and messaging media caches.": "Neu generierbare Video-Render- und Messenger-Medien-Caches.",
            "Release Page ↗": "Release-Seite ↗",
            "Remove": "Entfernen",
            "Remove All Leftovers": "Alle Reste entfernen",
            "Remove Selected": "Auswahl entfernen",
            "Remove Startup Items": "Startobjekte entfernen",
            "Remove exclusion": "Ausnahme entfernen",
            "Remove selected items?": "Ausgewählte Elemente entfernen?",
            "Removed apps left nothing behind.": "Gelöschte Programme haben nichts zurückgelassen.",
            "Removing selected items…": "Ausgewählte Elemente werden entfernt…",
            "Restore": "Wiederherstellen",
            "Restore items still in macOS Trash, review why each item was safe, or export a plain-text log.": "Stelle Objekte aus dem Papierkorb wieder her, prüfe die Sicherheitsbegründung oder exportiere das Textprotokoll.",
            "Restored": "Wiederhergestellt",
            "Restored item back to its original path.": "Element am ursprünglichen Pfad wiederhergestellt.",
            "Retry": "Wiederholen",
            "Reveal": "Zeigen",
            "Reveal in Finder": "Im Finder zeigen",
            "Reveals the .app bundle alongside all ~/Library caches, preferences, and containers": "Zeigt das .app-Paket samt allen Caches, Einstellungen und Containern in ~/Library",
            "Review": "Prüfen",
            "Review All": "Alles prüfen",
            "Review Caches": "Caches prüfen",
            "Review Manually": "Manuell prüfen",
            "Review Startup Items": "Startobjekte prüfen",
            "Review Traces": "Spuren prüfen",
            "Review Web Push Alerts": "Web-Push-Warnungen prüfen",
            "Review in Smart Care → System Data & Backups if you already use iCloud Backup.": "Prüfe sie unter Smart-Pflege → Systemdaten & Backups, falls du bereits iCloud-Backups nutzt.",
            "Right-click to reveal or exclude": "Rechtsklick zum Zeigen oder Ausschließen",
            "Rule-based 100% offline audit of LaunchAgents, LaunchDaemons, Browser Managed Policies, PAC Proxies, and Configuration Profiles. Every flag discloses its exact rule ID and reason.": "Regelbasierte 100 % Offline-Prüfung von LaunchAgents, LaunchDaemons, Browser-Richtlinien, PAC-Proxys und Konfigurationsprofilen — inklusive Regel-ID und Begründung.",
            "Run Smart Care": "Smart-Pflege starten",
            "Run two or more Smart Care scans over time to see which caches or folders grew since your previous scan.": "Führe zwei oder mehr Smart-Pflege-Scans durch, um zu sehen, welche Caches seit dem letzten Mal gewachsen sind.",
            "Runaway Crash Report Log Accumulation": "Übermäßige Ansammlung von Absturzberichten",
            "Safari extensions need Full Disk Access to be listed": "Für Safari-Erweiterungen wird Festplattenvollzugriff benötigt",
            "Safe in Smart Care": "Sicher in Smart-Pflege",
            "Safe to Thin": "Sicher auszudünnen",
            "Safe to clean DerivedData & old DeviceSupport in Smart Care.": "DerivedData & alte DeviceSupport-Ordner lassen sich sicher in Smart-Pflege löschen.",
            "Safe to clean via Smart Care — apps rebuild active caches automatically.": "Sicher über Smart-Pflege bereinigbar — Programme legen benötigte Caches neu an.",
            "Safe to rebuild": "Sicher neu erstellbar",
            "Safety & Cleanup": "Sicherheit & Bereinigung",
            "Sanitize & Copy Clean Link": "Bereinigen & sauberen Link kopieren",
            "Save Clean Copies": "Saubere Kopien sichern",
            "Saved Application State": "Gespeicherter Programmstatus",
            "Scam browser push alert revoker": "Schutz vor betrügerischen Browser-Push-Meldungen",
            "Scan": "Scannen",
            "Scan Again": "Erneut scannen",
            "Scan Current Tool": "Aktuelles Werkzeug scannen",
            "Scan complete": "Scan abgeschlossen",
            "Scanning AI tools & worktrees…": "KI-Werkzeuge & Worktrees werden gescannt…",
            "Scanning Photos Library…": "Fotos-Mediathek wird gescannt…",
            "Scans ~/Pictures, Desktop & Downloads offline. Optionally include your macOS Apple Photos Library via PhotoKit.": "Scannt ~/Pictures, Schreibtisch & Downloads offline. Optional kann deine Apple-Fotos-Mediathek per PhotoKit geprüft werden.",
            "Schedule & Alerts": "Zeitplan & Warnungen",
            "Scheduled Preview Scans": "Geplante Vorschau-Scans",
            "Scrub EXIF": "EXIF entfernen",
            "Scrub In-Place (Trash Originals)": "Vor Ort bereinigen (Originale in Papierkorb)",
            "Searching related files…": "Zugehörige Dateien werden gesucht…",
            "See exactly what fills your disk, folder by folder — then dig in and remove in one click.": "Sieh Ordner für Ordner genau, was deine Festplatte füllt — und entferne Ballast mit einem Klick.",
            "Select 30d+ Clean Only": "Nur 30T+ inaktiv & Git-sauber",
            "Select All": "Alle auswählen",
            "Select Items": "Elemente auswählen",
            "Select Items to Clean": "Elemente zum Bereinigen wählen",
            "Select Leftovers": "Reste auswählen",
            "Select Orphaned/Flagged": "Verwaiste/Markierte wählen",
            "Select Risky Only": "Nur riskante wählen",
            "Select Safe": "Sichere wählen",
            "Select all": "Alle auswählen",
            "Select apps to quit": "Programme zum Beenden wählen",
            "Select caches first": "Zuerst Caches auswählen",
            "Select items first": "Zuerst Elemente auswählen",
            "Select items to remove": "Elemente zum Entfernen wählen",
            "Select push sites first": "Zuerst Push-Websites auswählen",
            "Select snapshots to thin": "Schnappschüsse zum Ausdünnen wählen",
            "Settings": "Einstellungen",
            "Settings & Exclusions (⌘,)": "Einstellungen & Ausnahmen (⌘,)",
            "Sharpest Best Shot stays protected": "Schärfstes Foto bleibt geschützt",
            "Show Wi-Fi name": "WLAN-Namen anzeigen",
            "Show in Finder": "Im Finder zeigen",
            "Show or hide the sidebar (⌃⌘S)": "Seitenleiste ein-/ausblenden (⌃⌘S)",
            "Shrink oversized images (ImageIO) and high-bitrate videos (hardware HEVC) 100% on-device. Every untouched original is moved to macOS Trash first and logged in Cleanup History.": "Komprimiere große Bilder (ImageIO) und Videos mit hoher Bitrate (Hardware-HEVC) lokal auf deinem Mac. Jedes Original landet zuerst sicher im Papierkorb.",
            "Similar Photos": "Ähnliche Fotos",
            "Size bars at a glance": "Größenbalken auf einen Blick",
            "Smaller items": "Kleinere Objekte",
            "Smart Care": "Smart-Pflege",
            "Smart Care is running…": "Smart-Pflege läuft…",
            "Snapshots & VMs": "Schnappschüsse & VMs",
            "Sound effects on/off": "Soundeffekte ein/aus",
            "Space Lens": "Speicher-Linse",
            "Sparse Linux & VM disk images (such as Docker.raw, OrbStack, UTM, or Parallels) grow inside ~/Library/Containers and appear as System Data.": "Virtuelle Linux- & VM-Images (Docker.raw, OrbStack, UTM, Parallels) wachsen in ~/Library/Containers und zählen als Systemdaten.",
            "Speed Test": "Geschwindigkeitstest",
            "Squeeze": "Komprimieren",
            "Stale metadata": "Veraltete Metadaten",
            "Start Over": "Neu starten",
            "Start over — back to the Space Lens start page": "Neu starten — zurück zur Speicher-Linse-Startseite",
            "Startup Items": "Startobjekte",
            "Stop": "Stopp",
            "Storage map ready to explore": "Speicherkarte bereit zum Erkunden",
            "Strip GPS coordinates, camera serials and PDF author tags locally, or clean utm_* & fbclid trackers from copied links.": "Entferne GPS-Koordinaten, Kamera-Seriennummern und PDF-Autoren lokal oder bereinige kopierte Links von utm_* & fbclid.",
            "Strip utm_*, fbclid, gclid & tracking tags from clipboard URL": "utm_*, fbclid, gclid & Tracking-Tags aus kopierter URL entfernen",
            "Strips hidden tracking parameters (utm_*, fbclid, gclid, igshid, si, mc_eid, mkt_tok, ref_) locally before you share links.": "Entfernt versteckte Tracking-Parameter (utm_*, fbclid, gclid, igshid, si, mc_eid, mkt_tok, ref_) lokal vor dem Teilen von Links.",
            "Suspicious": "Verdächtig",
            "Suspicious path": "Verdächtiger Pfad",
            "Sweep large & old downloads, exact duplicates, stale developer build folders (node_modules, target, .venv), and similar photos.": "Bereinige große & alte Downloads, exakte Duplikate, veraltete Build-Ordner (node_modules, target, .venv) und ähnliche Fotos.",
            "Sweeping for junk…": "Suche nach Datenmüll…",
            "Switch to a non-video wallpaper in System Settings → Wallpaper if you need this SSD space back permanently.": "Wechsle unter Systemeinstellungen → Hintergrundbild zu einem statischen Bild, um diesen SSD-Speicher dauerhaft freizugeben.",
            "Sync cache": "Sync-Cache",
            "Sync caches": "Sync-Caches",
            "System": "System",
            "System Data": "Systemdaten",
            "System Data & Backups": "Systemdaten & Gerätesicherungen",
            "System Default": "Systemstandard",
            "System Junk": "Systemmüll",
            "System LaunchAgent": "System-LaunchAgent",
            "System LaunchDaemon": "System-LaunchDaemon",
            "System caches & Trash bins": "System-Caches & Papierkörbe",
            "Temporary application cache; macOS and apps regenerate needed cache files automatically.": "Temporärer Programm-Cache; macOS und Apps erstellen benötigte Cache-Dateien automatisch neu.",
            "Temporary thumbnails, web caches, and diagnostic logs stored in ~/Library/Caches and ~/Library/Logs. macOS counts all of ~/Library inside System Data.": "Temporäre Vorschaubilder, Web-Caches und Protokolle in ~/Library/Caches und ~/Library/Logs — macOS zählt ganz ~/Library zu den Systemdaten.",
            "Test Again": "Erneut testen",
            "Testing…": "Teste…",
            "The app and its traces are gone.": "Das Programm und seine Spuren wurden entfernt.",
            "Thin older snapshots safely in Performance → Snapshots & VMs.": "Ältere Schnappschüsse sicher unter Leistung → Schnappschüsse & VMs ausdünnen.",
            "Tick apps to uninstall several at once · expand one to review its related files": "Apps anhaken zum Stapel-Deinstallieren · aufklappen für zugehörige Dateien",
            "Tools": "Werkzeuge",
            "Transcodes high-bitrate video on-device to hardware HEVC and moves the original to macOS Trash first.": "Transkodiert Video lokal per Hardware-HEVC und legt die Originaldatei zuerst sicher in den Papierkorb.",
            "Translations for languages you don't use.": "Sprachpakete für nicht genutzte Sprachen.",
            "Trash Bins": "Papierkörbe",
            "Try Again": "Erneut versuchen",
            "Uncommitted edits": "Ungespeicherte Git-Änderungen",
            "Uncommitted git edits": "Ungespeicherte Git-Änderungen",
            "Uninstall": "Deinstallieren",
            "Uninstall Selected": "Auswahl deinstallieren",
            "Uninstall apps cleanly together with hidden ~/Library preferences, caches, and containers.": "Deinstalliere Programme sauber samt versteckten Einstellungen, Caches und Containern in ~/Library.",
            "Uninstall apps or drop any .app to inspect leftovers": "Programme deinstallieren oder .app hineinziehen zum Prüfen",
            "Unsigned": "Unsigniert",
            "Unused apps": "Unbenutzte Programme",
            "Updates (Opt-In)": "Updates (Optional)",
            "Upgrade Cask": "Cask aktualisieren",
            "Uptime": "Laufzeit",
            "Use Applications → Leftovers and AI Tools to remove orphaned data safely.": "Nutze Programme → Programmreste sowie KI-Werkzeuge zum sicheren Entfernen verwaister Daten.",
            "User LaunchAgent": "Benutzer-LaunchAgent",
            "VM & Sandboxes": "VMs & Sandboxes",
            "Versioned Electron V8 snapshots & downloaded extension packages": "Versionierte Electron-V8-Snapshots & geladene Erweiterungspakete",
            "Videos, archives, and photos received in Messages or opened in Mail are cached inside ~/Library.": "In Nachrichten empfangene oder in Mail geöffnete Videos, Archive und Fotos werden lokal in ~/Library zwischengespeichert.",
            "Web Push Alerts": "Web-Push-Warnungen",
            "Web push alerts, privacy traces, extensions & EXIF/link scrubber": "Web-Push, Persistenz-Prüfung, Spuren, Erweiterungen & EXIF-/URL-Reiniger",
            "Websites permitted to send desktop notifications across Safari, Chrome, Brave, Edge, Arc and Firefox.": "Websites mit Berechtigung für Desktop-Mitteilungen in Safari, Chrome, Brave, Edge, Arc und Firefox.",
            "Weekly": "Wöchentlich",
            "What Changed Since Last Scan": "Änderungen seit dem letzten Scan",
            "Why safe: SHA-256 content-verified copies — one original copy is always preserved.": "Warum sicher: Per SHA-256 geprüfte identische Kopien — ein Original bleibt immer erhalten.",
            "Wi-Fi": "WLAN",
            "Wipe Clipboard": "Zwischenablage leeren",
            "Working…": "Arbeitet…",
            "Xcode, Simulators & Device Symbols": "Xcode, Simulatoren & Gerätesymbole",
            "Xcode, SwiftPM, npm, pnpm, Cargo, Gradle & uv": "Xcode, SwiftPM, npm, pnpm, Cargo, Gradle & uv",
            "Your Mac has breathing room again.": "Dein Mac hat wieder freien Speicherplatz.",
            "Your browsers run without add-ons.": "Deine Browser laufen ohne Erweiterungen.",
            "Your heaviest apps": "Deine größten Programme",
            "Your space map has been updated.": "Deine Speicherkarte wurde aktualisiert.",
            "all categories": "allen Kategorien",
            "allowed to send browser desktop push alerts": "dürfen Browser-Desktop-Push-Meldungen senden",
            "app starts with your Mac": "Programm startet mit deinem Mac",
            "apps not opened in over 2 months": "seit über 2 Monaten ungenutzte Programme",
            "apps start with your Mac": "Programme starten mit deinem Mac",
            "apps you can manage": "verwaltbare Programme",
            "apps, largest first": "Programme, größte zuerst",
            "click to go back": "Klicken für Zurück",
            "estimated savings from on-device ImageIO & hardware HEVC compression": "geschätzte Ersparnis durch lokale ImageIO- & Hardware-HEVC-Komprimierung",
            "extensions installed across your browsers · click to remove": "in deinen Browsern installierte Erweiterungen · zum Entfernen auswählen",
            "found": "gefunden",
            "hover a slice": "Segment überfahren",
            "iCloud Drive Sync Metadata Bloat": "Aufgeblähte iCloud-Drive-Sync-Datenbank",
            "iCloud Drive, Dropbox, Google Drive & OneDrive caches": "Lokale Caches von iCloud Drive, Dropbox, Google Drive & OneDrive",
            "iCloud Drive, Dropbox, Google Drive and OneDrive aren't set up on this Mac.": "iCloud Drive, Dropbox, Google Drive und OneDrive sind auf diesem Mac nicht eingerichtet.",
            "iCloud's background sync daemon (bird) has accumulated an oversized local session database.": "Der iCloud-Synchronisierungsdienst (bird) hat eine ungewöhnlich große lokale Sitzungsdatenbank aufgebaut.",
            "in AI tools & agents": "in KI-Werkzeugen & Agenten",
            "in Macintosh HD": "auf Macintosh HD",
            "in files over 100 MB": "in Dateien über 100 MB",
            "in files untouched for 365+ days": "in seit über 365 Tagen ungenutzten Dateien",
            "in installer files (Downloads and Desktop)": "in Installationsdateien (Downloads & Schreibtisch)",
            "in leftovers from uninstalled apps": "in Resten deinstallierter Programme",
            "in rebuildable node_modules, target, .venv, .next & Pods folders": "in neu erstellbaren Ordnern (node_modules, target, .venv, .next & Pods)",
            "in visually similar burst & near-duplicate photos (64-bit dHash)": "in optisch ähnlichen Serien- & Duplikatfotos (64-Bit-dHash)",
            "in your home folder": "in deinem Benutzerordner",
            "kept": "behalten",
            "macOS downloads 4K live wallpaper videos into /Library/Application Support/com.apple.idleassetsd/Customer and counts them as System Data.": "macOS lädt 4K-Hintergrundvideos nach /Library/Application Support/com.apple.idleassetsd/Customer und zählt sie zu den Systemdaten.",
            "macOS groups caches, developer runtimes, VM disks, iOS backups, and APFS snapshots into one grey bar. Here is what is inside yours.": "macOS fasst Caches, Entwickler-Runtimes, VM-Laufwerke, iOS-Backups und APFS-Schnappschüsse in einem grauen Balken zusammen. Das steckt bei dir dahinter.",
            "macOS idleassetsd has cached multiple gigabytes of 4K aerial screen-saver videos under System Data.": "macOS idleassetsd hat mehrere Gigabyte an 4K-Bildschirmschonervideos in den Systemdaten zwischengespeichert.",
            "macOS keeps hourly APFS point-in-time snapshots on your internal SSD even when your backup drive isn't plugged in, preventing deleted files from freeing disk blocks immediately.": "macOS behält stündliche APFS-Schnappschüsse auf der internen SSD, auch wenn kein Backup-Laufwerk angeschlossen ist, wodurch gelöschte Dateien weiterhin Platz belegen.",
            "macOS shares Wi-Fi names only with apps allowed to use Location": "macOS teilt WLAN-Namen nur mit Apps mit Standortberechtigung",
            "no sync caches need clearing": "keine Sync-Caches müssen geleert werden",
            "of cloud files on this Mac": "Cloud-Dateien auf diesem Mac",
            "of clutter found": "Dateiballast gefunden",
            "of junk found": "Datenmüll gefunden",
            "offline rule-based audit across LaunchAgents, Daemons, browser policies & PAC proxies": "100 % Offline-Prüfung von LaunchAgents, Daemons, Browser-Richtlinien & PAC-Proxys",
            "privacy trace found": "Datenspur gefunden",
            "privacy traces found": "Datenspuren gefunden",
            "removable apps": "entfernbare Programme",
            "removed": "entfernt",
            "retrievable privacy traces on this Mac": "abrufbare Datenspuren auf diesem Mac",
            "running processes": "laufende Prozesse",
            "startup items": "Startobjekte",
            "strip photo GPS/EXIF, PDF author history, and URL tracking tags 100% offline": "entferne Foto-GPS/EXIF, PDF-Autorenverlauf und URL-Tracker zu 100 % offline",
            "suspicious push alert site": "verdächtige Push-Website",
            "suspicious push alert sites": "verdächtige Push-Websites",
            "updates found · check-only by default": "Updates gefunden · standardmäßig nur Prüfung",
            "wasted by exact duplicate copies": "durch exakte Duplikate belegt",
            "~/.grok/cache (preserves auth.json & config.toml)": "~/.grok/cache (behält auth.json & config.toml)"
        ],
        .fr: [
            "action.clean": "Nettoyer",
            "action.review": "Examiner",
            "action.scan": "Analyser",
            "action.startOver": "Recommencer",
            "badge.offlineByDefault": "HORS LIGNE PAR DÉFAUT · RÉSEAU OPTIONNEL",
            "nav.aiTools": "Outils IA",
            "nav.applications": "Applications",
            "nav.assistant": "Assistant",
            "nav.cloudCleanup": "Caches Cloud",
            "nav.myClutter": "Encombrement",
            "nav.performance": "Performances",
            "nav.protection": "Protection",
            "nav.settings": "Réglages",
            "nav.smartCare": "Soin Intelligent",
            "nav.spaceLens": "Carte Disque",
            "settings.exclusions": "Exclusions",
            "settings.finderQuickActions": "Activer les Actions rapides du Finder (Carte Disque et Désinstaller)",
            "settings.general": "Général",
            "settings.language": "Langue de l’interface",
            "settings.optInUpdater": "Activer le vérificateur optionnel de mises à jour (réseau uniquement sur demande)",
            "settings.schedule": "Planification et alertes",
            "top.history": "Historique",
            "top.systemData": "Données système",
            "4K Aerial Wallpaper Video Cache Bloat": "Cache vidéo excessif des fonds d’écran 4K",
            "4K Aerial Wallpapers & Screen Savers": "Fonds d’écran et économiseurs aériens 4K",
            "A background process appears to be crash-looping and writing gigabytes of crash dumps into DiagnosticReports.": "Un processus en arrière-plan semble planter en boucle et écrire des gigaoctets dans DiagnosticReports.",
            "A downloaded macOS Software Update installer is sitting in /Library/Updates.": "Un programme de mise à jour macOS téléchargé occupe de l’espace dans /Library/Updates.",
            "A restart may help": "Un redémarrage peut aider",
            "AI Editors": "Éditeurs IA",
            "Coding Agents": "Agents de code",
            "AI Tools": "Outils IA",
            "AI Tools & Worktrees": "Outils IA et Worktrees",
            "Active": "Actif",
            "Active today": "Actif aujourd’hui",
            "Add Developer Folder…": "Ajouter un dossier de projets…",
            "Add to Exclusions": "Ajouter aux exclusions",
            "Add-ons can read the pages you visit. Remove the ones you don't recognise.": "Les extensions peuvent lire les pages visitées. Supprimez celles que vous ne reconnaissez pas.",
            "Add…": "Ajouter…",
            "Agent Git Worktrees": "Worktrees Git d’agents",
            "Agent Worktrees": "Worktrees d’agents",
            "Agent git worktrees & VM sandboxes": "Worktrees git d’agents et bacs à sable VM",
            "Alert when free SSD space drops below threshold": "Alerter lorsque l’espace libre SSD passe sous le seuil",
            "All": "Tout",
            "All AI Artifacts": "Tous les artefacts IA",
            "All Categories": "Toutes les catégories",
            "All Junk": "Tous les fichiers inutiles",
            "All Tools": "Tous les outils",
            "All apps": "Toutes les apps",
            "All cleanup scanners run 100% offline. Headless CLI: ClearMyMac --cli --dry-run --json": "Tous les analyseurs de nettoyage fonctionnent 100 % hors ligne. CLI : ClearMyMac --cli --dry-run --json",
            "All other ClearMyMac scanners remain 100% offline. Nothing is ever downloaded or installed automatically.": "Tous les autres analyseurs ClearMyMac restent 100 % hors ligne. Rien n’est téléchargé ni installé automatiquement.",
            "Allow Opt-In Network Update Checks (Appcast XML Feeds & Homebrew Casks)": "Autoriser la vérification réseau optionnelle (flux XML Appcast et Homebrew Casks)",
            "Allowed": "Autorisé",
            "Almost done…": "Presque terminé…",
            "Already lean": "Déjà optimisée",
            "App Databases & Sandboxed Containers": "Bases de données d’apps et conteneurs",
            "App Languages": "Langues d’applications",
            "App Updates (Opt-In)": "Mises à jour d’apps (Optionnel)",
            "App data": "Données d’app",
            "App settings, offline databases, AI model weights, and leftover folders from uninstalled apps in ~/Library/Application Support & Containers.": "Données d’apps, bases hors ligne, modèles IA et dossiers orphelins d’apps désinstallées dans ~/Library/Application Support et Containers.",
            "Apple system items stay protected — orphaned & unsigned third-party agents are highlighted.": "Les éléments système Apple restent protégés — les agents tiers orphelins ou non signés sont signalés.",
            "Application Caches & Diagnostic Logs": "Caches d’applications et journaux de diagnostic",
            "Application Support": "Support d’applications",
            "Applications": "Applications",
            "Assistant": "Assistant",
            "Audit launch persistence, spot orphaned agents, free up RAM, and unmask APFS snapshots & VM disks.": "Auditez les éléments d’ouverture, repérez les agents orphelins, libérez la RAM et gérez les instantanés APFS et disques VM.",
            "Automatic backup saved before revoking browser push permissions.": "Une sauvegarde automatique est créée avant de révoquer les permissions Web Push.",
            "Back to Map": "Retour à la carte",
            "Back to overview": "Retour à la vue d’ensemble",
            "Back to the start page": "Retour à la page d’accueil",
            "Battery": "Batterie",
            "Best Shot · Kept": "Meilleure prise · Conservée",
            "Block rogue browser push alerts, wipe digital traces, and scrub hidden file & link trackers.": "Bloquez les alertes Web Push frauduleuses, auditez la persistance hors ligne, effacez les traces et nettoyez les métadonnées EXIF/PDF et liens.",
            "Broken Preferences": "Préférences corrompues",
            "Browser & app leftovers": "Résidus de navigateurs et d’applications",
            "Browser Extensions": "Extensions navigateur",
            "Browser Policy": "Stratégie navigateur",
            "Build caches, DerivedData and old simulators.": "Caches de compilation, DerivedData et anciens simulateurs.",
            "CPU": "CPU",
            "Cache/Temp": "Cache/Temp",
            "Cached debug symbols and simulator caches; Xcode re-downloads them on demand when a device connects.": "Symboles de débogage et caches de simulateur ; Xcode les retélécharge à la connexion d’un appareil.",
            "Cached local preview & simulator bundles": "Paquets locaux d’aperçu et de simulateur en cache",
            "Cached weights & datasets in ~/.cache/huggingface/hub (opt-in)": "Modèles et datasets en cache dans ~/.cache/huggingface/hub (sur option)",
            "Caches": "Caches",
            "Caches & Logs": "Caches et journaux",
            "Caches, Logs & Sandboxes": "Caches, journaux et bacs à sable",
            "Caches, logs and temp files apps rebuild on their own.": "Caches, journaux et fichiers temporaires recréés automatiquement par les apps.",
            "Caches, logs, Trash & dev toolchains ready to scan": "Caches, journaux, Corbeille et outils dev prêts à être analysés",
            "Cancel": "Annuler",
            "Charging…": "En charge…",
            "Check Without Installing": "Vérifier sans installer",
            "Check-only by default via the app's official HTTPS release feed; nothing installs automatically.": "Vérification seule par défaut via le flux HTTPS officiel de l’application ; aucune installation automatique.",
            "Checking app usage…": "Vérification de l’utilisation des apps…",
            "Checking cloud storage…": "Vérification du stockage cloud…",
            "Checking what slows you down…": "Vérification des ralentissements…",
            "Checking…": "Vérification…",
            "Choose Files…": "Choisir des fichiers…",
            "Claude Code, Codex, Gemini, Grok & agent worktrees": "Claude Code, Codex, Gemini, Grok et worktrees d’agents",
            "Claude, ChatGPT, Codex, Gemini & Grok caches": "Caches Claude, ChatGPT, Codex, Gemini et Grok",
            "Clean": "Nettoyer",
            "Clean Copied Link": "Nettoyer le lien copié",
            "Clean Logs in Smart Care and check Performance → Startup Items for orphaned LaunchAgents.": "Nettoyez les journaux dans Soin Intelligent et vérifiez Performances → Éléments de démarrage.",
            "Clean selected AI tool items?": "Nettoyer les éléments IA sélectionnés ?",
            "Clean — no embedded GPS/EXIF/author tags detected": "Propre — aucune balise GPS/EXIF ou auteur détectée",
            "Cleaned caches, leftovers, and compressed originals move to Trash first and are logged in Cleanup History for 1-click restore.": "Les caches nettoyés, résidus et originaux compressés vont d’abord dans la Corbeille et sont journalisés dans l’Historique pour une restauration en 1 clic.",
            "Cleaning selected AI artifacts…": "Nettoyage des artefacts IA sélectionnés…",
            "Cleaning up…": "Nettoyage en cours…",
            "Cleanup History & Storage Trends": "Historique de nettoyage et tendances d’espace",
            "Cleanup history, 1-click Trash restore & storage growth trends": "Historique de nettoyage, restauration en 1 clic et tendances d’espace",
            "Clear All": "Tout effacer",
            "Clear List": "Vider la liste",
            "Clear Selection": "Effacer la sélection",
            "Click Add… or right-click any item in a scan list to exclude it.": "Cliquez sur Ajouter… ou faites un clic droit sur un élément analysé pour l’exclure.",
            "Click Refresh Local App List (Offline) or Check Without Installing": "Cliquez sur Actualiser la liste locale ou Vérifier sans installer",
            "Click a slice or a folder to go inside · click the centre to go back": "Cliquez sur une tranche ou un dossier pour ouvrir · au centre pour revenir",
            "Clipboard Tracking-Link Sanitizer": "Nettoyeur de liens pistés du presse-papiers",
            "Clipboard URL Tracker Cleaner": "Nettoyeur d’URL du presse-papiers",
            "Clipboard already clean": "Presse-papiers déjà propre",
            "Clipboard cleared.": "Presse-papiers vidé.",
            "Clipboard runs 100% offline — nothing leaves your Mac.": "Le presse-papiers fonctionne 100 % hors ligne — rien ne quitte votre Mac.",
            "Cloud Cleanup": "Caches Cloud",
            "Compiled bundler output recreated on next build; source components and configs stay untouched.": "Sortie de compilation recréée au prochain build ; composants sources et configurations intacts.",
            "Compiled target artifacts recreated by cargo build or mvn package; source code is untouched.": "Artefacts compilés recréés par cargo build ou mvn package ; le code source reste intact.",
            "Complete app + ~/Library leftover removal": "Suppression complète de l’app et des résidus ~/Library",
            "Compresses image on-device via Apple ImageIO and moves the untouched original to macOS Trash first for 1-click restore.": "Compresse l’image localement via Apple ImageIO et place l’original intact dans la Corbeille.",
            "Configuration Profile": "Profil de configuration",
            "Container & VM disk images are read-only insights so active volumes stay safe.": "Les images de conteneurs et VM sont affichées en lecture seule pour protéger vos volumes actifs.",
            "Container & Virtual Machine Disk Images": "Images disque de conteneurs et machines virtuelles",
            "Container & Virtual Machine Disks": "Disques de conteneurs et machines virtuelles",
            "Containers": "Conteneurs",
            "Cookies & Website Data": "Cookies et données de sites",
            "Copy Path": "Copier le chemin",
            "Corrupt settings files and dead symlinks.": "Fichiers de réglages corrompus et liens symboliques brisés.",
            "Creative & Messaging Caches": "Caches créatifs et messagerie",
            "Daily": "Quotidien",
            "Delete Local Snapshots": "Supprimer les instantanés locaux",
            "Dependency tree recreated anytime via npm, pnpm, yarn, or bun install; package.json & lockfiles stay untouched.": "Dépendances recréées via npm, pnpm, yarn ou bun install ; package.json et lockfiles restent intacts.",
            "DerivedData, iOS/watchOS simulator runtimes, and device debug symbols in ~/Library/Developer — often the #1 hidden culprit behind 50–200 GB System Data on developer Macs.": "DerivedData, simulateurs iOS/watchOS et symboles dans ~/Library/Developer — souvent la cause n° 1 de 50 à 200 Go de Données système.",
            "Deselect All": "Tout désélectionner",
            "Deselect Shown": "Désélectionner les éléments affichés",
            "Deselect all": "Tout désélectionner",
            "Desktop Codex app cache & update bundles": "Cache de l’app bureau Codex et paquets de mise à jour",
            "Detect ~/Library leftovers when an app is moved to Trash": "Détecter les résidus ~/Library lorsqu’une app est mise à la Corbeille",
            "Dev Build Folders": "Dossiers Build Dev",
            "Dev project purge (node_modules, target, .venv)": "Purge de projets dev (node_modules, target, .venv)",
            "Development Junk": "Caches de développement",
            "Diagnostic and crash log history; apps create fresh log files automatically when needed.": "Journaux de diagnostic et de plantage ; les applications recréent de nouveaux journaux au besoin.",
            "Diagnostic logs & crash reports": "Journaux de diagnostic et rapports de plantage",
            "Digging through your files…": "Analyse de vos fichiers…",
            "Disk": "Disque",
            "Do NOT delete session/db manually while syncing — let iCloud finish syncing or toggle Optimize Mac Storage in System Settings → Apple Account → iCloud.": "Ne supprimez PAS session/db manuellement pendant la synchro — laissez iCloud terminer ou vérifiez Optimiser le stockage du Mac.",
            "Done": "Terminé",
            "Downloaded HuggingFace, Ollama & LM Studio model weights.": "Poids de modèles téléchargés de HuggingFace, Ollama et LM Studio.",
            "Downloaded package archive cache; package managers fetch needed versions again automatically.": "Cache d’archives de paquets ; les gestionnaires retéléchargent automatiquement les versions requises.",
            "Downloads History": "Historique des téléchargements",
            "Drag & drop any .app onto this window to inspect instantly": "Glissez-déposez n’importe quelle .app dans cette fenêtre pour l’inspecter",
            "Drop Application to Inspect & Uninstall": "Déposez une application pour l’inspecter et la désinstaller",
            "Drop JPEG, PNG, HEIC, TIFF, WebP, or PDF files to strip GPS coordinates, camera serials, device maker notes, and PDF author/creator history.": "Déposez des fichiers JPEG, PNG, HEIC, TIFF, WebP ou PDF pour retirer coordonnées GPS, numéros de série et auteurs PDF.",
            "Drop photos or PDFs here, or click Choose Files…": "Déposez des photos ou PDF ici, ou cliquez sur Choisir des fichiers…",
            "Duplicates": "Doublons",
            "EXIF / PDF metadata & tracking-link scrubber": "Nettoyeur de métadonnées EXIF/PDF et liens pistés",
            "Enable Finder Quick Actions (Space Lens & Uninstall)": "Activer les Actions rapides du Finder (Carte Disque et Désinstaller)",
            "Enable Opt-In App Update Checker (uses network only on Check)": "Activer le vérificateur optionnel de mises à jour (réseau uniquement sur demande)",
            "Estimating…": "Estimation…",
            "Ethernet": "Ethernet",
            "Every Smart Care, AI Tools, Clutter, or CLI cleanup session appears here with paths, safety reasons, and 1-click Trash restore.": "Chaque nettoyage (Soin Intelligent, Outils IA, Encombrement ou CLI) apparaît ici avec chemins, explications et restauration en 1 clic.",
            "Every app is in use": "Toutes les applications sont utilisées",
            "Every file is one of a kind.": "Chaque fichier est unique.",
            "Everything goes to the Trash, so you can still restore it.": "Tout est placé dans la Corbeille et reste restaurable.",
            "Everything was touched this year.": "Tous les fichiers ont été ouverts cette année.",
            "Exact SHA-256 duplicates & large downloads": "Doublons exacts SHA-256 et gros téléchargements",
            "Excellent": "Excellent",
            "Exclude": "Exclure",
            "Excluded Paths & Applications": "Chemins et applications exclus",
            "Exclusions": "Exclusions",
            "Explain System Data": "Expliquer Données système",
            "Export Log (.txt)": "Exporter le journal (.txt)",
            "Fair": "Correct",
            "Files already sitting in your Trash.": "Fichiers déjà présents dans votre Corbeille.",
            "Files are deleted permanently. This cannot be undone.": "Les fichiers sont supprimés définitivement. Action irréversible.",
            "Files outside the app bundle (matched by bundle id + name)": "Fichiers hors du paquet de l’app (associés par identifiant et nom)",
            "Files you previously moved to the Trash bin.": "Fichiers que vous aviez déjà placés dans la Corbeille.",
            "Filter AI artifacts…": "Filtrer les artefacts IA…",
            "Filter apps…": "Filtrer les apps…",
            "Filter items…": "Filtrer les éléments…",
            "Filter leftovers…": "Filtrer les résidus…",
            "Finder Integration, Sentinel & Interface": "Intégration Finder, Sentinelle Corbeille et interface",
            "Folder-by-folder map": "Carte dossier par dossier",
            "Forgotten .dmg & .pkg installers": "Installeurs .dmg et .pkg oubliés",
            "Free Up": "Libérer",
            "Freeing cloud cache…": "Libération du cache cloud…",
            "Freeing…": "Libération…",
            "Full device backups created by Finder live in ~/Library/Application Support/MobileSync/Backup under System Data.": "Les sauvegardes complètes créées par le Finder résident dans ~/Library/Application Support/MobileSync/Backup.",
            "General": "Général",
            "Good": "Bon",
            "Grant Full Disk Access to also audit Safari notification permissions.": "Accordez l’Accès complet au disque pour auditer aussi les notifications Safari.",
            "Group Containers": "Conteneurs de groupe",
            "Headless Cowork VM image; recreated on demand if Cowork runs": "Image VM Cowork sans interface ; recréée à la demande",
            "Heaviest apps": "Apps les plus lourdes",
            "Heaviest right now": "Les plus gourmands actuellement",
            "Heavy Consumers": "Gros consommateurs",
            "Heavy apps & memory hogs": "Applications lourdes et gourmandes en RAM",
            "High Risk": "Haut risque",
            "History": "Historique",
            "Home": "Départ",
            "Home Folder": "Dossier départ",
            "Homebrew Cask": "Homebrew Cask",
            "In Downloads, Documents, Desktop and your media folders · nothing is selected until you choose": "Dans Téléchargements, Documents, Bureau et dossiers médias · rien n’est supprimé sans votre choix",
            "Include": "Inclure",
            "Include Apple Photos Library": "Inclure la photothèque Apple Photos",
            "Info": "Info",
            "Inspect Leftovers": "Inspecter les résidus",
            "Installers": "Installeurs",
            "Installs a lightweight user LaunchAgent that runs Smart Care in preview-only mode (--dry-run) and posts a local macOS summary notification. It never deletes files automatically.": "Installe un LaunchAgent utilisateur léger exécutant Soin Intelligent en mode aperçu (--dry-run) avec notification locale. Aucun fichier n’est jamais supprimé automatiquement.",
            "Interactive visual map of folders filling your drive": "Carte visuelle interactive des dossiers occupant votre disque",
            "Interface Language": "Langue de l’interface",
            "Isolated Python virtual environment recreated from pyproject.toml or requirements.txt.": "Environnement virtuel Python recréé depuis pyproject.toml ou requirements.txt.",
            "Items already in the Trash are deleted permanently.": "Les éléments déjà dans la Corbeille sont supprimés définitivement.",
            "Empty the Trash when you are ready to get this space back.": "Videz la Corbeille quand vous voulez récupérer cet espace.",
            "Items are deleted permanently. This cannot be undone.": "Les éléments sont supprimés définitivement. Cette action est irréversible.",
            "Items are moved to the Trash & logged in History so you can restore them in 1 click.": "Les éléments vont à la Corbeille et dans l’Historique pour une restauration en 1 clic.",
            "Items are moved to the Trash so you can restore them if needed.": "Les éléments sont placés dans la Corbeille afin de pouvoir être restaurés au besoin.",
            "Items are moved to the Trash — you can still restore them.": "Les éléments sont placés dans la Corbeille — vous pourrez les restaurer.",
            "Items inside these folders or app bundles are hidden from cleanup scans.": "Les éléments situés dans ces dossiers ou applications sont ignorés lors des analyses.",
            "Keep cloud storage light on disk without touching what's synced.": "Allégez l’empreinte locale du cloud sans toucher à vos fichiers synchronisés.",
            "Kept protected from automated deletion; prune unused images inside Docker/OrbStack.": "Protégés contre la suppression automatique ; purgez les images inutilisées dans Docker/OrbStack.",
            "Large": "Volumineux",
            "Large Files": "Fichiers lourds",
            "Large, old, and duplicate files in your home folders": "Fichiers lourds, anciens, doublons et dossiers build de votre session",
            "Launch Agent": "Agent Launch",
            "Launch Agents": "Agents Launch",
            "User Data & Settings": "Données et réglages utilisateur",
            "Selected": "Sélectionné",
            "Not selected": "Non sélectionné",
            "Select": "Sélectionner",
            "Deselect": "Désélectionner",
            "Folders": "Dossiers",
            "Enclosing Folder": "Dossier parent",
            "Space Lens map": "Carte Space Lens",
            "The list beside the map has one row per item.": "La liste à côté de la carte contient une ligne par élément.",
            "Launch Daemon": "Démon Launch",
            "Launch Daemons": "Démons Launch",
            "Leftovers": "Résidus",
            "Local APFS snapshots & virtual disks": "Instantanés APFS locaux et disques virtuels",
            "Local LLMs": "LLM locaux",
            "Local Model Weights": "Poids de modèles locaux",
            "Local Scrubber": "Nettoyeur local",
            "Local Time Machine APFS snapshots and virtual machine disk images hidden inside System Data.": "Instantanés APFS locaux Time Machine et disques de machines virtuelles cachés dans Données système.",
            "Attachments you opened from Mail. One you edited afterwards may be saved only here, so look before you remove it.": "Pièces jointes ouvertes depuis Mail. Si vous en avez modifié une, elle n’est peut-être enregistrée qu’ici : vérifiez avant de supprimer.",
            "Local iOS backups, Mail downloads and Messages attachments.": "Sauvegardes iOS locales, téléchargements Mail et pièces jointes Messages.",
            "Local iPhone & iPad Backups": "Sauvegardes locales iPhone et iPad",
            "Local images generated during Codex sessions": "Images locales générées lors des sessions Codex",
            "Local prompt transcripts, auto-memories & generated media.": "Transcriptions locales, mémoires automatiques et médias générés.",
            "Login Item": "Élément d’ouverture",
            "Login items & orphaned launch agents": "Éléments d’ouverture et agents orphelins",
            "Login items, orphaned agents, active RAM hogs & APFS snapshots": "Ouverture, agents orphelins, processus gourmands et instantanés APFS",
            "Logins, API keys, settings.json, config.toml and CLAUDE.md/AGENTS.md rules are never touched.": "Les connexions, clés API, settings.json, config.toml et règles CLAUDE.md/AGENTS.md ne sont jamais touchés.",
            "Logs": "Journaux",
            "Looking for installers…": "Recherche d’installeurs…",
            "Looking for traces…": "Recherche de traces…",
            "Low-storage threshold:": "Seuil d’espace faible :",
            "Mac Health:": "Santé du Mac :",
            "Macintosh HD": "Macintosh HD",
            "Look through both before you remove anything: an attachment you opened and edited may be saved only here.": "Parcourez les deux avant de supprimer quoi que ce soit : une pièce jointe ouverte puis modifiée n’est peut-être enregistrée qu’ici.",
            "Malformed or broken settings file; moving it to Trash lets the app write clean defaults.": "Fichier de préférences corrompu ; le placer dans la Corbeille permet à l’app de recréer des réglages sains.",
            "Manage All Apps": "Gérer toutes les apps",
            "Managed by macOS": "Géré par macOS",
            "Managed by macOS idleassetsd; switch to a static wallpaper if disk space is tight.": "Géré par macOS idleassetsd ; passez à un fond statique si le disque est plein.",
            "Managed by your local Homebrew Caskroom; preview updates first or upgrade on demand.": "Géré par votre Homebrew Caskroom local ; prévisualisez d’abord ou mettez à jour sur demande.",
            "Map": "Carte",
            "Map My Space": "Cartographier le disque",
            "Mapping your space…": "Cartographie de votre disque…",
            "Measuring ~/Library & known macOS storage bug paths…": "Mesure de ~/Library et des emplacements de bugs de stockage macOS connus…",
            "Measuring…": "Mesure en cours…",
            "Media Squeezer": "Compresseur Média",
            "Memories & Transcripts": "Mémoires et transcriptions",
            "Memories, Sessions & Media": "Mémoires, sessions et médias",
            "Memory": "Mémoire",
            "Messages & Mail Downloaded Attachments": "Pièces jointes téléchargées de Messages et Mail",
            "Metadata & Link Scrubber": "Nettoyeur de métadonnées et liens",
            "Metadata & Links": "Métadonnées et liens",
            "Move items to macOS Trash by default (recommended)": "Placer les éléments dans la Corbeille macOS par défaut (recommandé)",
            "Move to Trash (safe removal)": "Placer dans la Corbeille (suppression sûre)",
            "Move to Trash (safer)": "Placer dans la Corbeille (plus sûr)",
            "Moved safely to macOS Trash first so you can restore it anytime.": "Déplacé d’abord dans la Corbeille macOS pour pouvoir être restauré à tout moment.",
            "My Clutter": "Encombrement",
            "Needs care": "Entretien conseillé",
            "Network": "Réseau",
            "Network Proxy": "Proxy réseau",
            "No .dmg or .pkg files in Downloads or on the Desktop.": "Aucun fichier .dmg ou .pkg dans Téléchargements ou sur le Bureau.",
            "No AI artifacts match this filter": "Aucun artefact IA ne correspond à ce filtre",
            "No Docker, OrbStack, UTM, or Parallels virtual disk images detected.": "Aucune image virtuelle Docker, OrbStack, UTM ou Parallels détectée.",
            "No browser extensions found": "Aucune extension de navigateur détectée",
            "No build folders": "Aucun dossier de build",
            "No cleanup sessions recorded yet": "Aucune session de nettoyage enregistrée",
            "No cloud storage found": "Aucun service cloud détecté",
            "No cloud storage providers found": "Aucun fournisseur cloud configuré",
            "No duplicates": "Aucun doublon",
            "No exact duplicates found — files are hashed by content": "Aucun doublon exact détecté (vérifié par contenu SHA-256)",
            "No exclusions configured": "Aucune exclusion configurée",
            "No extensions": "Aucune extension",
            "No files of 100 MB or more here": "Aucun fichier de 100 Mo ou plus ici",
            "No files untouched in over a year": "Aucun fichier inutilisé depuis plus d’un an",
            "No installer files": "Aucun fichier d’installation",
            "No installer files in Downloads or on the Desktop": "Aucun installeur dans Téléchargements ou sur le Bureau",
            "No large files": "Aucun fichier volumineux",
            "No large files over 100 MB": "Aucun fichier volumineux de plus de 100 Mo",
            "No leftovers": "Aucun résidu",
            "No leftovers — every app's files are accounted for": "Aucun résidu — tous les fichiers appartiennent à des apps installées",
            "No local APFS snapshots are currently holding space.": "Aucun instantané APFS local ne retient d’espace actuellement.",
            "No local Time Machine snapshots currently mounted on /.": "Aucun instantané local Time Machine actuellement monté sur /.",
            "No local snapshots": "Aucun instantané local",
            "No local sync caches worth clearing": "Aucun cache local de synchronisation à nettoyer",
            "No near-duplicate photo bursts found.": "Aucune rafale ou photo quasi identique trouvée.",
            "No node_modules, target, .venv, .next, or Pods folders found — click Add Developer Folder… to scan custom paths.": "Aucun dossier node_modules, target, .venv, .next ou Pods trouvé — cliquez sur Ajouter un dossier de projets… pour d’autres chemins.",
            "No node_modules, target, or .venv found.": "Aucun dossier node_modules, target ou .venv détecté.",
            "No old files": "Aucun fichier ancien",
            "No oversized unoptimized images or high-bitrate videos found in ~/Pictures, ~/Movies, Desktop, or Downloads": "Aucune image lourde ni vidéo haut débit détectée dans ~/Pictures, ~/Movies, Bureau ou Téléchargements",
            "No privacy traces left": "Aucune trace de confidentialité restante",
            "No related files outside the bundle — removing the app covers everything.": "Aucun fichier associé hors du paquet — supprimer l’app suffit.",
            "No removable applications found": "Aucune application supprimable trouvée",
            "No running processes measured": "Aucun processus en cours mesuré",
            "No similar photos": "Aucune photo similaire",
            "No startup items found": "Aucun élément de démarrage trouvé",
            "No suspicious persistence plists, proxy hijacks, or policy overrides found": "Aucun fichier plist suspect, détournement de proxy ni stratégie forcée détecté",
            "No sync cache worth clearing": "Aucun cache de synchronisation à vider",
            "No traces left": "Aucune trace restante",
            "No tracking query parameters detected.": "Aucun paramètre de pistage détecté.",
            "No visually similar photo bursts found in ~/Pictures, Desktop, or Downloads": "Aucune rafale photo similaire trouvée dans ~/Pictures, Bureau ou Téléchargements",
            "No web push sites": "Aucun site Web Push",
            "No websites are allowed to push desktop alerts": "Aucun site web n’est autorisé à envoyer des alertes bureau",
            "No websites are permitted to send desktop push alerts.": "Aucun site web n’est autorisé à envoyer des notifications.",
            "None": "Aucun",
            "Nothing has sat unopened for two months.": "Aucune application n’est restée inutilisée depuis deux mois.",
            "Nothing inside this folder was mapped.": "Aucun élément cartographié dans ce dossier.",
            "Nothing lingering in this category": "Rien à signaler dans cette catégorie",
            "Nothing over 100 MB.": "Aucun fichier de plus de 100 Mo.",
            "Nothing to clean — your Mac is already spotless.": "Rien à nettoyer — votre Mac est déjà impeccable.",
            "Nothing to wipe.": "Rien à effacer.",
            "OFFLINE BY DEFAULT · OPT-IN NETWORK": "HORS LIGNE PAR DÉFAUT · RÉSEAU OPTIONNEL",
            "Off": "Désactivé",
            "Official Appcast": "Appcast officiel",
            "Official Gemini desktop app cache": "Cache de l’application officielle Gemini",
            "Offline": "Hors ligne",
            "Old Files": "Fichiers anciens",
            "Old packaged .xcarchive build bundles; remove once distributed or backed up.": "Anciennes archives .xcarchive ; à supprimer une fois distribuées ou sauvegardées.",
            "On power adapter": "Sur secteur",
            "One scan that sweeps away system junk, developer toolchain caches, logs, and Trash bins.": "Une seule analyse pour balayer les caches système, outils de développement, journaux et Corbeilles.",
            "One-click removal": "Suppression en un clic",
            "Only Apple starts up": "Seuls les services Apple démarrent",
            "Only projects untouched for 30+ days and clean in Git are pre-selected by default.": "Seuls les projets intouchés depuis plus de 30 jours et propres dans Git sont présélectionnés.",
            "Open ClearMyMac": "Ouvrir ClearMyMac",
            "Open Photo & PDF Metadata Scrubber": "Ouvrir le nettoyeur de métadonnées photo et PDF",
            "Open Scrubber": "Ouvrir le nettoyeur",
            "Open System Settings → General → Software Update and install the pending update — macOS purges the installer automatically afterward.": "Ouvrez Réglages Système → Général → Mise à jour de logiciels et installez la mise à jour ; macOS supprimera l’installeur ensuite.",
            "Opt-In Non-App-Store Update Checker": "Vérificateur optionnel de mises à jour (hors App Store)",
            "Opt-in": "Sur option",
            "Opt-in check-only mode · zero background network activity when closed": "Mode vérification seule sur option · aucune activité réseau en arrière-plan",
            "Opt-in local Messages media archive; kept unselected by default to protect chat photos.": "Archive média locale Messages (sur option) ; décochée par défaut pour protéger vos photos.",
            "Opt-in local iOS/iPadOS backup; kept unselected by default so you only remove old device backups.": "Sauvegarde locale iOS/iPadOS sur option ; décochée par défaut pour protéger vos sauvegardes récentes.",
            "Opt-in memories, transcripts & local models": "Mémoires, transcriptions et modèles locaux sur option",
            "Opt-in update checker for non-App-Store apps (offline by default)": "Vérificateur optionnel de mises à jour hors App Store (hors ligne par défaut)",
            "Orphan leftovers from previously deleted apps": "Résidus orphelins d’applications déjà supprimées",
            "Orphaned — binary missing": "Orphelin — binaire introuvable",
            "Other": "Autres",
            "PDF Author & Producer Scrubber": "Nettoyeur d’auteur PDF",
            "Parallel git checkouts from Claude Code, Codex & Cursor.": "Copies git parallèles de Claude Code, Codex et Cursor.",
            "Paste or inspect a URL with tracking parameters…": "Collez ou inspectez une URL contenant des traceurs…",
            "Pending macOS Update Package Staged on Disk": "Paquet de mise à jour macOS en attente sur le disque",
            "Perceptual similar & burst photos": "Photos similaires et rafales (dHash perceptuel)",
            "Performance": "Performances",
            "Persistence Audit": "Audit de persistance",
            "Photo & PDF Metadata Scrubber": "Nettoyeur de métadonnées photo et PDF",
            "Photo EXIF & GPS Stripper": "Suppression EXIF et GPS photo",
            "Pixel resolution & color profiles stay intact.": "La résolution en pixels et les profils colorimétriques restent intacts.",
            "Plain-Language \"System Data\" Explainer": "Explication claire des « Données système »",
            "Plain-language breakdown of macOS System Data & known storage bugs": "Explication claire des Données système macOS et des bugs de stockage connus",
            "Play macOS sound effects on scan & cleanup completion": "Jouer les effets sonores macOS en fin d’analyse et de nettoyage",
            "Power": "Alimentation",
            "Power adapter": "Adaptateur secteur",
            "Preferences": "Préférences",
            "Preparing AI tools scan…": "Préparation de l’analyse IA…",
            "Preparing map…": "Préparation de la carte…",
            "Preparing removal…": "Préparation de la suppression…",
            "Preparing…": "Préparation…",
            "Privacy": "Confidentialité",
            "Privacy Traces": "Traces privées",
            "Privacy traces & hijacker policy audit": "Audit des traces privées et règles de détournement",
            "Protection": "Protection",
            "Pulled Ollama models in ~/.ollama/models (opt-in)": "Modèles Ollama téléchargés dans ~/.ollama/models (sur option)",
            "Quit": "Quitter",
            "Quit ClearMyMac": "Quitter ClearMyMac",
            "Quit asks apps to exit first, then force-quits stubborn ones — unsaved work may be lost.": "Quitter demande d’abord une fermeture normale puis force les apps bloquées — pensez à enregistrer votre travail.",
            "Rarely changed": "Rarement modifié",
            "Read Clipboard": "Lire le presse-papiers",
            "Read-only footprint of virtual Linux & macOS disks hidden inside ~/Library/Containers. Kept protected from automated deletion so container volumes are never wiped by accident.": "Empreinte en lecture seule des disques virtuels Linux et macOS dans ~/Library/Containers, protégée contre toute suppression accidentelle.",
            "Reading your apps…": "Analyse de vos applications…",
            "Rebuildable developer toolchain cache; source repositories and credentials remain untouched.": "Cache d’outils développeur reconstructible ; dépôts sources et identifiants restent intacts.",
            "Rebuilt automatically by Xcode on your next build; source code and project settings are untouched.": "Reconstruit automatiquement par Xcode à la prochaine compilation ; le code source reste intact.",
            "Rebuilt automatically by apps & CLIs — never logs you out.": "Recréés automatiquement par les apps et CLI — sans déconnexion.",
            "Recent": "Récent",
            "Recent Items": "Éléments récents",
            "Recent items, download history and website data apps keep about you.": "Éléments récents, historique de téléchargements et données de sites conservés localement.",
            "Reclaim gigabytes from Claude Code, ChatGPT & Codex, Gemini, Grok, AI editors, and agent git worktrees — without touching logins, API keys, or rules.": "Récupérez des gigaoctets de Claude Code, ChatGPT et Codex, Gemini, Grok, éditeurs IA et worktrees git — sans toucher aux sessions, clés API ni règles.",
            "Refresh": "Actualiser",
            "Refresh Local App List (Offline)": "Actualiser la liste locale (Hors ligne)",
            "Regenerable media preview/render cache; project files and chat histories are never touched.": "Cache d’aperçu/rendu régénérable ; projets et historiques de discussion restent intacts.",
            "Regenerable video render caches and messaging media caches.": "Caches de rendu vidéo et médias de messagerie régénérables.",
            "Release Page ↗": "Page de version ↗",
            "Remove": "Supprimer",
            "Remove All Leftovers": "Supprimer tous les résidus",
            "Remove Selected": "Supprimer la sélection",
            "Remove Startup Items": "Supprimer les éléments de démarrage",
            "Remove exclusion": "Retirer l’exclusion",
            "Remove selected items?": "Supprimer les éléments sélectionnés ?",
            "Removed apps left nothing behind.": "Les applications supprimées n’ont rien laissé derrière elles.",
            "Removing selected items…": "Suppression des éléments sélectionnés…",
            "Restore": "Restaurer",
            "Restore items still in macOS Trash, review why each item was safe, or export a plain-text log.": "Restaurez les éléments présents dans la Corbeille, vérifiez pourquoi chaque élément était sûr ou exportez le journal .txt.",
            "Restored": "Restauré",
            "Restored item back to its original path.": "Élément restauré à son emplacement d’origine.",
            "Retry": "Réessayer",
            "Reveal": "Afficher",
            "Reveal in Finder": "Afficher dans le Finder",
            "Reveals the .app bundle alongside all ~/Library caches, preferences, and containers": "Affiche le paquet .app avec tous ses caches, préférences et conteneurs ~/Library",
            "Review": "Examiner",
            "Review All": "Tout examiner",
            "Review Caches": "Examiner les caches",
            "Review Manually": "Vérifier manuellement",
            "Review Startup Items": "Examiner le démarrage",
            "Review Traces": "Examiner les traces",
            "Review Web Push Alerts": "Examiner les alertes Web Push",
            "Review in Smart Care → System Data & Backups if you already use iCloud Backup.": "Vérifiez-les dans Soin Intelligent → Données système si vous utilisez déjà la sauvegarde iCloud.",
            "Right-click to reveal or exclude": "Clic droit pour afficher ou exclure",
            "Rule-based 100% offline audit of LaunchAgents, LaunchDaemons, Browser Managed Policies, PAC Proxies, and Configuration Profiles. Every flag discloses its exact rule ID and reason.": "Audit 100 % hors ligne des LaunchAgents, LaunchDaemons, stratégies navigateur, proxys PAC et profils de configuration, avec identifiant de règle et explication.",
            "Run Smart Care": "Lancer Soin Intelligent",
            "Run two or more Smart Care scans over time to see which caches or folders grew since your previous scan.": "Lancez au moins deux analyses Soin Intelligent pour voir quels caches ou dossiers ont grossi.",
            "Runaway Crash Report Log Accumulation": "Accumulation massive de rapports de plantage",
            "Safari extensions need Full Disk Access to be listed": "L’Accès complet au disque est requis pour lister les extensions Safari",
            "Safe in Smart Care": "Sûr via Soin Intelligent",
            "Safe to Thin": "Purge sans risque",
            "Safe to clean DerivedData & old DeviceSupport in Smart Care.": "DerivedData et les anciens DeviceSupport se nettoient sans risque dans Soin Intelligent.",
            "Safe to clean via Smart Care — apps rebuild active caches automatically.": "Nettoyage sûr via Soin Intelligent — les apps recréent automatiquement leurs caches actifs.",
            "Safe to rebuild": "Reconstructible sans risque",
            "Safety & Cleanup": "Sécurité et nettoyage",
            "Sanitize & Copy Clean Link": "Nettoyer et copier le lien propre",
            "Save Clean Copies": "Enregistrer des copies propres",
            "Saved Application State": "État sauvegardé",
            "Scam browser push alert revoker": "Révocation des alertes Web Push frauduleuses",
            "Scan": "Analyser",
            "Scan Again": "Analyser à nouveau",
            "Scan Current Tool": "Analyser l’outil actuel",
            "Scan complete": "Analyse terminée",
            "Scanning AI tools & worktrees…": "Analyse des outils IA et worktrees…",
            "Scanning Photos Library…": "Analyse de la photothèque…",
            "Scans ~/Pictures, Desktop & Downloads offline. Optionally include your macOS Apple Photos Library via PhotoKit.": "Analyse ~/Pictures, Bureau et Téléchargements hors ligne. Incluez en option votre photothèque Apple via PhotoKit.",
            "Schedule & Alerts": "Planification et alertes",
            "Scheduled Preview Scans": "Analyses d’aperçu planifiées",
            "Scrub EXIF": "Nettoyer EXIF",
            "Scrub In-Place (Trash Originals)": "Nettoyer sur place (Originaux à la Corbeille)",
            "Searching related files…": "Recherche des fichiers associés…",
            "See exactly what fills your disk, folder by folder — then dig in and remove in one click.": "Visualisez exactement ce qui remplit votre disque, dossier par dossier, et nettoyez en un clic.",
            "Select 30d+ Clean Only": "Inactifs 30j+ et Git propre uniquement",
            "Select All": "Tout sélectionner",
            "Select Items": "Sélectionner des éléments",
            "Select Items to Clean": "Sélectionnez des éléments à nettoyer",
            "Select Leftovers": "Sélectionner les résidus",
            "Select Orphaned/Flagged": "Sélectionner orphelins/signalés",
            "Select Risky Only": "Sélectionner les sites à risque",
            "Select Safe": "Sélection sûre",
            "Select all": "Tout sélectionner",
            "Select apps to quit": "Sélectionnez des apps à quitter",
            "Select caches first": "Sélectionnez d’abord des caches",
            "Select items first": "Sélectionnez d’abord des éléments",
            "Select items to remove": "Sélectionnez des éléments à supprimer",
            "Select push sites first": "Sélectionnez d’abord des sites push",
            "Select snapshots to thin": "Sélectionnez des instantanés à purger",
            "Settings": "Réglages",
            "Settings & Exclusions (⌘,)": "Réglages et exclusions (⌘,)",
            "Sharpest Best Shot stays protected": "La photo la plus nette reste protégée",
            "Show Wi-Fi name": "Afficher le nom Wi-Fi",
            "Show in Finder": "Afficher dans le Finder",
            "Show or hide the sidebar (⌃⌘S)": "Afficher ou masquer la barre latérale (⌃⌘S)",
            "Shrink oversized images (ImageIO) and high-bitrate videos (hardware HEVC) 100% on-device. Every untouched original is moved to macOS Trash first and logged in Cleanup History.": "Compressez les images lourdes (ImageIO) et vidéos haut débit (HEVC matériel) 100 % en local. Chaque original intact est d’abord placé dans la Corbeille.",
            "Similar Photos": "Photos similaires",
            "Size bars at a glance": "Barres de taille en un coup d’œil",
            "Smaller items": "Petits éléments",
            "Smart Care": "Soin Intelligent",
            "Smart Care is running…": "Soin Intelligent en cours…",
            "Snapshots & VMs": "Instantanés et VM",
            "Sound effects on/off": "Activer/désactiver les effets sonores",
            "Space Lens": "Carte Disque",
            "Sparse Linux & VM disk images (such as Docker.raw, OrbStack, UTM, or Parallels) grow inside ~/Library/Containers and appear as System Data.": "Les disques virtuels Linux et VM (Docker.raw, OrbStack, UTM, Parallels) grossissent dans ~/Library/Containers et apparaissent en Données système.",
            "Speed Test": "Test de débit",
            "Squeeze": "Compresser",
            "Stale metadata": "Métadonnées obsolètes",
            "Start Over": "Recommencer",
            "Start over — back to the Space Lens start page": "Recommencer — retour à l’accueil Carte Disque",
            "Startup Items": "Éléments de démarrage",
            "Stop": "Arrêter",
            "Storage map ready to explore": "Carte de stockage prête à explorer",
            "Strip GPS coordinates, camera serials and PDF author tags locally, or clean utm_* & fbclid trackers from copied links.": "Supprimez localement coordonnées GPS, numéros de série photo et auteurs PDF, ou nettoyez utm_* et fbclid des liens copiés.",
            "Strip utm_*, fbclid, gclid & tracking tags from clipboard URL": "Supprimer utm_*, fbclid, gclid et traceurs de l’URL copiée",
            "Strips hidden tracking parameters (utm_*, fbclid, gclid, igshid, si, mc_eid, mkt_tok, ref_) locally before you share links.": "Supprime localement les paramètres de pistage (utm_*, fbclid, gclid, igshid, si, mc_eid, mkt_tok, ref_) avant le partage.",
            "Suspicious": "Suspect",
            "Suspicious path": "Chemin suspect",
            "Sweep large & old downloads, exact duplicates, stale developer build folders (node_modules, target, .venv), and similar photos.": "Balayez les fichiers lourds ou anciens, doublons exacts, dossiers de build inactifs (node_modules, target, .venv) et photos similaires.",
            "Sweeping for junk…": "Recherche de fichiers inutiles…",
            "Switch to a non-video wallpaper in System Settings → Wallpaper if you need this SSD space back permanently.": "Choisissez un fond fixe dans Réglages Système → Fond d’écran pour récupérer durablement cet espace SSD.",
            "Sync cache": "Cache de synchro",
            "Sync caches": "Caches de synchro",
            "System": "Système",
            "System Data": "Données système",
            "System Data & Backups": "Données système et sauvegardes",
            "System Default": "Par défaut du système",
            "System Junk": "Fichiers système inutiles",
            "System LaunchAgent": "LaunchAgent système",
            "System LaunchDaemon": "LaunchDaemon système",
            "System caches & Trash bins": "Caches système et Corbeilles",
            "Temporary application cache; macOS and apps regenerate needed cache files automatically.": "Cache applicatif temporaire ; macOS et les apps régénèrent automatiquement les fichiers nécessaires.",
            "Temporary thumbnails, web caches, and diagnostic logs stored in ~/Library/Caches and ~/Library/Logs. macOS counts all of ~/Library inside System Data.": "Miniatures temporaires, caches web et journaux stockés dans ~/Library/Caches et ~/Library/Logs, comptabilisés par macOS dans Données système.",
            "Test Again": "Tester à nouveau",
            "Testing…": "Test en cours…",
            "The app and its traces are gone.": "L’application et ses traces ont été supprimées.",
            "Thin older snapshots safely in Performance → Snapshots & VMs.": "Purgez les anciens instantanés sans risque dans Performances → Instantanés et VM.",
            "Tick apps to uninstall several at once · expand one to review its related files": "Cochez des apps pour les désinstaller ensemble · dépliez-en une pour voir ses fichiers",
            "Tools": "Outils",
            "Transcodes high-bitrate video on-device to hardware HEVC and moves the original to macOS Trash first.": "Transcode la vidéo en HEVC matériel sur l’appareil et place d’abord l’original dans la Corbeille.",
            "Translations for languages you don't use.": "Traductions pour les langues que vous n’utilisez pas.",
            "Trash Bins": "Corbeilles",
            "Try Again": "Réessayer",
            "Uncommitted edits": "Modifications non validées",
            "Uncommitted git edits": "Modifs Git non validées",
            "Uninstall": "Désinstaller",
            "Uninstall Selected": "Désinstaller la sélection",
            "Uninstall apps cleanly together with hidden ~/Library preferences, caches, and containers.": "Désinstallez proprement vos applications avec leurs préférences, caches et conteneurs cachés dans ~/Library.",
            "Uninstall apps or drop any .app to inspect leftovers": "Désinstallez des apps ou déposez une .app pour voir ses résidus",
            "Unsigned": "Non signé",
            "Unused apps": "Apps inutilisées",
            "Updates (Opt-In)": "Mises à jour (Optionnel)",
            "Upgrade Cask": "Mettre à jour le Cask",
            "Uptime": "Disponibilité",
            "Use Applications → Leftovers and AI Tools to remove orphaned data safely.": "Utilisez Applications → Résidus et Outils IA pour nettoyer les données orphelines sans risque.",
            "User LaunchAgent": "LaunchAgent utilisateur",
            "VM & Sandboxes": "VM et bacs à sable",
            "Versioned Electron V8 snapshots & downloaded extension packages": "Instantanés Electron V8 et paquets d’extensions téléchargés",
            "Videos, archives, and photos received in Messages or opened in Mail are cached inside ~/Library.": "Les vidéos, archives et photos reçues dans Messages ou ouvertes dans Mail sont mises en cache dans ~/Library.",
            "Web Push Alerts": "Alertes Web Push",
            "Web push alerts, privacy traces, extensions & EXIF/link scrubber": "Alertes Web Push, audit de persistance, traces, extensions et nettoyeur EXIF/URL",
            "Websites permitted to send desktop notifications across Safari, Chrome, Brave, Edge, Arc and Firefox.": "Sites autorisés à envoyer des notifications dans Safari, Chrome, Brave, Edge, Arc et Firefox.",
            "Weekly": "Hebdomadaire",
            "What Changed Since Last Scan": "Évolution depuis la dernière analyse",
            "Why safe: SHA-256 content-verified copies — one original copy is always preserved.": "Pourquoi c’est sûr : copies vérifiées par empreinte SHA-256 — un exemplaire original est toujours conservé.",
            "Wi-Fi": "Wi-Fi",
            "Wipe Clipboard": "Vider le presse-papiers",
            "Working…": "Traitement en cours…",
            "Xcode, Simulators & Device Symbols": "Xcode, simulateurs et symboles d’appareils",
            "Xcode, SwiftPM, npm, pnpm, Cargo, Gradle & uv": "Xcode, SwiftPM, npm, pnpm, Cargo, Gradle et uv",
            "Your Mac has breathing room again.": "Votre Mac respire à nouveau.",
            "Your browsers run without add-ons.": "Vos navigateurs fonctionnent sans extensions.",
            "Your heaviest apps": "Vos applications les plus lourdes",
            "Your space map has been updated.": "Votre carte d’espace a été mise à jour.",
            "all categories": "toutes les catégories",
            "allowed to send browser desktop push alerts": "autorisés à envoyer des notifications push bureau",
            "app starts with your Mac": "app démarre avec votre Mac",
            "apps not opened in over 2 months": "apps non ouvertes depuis plus de 2 mois",
            "apps start with your Mac": "apps démarrent avec votre Mac",
            "apps you can manage": "applications gérables",
            "apps, largest first": "apps, des plus lourdes aux plus légères",
            "click to go back": "cliquer pour revenir",
            "estimated savings from on-device ImageIO & hardware HEVC compression": "gain estimé via compression locale ImageIO et HEVC matériel",
            "extensions installed across your browsers · click to remove": "extensions installées dans vos navigateurs · cochez pour supprimer",
            "found": "détectés",
            "hover a slice": "survolez une tranche",
            "iCloud Drive Sync Metadata Bloat": "Base de synchronisation iCloud Drive surdimensionnée",
            "iCloud Drive, Dropbox, Google Drive & OneDrive caches": "Caches locaux iCloud Drive, Dropbox, Google Drive et OneDrive",
            "iCloud Drive, Dropbox, Google Drive and OneDrive aren't set up on this Mac.": "iCloud Drive, Dropbox, Google Drive et OneDrive ne sont pas configurés sur ce Mac.",
            "iCloud's background sync daemon (bird) has accumulated an oversized local session database.": "Le démon de synchronisation iCloud (bird) a accumulé une base de session locale volumineuse.",
            "in AI tools & agents": "dans les outils et agents IA",
            "in Macintosh HD": "sur Macintosh HD",
            "in files over 100 MB": "dans les fichiers de plus de 100 Mo",
            "in files untouched for 365+ days": "dans les fichiers non ouverts depuis plus de 365 jours",
            "in installer files (Downloads and Desktop)": "dans les fichiers d’installation (Téléchargements et Bureau)",
            "in leftovers from uninstalled apps": "dans les résidus d’applications désinstallées",
            "in rebuildable node_modules, target, .venv, .next & Pods folders": "dans les dossiers reconstructibles node_modules, target, .venv, .next et Pods",
            "in visually similar burst & near-duplicate photos (64-bit dHash)": "dans les rafales et photos visuellement similaires (dHash 64 bits)",
            "in your home folder": "dans votre dossier départ",
            "kept": "conservé",
            "macOS downloads 4K live wallpaper videos into /Library/Application Support/com.apple.idleassetsd/Customer and counts them as System Data.": "macOS télécharge des vidéos 4K de fonds animés dans /Library/Application Support/com.apple.idleassetsd/Customer sous Données système.",
            "macOS groups caches, developer runtimes, VM disks, iOS backups, and APFS snapshots into one grey bar. Here is what is inside yours.": "macOS regroupe caches, outils développeur, disques VM, sauvegardes iOS et instantanés APFS dans une seule barre grise. Voici ce qu’elle contient chez vous.",
            "macOS idleassetsd has cached multiple gigabytes of 4K aerial screen-saver videos under System Data.": "Le service macOS idleassetsd a mis en cache plusieurs gigaoctets de vidéos aériennes 4K dans Données système.",
            "macOS keeps hourly APFS point-in-time snapshots on your internal SSD even when your backup drive isn't plugged in, preventing deleted files from freeing disk blocks immediately.": "macOS conserve des instantanés horaires APFS sur le SSD interne même sans disque externe branché, retardant la libération d’espace.",
            "macOS shares Wi-Fi names only with apps allowed to use Location": "macOS ne partage le nom Wi-Fi qu’avec les apps autorisées à utiliser Localisation",
            "no sync caches need clearing": "aucun cache de synchronisation à nettoyer",
            "of cloud files on this Mac": "de fichiers cloud sur ce Mac",
            "of clutter found": "d’encombrement détecté",
            "of junk found": "de fichiers inutiles détectés",
            "offline rule-based audit across LaunchAgents, Daemons, browser policies & PAC proxies": "audit 100 % hors ligne des LaunchAgents, Daemons, stratégies navigateur et proxys PAC",
            "privacy trace found": "trace privée détectée",
            "privacy traces found": "traces privées détectées",
            "removable apps": "apps supprimables",
            "removed": "supprimé",
            "retrievable privacy traces on this Mac": "traces de confidentialité présentes sur ce Mac",
            "running processes": "processus actifs",
            "startup items": "éléments de démarrage",
            "strip photo GPS/EXIF, PDF author history, and URL tracking tags 100% offline": "supprimez GPS/EXIF photo, auteurs PDF et traceurs d’URL 100 % hors ligne",
            "suspicious push alert site": "site suspect d’alertes push",
            "suspicious push alert sites": "sites suspects d’alertes push",
            "updates found · check-only by default": "mises à jour trouvées · vérification seule par défaut",
            "wasted by exact duplicate copies": "occupés par des copies identiques",
            "~/.grok/cache (preserves auth.json & config.toml)": "~/.grok/cache (conserve auth.json et config.toml)"
        ],
        .ja: [
            "action.clean": "クリーン",
            "action.review": "確認",
            "action.scan": "スキャン",
            "action.startOver": "やり直す",
            "badge.offlineByDefault": "既定で完全オフライン・通信は任意のみ",
            "nav.aiTools": "AIツール",
            "nav.applications": "アプリケーション",
            "nav.assistant": "アシスタント",
            "nav.cloudCleanup": "クラウド整理",
            "nav.myClutter": "不要ファイル",
            "nav.performance": "パフォーマンス",
            "nav.protection": "プロテクション",
            "nav.settings": "設定",
            "nav.smartCare": "スマートケア",
            "nav.spaceLens": "スペースレンズ",
            "settings.exclusions": "除外リスト",
            "settings.finderQuickActions": "Finderクイックアクションを有効化（スペースレンズ／アンインストール）",
            "settings.general": "一般",
            "settings.language": "表示言語",
            "settings.optInUpdater": "任意のアプリ更新チェッカーを有効化（「確認」クリック時のみ通信）",
            "settings.schedule": "スケジュールと通知",
            "top.history": "履歴",
            "top.systemData": "システムデータ",
            "4K Aerial Wallpaper Video Cache Bloat": "4K空撮壁紙動画キャッシュの肥大化",
            "4K Aerial Wallpapers & Screen Savers": "4K空撮壁紙＆スクリーンセーバー動画",
            "A background process appears to be crash-looping and writing gigabytes of crash dumps into DiagnosticReports.": "バックグラウンドプロセスがクラッシュを繰り返し、DiagnosticReportsに大量のログを書き込んでいます。",
            "A downloaded macOS Software Update installer is sitting in /Library/Updates.": "ダウンロード済みのmacOSアップデートが /Library/Updates に保持されています。",
            "A restart may help": "再起動をおすすめします",
            "AI Editors": "AIエディタ",
            "Coding Agents": "コーディングエージェント",
            "AI Tools": "AIツール",
            "AI Tools & Worktrees": "AIツールとワークツリー",
            "Active": "アクティブ",
            "Active today": "本日更新",
            "Add Developer Folder…": "開発フォルダを追加…",
            "Add to Exclusions": "除外リストに追加",
            "Add-ons can read the pages you visit. Remove the ones you don't recognise.": "拡張機能は閲覧ページを読み取れる場合があります。身に覚えのないものは削除しましょう。",
            "Add…": "追加…",
            "Agent Git Worktrees": "エージェントGitワークツリー",
            "Agent Worktrees": "エージェントWorktree",
            "Agent git worktrees & VM sandboxes": "エージェントのGitワークツリーとVMサンドボックス",
            "Alert when free SSD space drops below threshold": "SSDの空き容量がしきい値を下回ったら通知する",
            "All": "すべて",
            "All AI Artifacts": "すべてのAI項目",
            "All Categories": "全カテゴリ",
            "All Junk": "すべての不要データ",
            "All Tools": "全ツール",
            "All apps": "すべてのアプリ",
            "All cleanup scanners run 100% offline. Headless CLI: ClearMyMac --cli --dry-run --json": "すべてのクリーンスキャナは100%オフライン動作。CLI: ClearMyMac --cli --dry-run --json",
            "All other ClearMyMac scanners remain 100% offline. Nothing is ever downloaded or installed automatically.": "他のすべてのスキャナは100%オフラインのまま動作します。自動ダウンロードや自動インストールは一切行われません。",
            "Allow Opt-In Network Update Checks (Appcast XML Feeds & Homebrew Casks)": "任意のネットワーク更新確認を許可（Appcast XMLフィードとHomebrew Cask）",
            "Allowed": "許可済み",
            "Almost done…": "まもなく完了…",
            "Already lean": "最適化済み",
            "App Databases & Sandboxed Containers": "アプリデータとサンドボックスコンテナ",
            "App Languages": "不要な言語ファイル",
            "App Updates (Opt-In)": "アプリ更新（任意通信）",
            "App data": "アプリデータ",
            "App settings, offline databases, AI model weights, and leftover folders from uninstalled apps in ~/Library/Application Support & Containers.": "アプリ設定、オフラインDB、ローカルAIモデル、削除済みアプリの残存フォルダ（Application Support／Containers）。",
            "Apple system items stay protected — orphaned & unsigned third-party agents are highlighted.": "Apple標準項目は保護され、孤立・未署名のサードパーティ項目が強調表示されます。",
            "Application Caches & Diagnostic Logs": "アプリキャッシュと診断ログ",
            "Application Support": "Application Support",
            "Applications": "アプリケーション",
            "Assistant": "アシスタント",
            "Audit launch persistence, spot orphaned agents, free up RAM, and unmask APFS snapshots & VM disks.": "ログイン項目や孤立エージェントの点検、メモリを圧迫するアプリの終了、ローカルAPFSスナップショットやVM仮想ディスクの可視化を行います。",
            "Automatic backup saved before revoking browser push permissions.": "Webプッシュ権限を取り消す前にブラウザ設定のバックアップを自動保存します。",
            "Back to Map": "マップに戻る",
            "Back to overview": "概要に戻る",
            "Back to the start page": "開始画面に戻る",
            "Battery": "バッテリー",
            "Best Shot · Kept": "ベストショット・保護",
            "Block rogue browser push alerts, wipe digital traces, and scrub hidden file & link trackers.": "悪質なブラウザWebプッシュ通知の遮断、オフライン永続化監査、履歴消去、写真EXIF／PDFメタデータやURL追跡タグの除去を行います。",
            "Broken Preferences": "破損した設定ファイル",
            "Browser & app leftovers": "ブラウザとアプリの残存キャッシュ",
            "Browser Extensions": "ブラウザ拡張機能",
            "Browser Policy": "ブラウザ強制ポリシー",
            "Build caches, DerivedData and old simulators.": "ビルドキャッシュ、DerivedData、古いシミュレータ。",
            "CPU": "CPU",
            "Cache/Temp": "キャッシュ／一時",
            "Cached debug symbols and simulator caches; Xcode re-downloads them on demand when a device connects.": "デバッグシンボルとシミュレータキャッシュです。デバイス接続時にXcodeが必要に応じて再取得します。",
            "Cached local preview & simulator bundles": "ローカルプレビューおよびシミュレータのキャッシュバンドル",
            "Cached weights & datasets in ~/.cache/huggingface/hub (opt-in)": "~/.cache/huggingface/hub 内のモデル重みとデータセット（任意）",
            "Caches": "キャッシュ",
            "Caches & Logs": "キャッシュとログ",
            "Caches, Logs & Sandboxes": "キャッシュ・ログ・サンドボックス",
            "Caches, logs and temp files apps rebuild on their own.": "アプリが自動的に再生成するキャッシュ・ログ・一時ファイル。",
            "Caches, logs, Trash & dev toolchains ready to scan": "キャッシュ・ログ・ゴミ箱・開発ツールをすぐスキャン可能",
            "Cancel": "キャンセル",
            "Charging…": "充電中…",
            "Check Without Installing": "インストールせず更新確認",
            "Check-only by default via the app's official HTTPS release feed; nothing installs automatically.": "公式HTTPS配信フィードで最新バージョンを確認するのみで、自動インストールは行いません。",
            "Checking app usage…": "アプリの使用状況を確認中…",
            "Checking cloud storage…": "クラウドストレージを確認中…",
            "Checking what slows you down…": "パフォーマンスを診断中…",
            "Checking…": "確認中…",
            "Choose Files…": "ファイルを選択…",
            "Claude Code, Codex, Gemini, Grok & agent worktrees": "Claude Code・Codex・Gemini・GrokとGitワークツリー",
            "Claude, ChatGPT, Codex, Gemini & Grok caches": "Claude・ChatGPT・Codex・Gemini・Grokのキャッシュ",
            "Clean": "クリーン",
            "Clean Copied Link": "コピーしたURLを浄化",
            "Clean Logs in Smart Care and check Performance → Startup Items for orphaned LaunchAgents.": "スマートケアでログを削除し、「パフォーマンス → 起動項目」で孤立したLaunchAgentがないか確認してください。",
            "Clean selected AI tool items?": "選択したAIツール項目をクリーンしますか？",
            "Clean — no embedded GPS/EXIF/author tags detected": "クリーン — GPS／EXIF／作成者メタデータは含まれていません",
            "Cleaned caches, leftovers, and compressed originals move to Trash first and are logged in Cleanup History for 1-click restore.": "削除したキャッシュ・残存データ・圧縮前の元ファイルはまずゴミ箱へ移動し、履歴から1クリックで復元できます。",
            "Cleaning selected AI artifacts…": "選択したAIデータをクリーン中…",
            "Cleaning up…": "クリーンアップ中…",
            "Cleanup History & Storage Trends": "クリーン履歴とストレージ推移",
            "Cleanup history, 1-click Trash restore & storage growth trends": "クリーン履歴、ゴミ箱からの1クリック復元、容量推移",
            "Clear All": "すべてクリア",
            "Clear List": "リストをクリア",
            "Clear Selection": "選択をクリア",
            "Click Add… or right-click any item in a scan list to exclude it.": "「追加…」をクリックするか、スキャン結果の項目を右クリックして除外できます。",
            "Click Refresh Local App List (Offline) or Check Without Installing": "「ローカルアプリ一覧を更新」または「インストールせず更新確認」をクリック",
            "Click a slice or a folder to go inside · click the centre to go back": "スライスまたはフォルダをクリックして開く・中央クリックで戻る",
            "Clipboard Tracking-Link Sanitizer": "クリップボード追跡リンク除去",
            "Clipboard URL Tracker Cleaner": "クリップボード追跡URLクリーナー",
            "Clipboard already clean": "追跡タグはありません",
            "Clipboard cleared.": "クリップボードを消去しました。",
            "Clipboard runs 100% offline — nothing leaves your Mac.": "クリップボード処理は100%オフライン — 外部送信は一切ありません。",
            "Cloud Cleanup": "クラウド整理",
            "Compiled bundler output recreated on next build; source components and configs stay untouched.": "次回ビルド時に再生成されるバンドル出力です。ソースコードと設定ファイルは保護されます。",
            "Compiled target artifacts recreated by cargo build or mvn package; source code is untouched.": "cargo build や mvn package で再生成されるビルド成果物です。ソースコードは保護されます。",
            "Complete app + ~/Library leftover removal": "アプリ本体と~/Library残存データの一括削除",
            "Compresses image on-device via Apple ImageIO and moves the untouched original to macOS Trash first for 1-click restore.": "Apple ImageIOでオンデバイス圧縮し、元の無加工画像は1クリック復元できるよう先にゴミ箱へ移動します。",
            "Configuration Profile": "構成プロファイル",
            "Container & VM disk images are read-only insights so active volumes stay safe.": "コンテナとVM仮想ディスクは安全な読み取り専用表示です。",
            "Container & Virtual Machine Disk Images": "コンテナ＆仮想マシンディスクイメージ",
            "Container & Virtual Machine Disks": "コンテナと仮想マシンの仮想ディスク",
            "Containers": "コンテナ",
            "Cookies & Website Data": "CookieとWebサイトデータ",
            "Copy Path": "パスをコピー",
            "Corrupt settings files and dead symlinks.": "破損したplist設定ファイルとリンク切れシンボリックリンク。",
            "Creative & Messaging Caches": "制作・メッセージアプリのキャッシュ",
            "Daily": "毎日",
            "Delete Local Snapshots": "ローカルスナップショットを削除",
            "Dependency tree recreated anytime via npm, pnpm, yarn, or bun install; package.json & lockfiles stay untouched.": "npm／pnpm／yarn／bun install でいつでも再構築可能。package.json とロックファイルは保護されます。",
            "DerivedData, iOS/watchOS simulator runtimes, and device debug symbols in ~/Library/Developer — often the #1 hidden culprit behind 50–200 GB System Data on developer Macs.": "~/Library/Developer 内のDerivedData・シミュレータ・デバッグシンボル。開発者のMacでシステムデータが50〜200 GBに膨らむ最大の原因です。",
            "Deselect All": "選択を解除",
            "Deselect Shown": "表示中の選択を解除",
            "Deselect all": "選択を解除",
            "Desktop Codex app cache & update bundles": "デスクトップ版Codexアプリのキャッシュと更新バンドル",
            "Detect ~/Library leftovers when an app is moved to Trash": "アプリがゴミ箱に入れられた際 ~/Library の残存データを自動検出",
            "Dev Build Folders": "開発ビルドフォルダ",
            "Dev project purge (node_modules, target, .venv)": "開発ビルドフォルダ整理 (node_modules, target, .venv)",
            "Development Junk": "開発ツールキャッシュ",
            "Diagnostic and crash log history; apps create fresh log files automatically when needed.": "過去の診断・クラッシュログです。必要に応じて新しいログが自動作成されます。",
            "Diagnostic logs & crash reports": "診断ログとクラッシュレポート",
            "Digging through your files…": "ファイルを検査中…",
            "Disk": "ディスク",
            "Do NOT delete session/db manually while syncing — let iCloud finish syncing or toggle Optimize Mac Storage in System Settings → Apple Account → iCloud.": "同期中に session/db を手動削除しないでください。同期完了を待つか、「システム設定 → Apple Account → iCloud」でMacストレージを最適化を確認してください。",
            "Done": "完了",
            "Downloaded HuggingFace, Ollama & LM Studio model weights.": "HuggingFace・Ollama・LM Studioのダウンロード済みモデル重み。",
            "Downloaded package archive cache; package managers fetch needed versions again automatically.": "ダウンロード済みパッケージのキャッシュです。必要時にパッケージマネージャが再取得します。",
            "Downloads History": "ダウンロード履歴",
            "Drag & drop any .app onto this window to inspect instantly": ".appをウィンドウにドラッグ＆ドロップして即座に検査",
            "Drop Application to Inspect & Uninstall": "アプリをドロップして調査・アンインストール",
            "Drop JPEG, PNG, HEIC, TIFF, WebP, or PDF files to strip GPS coordinates, camera serials, device maker notes, and PDF author/creator history.": "JPEG・PNG・HEIC・TIFF・WebP・PDFをドロップして、GPS座標・カメラシリアル・PDF作成者履歴を除去します。",
            "Drop photos or PDFs here, or click Choose Files…": "写真やPDFをここにドロップ、または「ファイルを選択…」をクリック",
            "Duplicates": "重複ファイル",
            "EXIF / PDF metadata & tracking-link scrubber": "EXIF／PDFメタデータと追跡URLのクリーナー",
            "Enable Finder Quick Actions (Space Lens & Uninstall)": "Finderクイックアクションを有効化（スペースレンズ／アンインストール）",
            "Enable Opt-In App Update Checker (uses network only on Check)": "任意のアプリ更新チェッカーを有効化（「確認」クリック時のみ通信）",
            "Estimating…": "計算中…",
            "Ethernet": "Ethernet",
            "Every Smart Care, AI Tools, Clutter, or CLI cleanup session appears here with paths, safety reasons, and 1-click Trash restore.": "スマートケア・AIツール・不要ファイル・CLIでの全クリーン履歴が保存され、パスと安全理由の確認および1クリック復元が可能です。",
            "Every app is in use": "すべてのアプリが使用されています",
            "Every file is one of a kind.": "重複しているファイルはありません。",
            "Everything goes to the Trash, so you can still restore it.": "すべてゴミ箱へ移動するため、後から復元できます。",
            "Everything was touched this year.": "すべてのファイルが1年以内に使用されています。",
            "Exact SHA-256 duplicates & large downloads": "SHA-256完全重複ファイルと大容量ファイル",
            "Excellent": "良好（最高）",
            "Exclude": "除外",
            "Excluded Paths & Applications": "除外パスと除外アプリ",
            "Exclusions": "除外リスト",
            "Explain System Data": "システムデータを解説",
            "Export Log (.txt)": "ログを書き出す (.txt)",
            "Fair": "普通",
            "Files already sitting in your Trash.": "すでにゴミ箱に入っているファイル。",
            "Files are deleted permanently. This cannot be undone.": "ファイルは完全に削除され、元に戻せません。",
            "Files outside the app bundle (matched by bundle id + name)": "アプリバンドル外の関連ファイル（バンドルIDと名前で照合）",
            "Files you previously moved to the Trash bin.": "すでにゴミ箱へ移動済みのファイルです。",
            "Filter AI artifacts…": "AI項目を絞り込む…",
            "Filter apps…": "アプリを絞り込む…",
            "Filter items…": "項目を絞り込む…",
            "Filter leftovers…": "残存項目を絞り込む…",
            "Finder Integration, Sentinel & Interface": "Finder連携・ゴミ箱モニター・インターフェース",
            "Folder-by-folder map": "フォルダ階層マップ",
            "Forgotten .dmg & .pkg installers": "置きっぱなしの .dmg／.pkg インストーラ",
            "Free Up": "解放",
            "Freeing cloud cache…": "クラウドキャッシュを解放中…",
            "Freeing…": "解放中…",
            "Full device backups created by Finder live in ~/Library/Application Support/MobileSync/Backup under System Data.": "Finderで作成したiPhone／iPadの完全バックアップは MobileSync/Backup 内に保存され、システムデータに含まれます。",
            "General": "一般",
            "Good": "良好",
            "Grant Full Disk Access to also audit Safari notification permissions.": "Safariの通知権限も監査するには「フルディスクアクセス」を許可してください。",
            "Group Containers": "グループコンテナ",
            "Headless Cowork VM image; recreated on demand if Cowork runs": "ヘッドレスCowork VMイメージ（必要時に自動再生成）",
            "Heaviest apps": "大容量アプリ",
            "Heaviest right now": "現在メモリ使用量が多いプロセス",
            "Heavy Consumers": "高負荷プロセス",
            "Heavy apps & memory hogs": "メモリ大量消費プロセスの整理",
            "High Risk": "高リスク",
            "History": "履歴",
            "Home": "ホーム",
            "Home Folder": "ホームフォルダ",
            "Homebrew Cask": "Homebrew Cask",
            "In Downloads, Documents, Desktop and your media folders · nothing is selected until you choose": "ダウンロード、書類、デスクトップ、メディアフォルダ内・確認するまで勝手に削除されません",
            "Include": "含める",
            "Include Apple Photos Library": "Apple「写真」ライブラリも含める",
            "Info": "情報",
            "Inspect Leftovers": "残存ファイルを確認",
            "Installers": "インストーラ",
            "Installs a lightweight user LaunchAgent that runs Smart Care in preview-only mode (--dry-run) and posts a local macOS summary notification. It never deletes files automatically.": "ユーザーLaunchAgentでスマートケアをプレビュー専用（--dry-run）実行し、回収可能容量を通知します。自動削除は一切行いません。",
            "Interactive visual map of folders filling your drive": "ディスクを占めるフォルダのインタラクティブ空間マップ",
            "Interface Language": "表示言語",
            "Isolated Python virtual environment recreated from pyproject.toml or requirements.txt.": "pyproject.toml や requirements.txt から再作成できるPython仮想環境です。",
            "Items already in the Trash are deleted permanently.": "すでにゴミ箱にある項目は完全に削除されます。",
            "Empty the Trash when you are ready to get this space back.": "この容量を空けるには、準備ができたらゴミ箱を空にしてください。",
            "Items are deleted permanently. This cannot be undone.": "項目は完全に削除されます。この操作は取り消せません。",
            "Items are moved to the Trash & logged in History so you can restore them in 1 click.": "項目はゴミ箱へ移動し履歴に記録されるため、1クリックで復元可能です。",
            "Items are moved to the Trash so you can restore them if needed.": "項目はゴミ箱へ移動するため、必要に応じて復元できます。",
            "Items are moved to the Trash — you can still restore them.": "項目はゴミ箱へ移動するため、後からいつでも復元できます。",
            "Items inside these folders or app bundles are hidden from cleanup scans.": "これらのフォルダやアプリ内の項目はスキャン対象から除外されます。",
            "Keep cloud storage light on disk without touching what's synced.": "クラウド上の同期ファイルを一切傷つけずに、Mac内のローカル同期キャッシュだけを軽量化します。",
            "Kept protected from automated deletion; prune unused images inside Docker/OrbStack.": "自動削除から保護されています。不要イメージはDocker／OrbStack内で整理してください。",
            "Large": "大容量",
            "Large Files": "大容量ファイル",
            "Large, old, and duplicate files in your home folders": "大容量・古いファイル・重複・開発ビルドフォルダ・類似写真",
            "Launch Agent": "Launchエージェント",
            "Launch Agents": "Launchエージェント",
            "User Data & Settings": "ユーザーデータと設定",
            "Selected": "選択済み",
            "Not selected": "未選択",
            "Select": "選択",
            "Deselect": "選択解除",
            "Folders": "フォルダ",
            "Enclosing Folder": "親フォルダ",
            "Space Lens map": "Space Lens マップ",
            "The list beside the map has one row per item.": "マップの横のリストには項目ごとに1行あります。",
            "Launch Daemon": "Launchデーモン",
            "Launch Daemons": "Launchデーモン",
            "Leftovers": "残存ファイル",
            "Local APFS snapshots & virtual disks": "ローカルAPFSスナップショットと仮想ディスク",
            "Local LLMs": "ローカルLLM",
            "Local Model Weights": "ローカルモデル重み",
            "Local Scrubber": "ローカルクリーナー",
            "Local Time Machine APFS snapshots and virtual machine disk images hidden inside System Data.": "「システムデータ」内に隠れているローカルTime Machineスナップショットと仮想マシンディスク。",
            "Attachments you opened from Mail. One you edited afterwards may be saved only here, so look before you remove it.": "メールから開いた添付ファイルです。その後に編集したものはここにしか保存されていないことがあるので、削除する前に確認してください。",
            "Local iOS backups, Mail downloads and Messages attachments.": "ローカルiOSバックアップ、メールのダウンロード、メッセージ添付ファイル。",
            "Local iPhone & iPad Backups": "iPhone／iPadのローカルバックアップ",
            "Local images generated during Codex sessions": "Codexセッション中に生成されたローカル画像",
            "Local prompt transcripts, auto-memories & generated media.": "ローカルの会話ログ、自動メモリ、生成画像データ。",
            "Login Item": "ログイン項目",
            "Login items & orphaned launch agents": "ログイン項目と孤立LaunchAgent",
            "Login items, orphaned agents, active RAM hogs & APFS snapshots": "起動項目・孤立エージェント・メモリ消費アプリ・APFSスナップショット",
            "Logins, API keys, settings.json, config.toml and CLAUDE.md/AGENTS.md rules are never touched.": "ログイン情報、APIキー、settings.json、config.toml、CLAUDE.md／AGENTS.mdルールは一切変更されません。",
            "Logs": "ログ",
            "Looking for installers…": "インストーラを検索中…",
            "Looking for traces…": "プライバシー履歴を検査中…",
            "Low-storage threshold:": "空き容量のしきい値:",
            "Mac Health:": "Macの状態:",
            "Macintosh HD": "Macintosh HD",
            "Look through both before you remove anything: an attachment you opened and edited may be saved only here.": "削除する前に両方を確認してください。開いて編集した添付ファイルは、ここにしか保存されていないことがあります。",
            "Malformed or broken settings file; moving it to Trash lets the app write clean defaults.": "破損した設定ファイルです。ゴミ箱へ移すとアプリが正常な初期設定を再作成します。",
            "Manage All Apps": "すべてのアプリを管理",
            "Managed by macOS": "macOSが自動管理",
            "Managed by macOS idleassetsd; switch to a static wallpaper if disk space is tight.": "macOSのidleassetsdが管理しています。容量不足時は静止画の壁紙に切り替えると解放されます。",
            "Managed by your local Homebrew Caskroom; preview updates first or upgrade on demand.": "ローカルのHomebrew Caskで管理されています。更新を確認してから任意でアップグレードできます。",
            "Map": "マップ",
            "Map My Space": "ディスクを解析",
            "Mapping your space…": "ディスク空間を解析中…",
            "Measuring ~/Library & known macOS storage bug paths…": "~/Library と既知のmacOSストレージ肥大化パスを計測中…",
            "Measuring…": "計測中…",
            "Media Squeezer": "メディア圧縮",
            "Memories & Transcripts": "メモリと会話履歴",
            "Memories, Sessions & Media": "メモリ・会話ログ・生成メディア",
            "Memory": "メモリ",
            "Messages & Mail Downloaded Attachments": "メッセージとメールのダウンロード済み添付ファイル",
            "Metadata & Link Scrubber": "メタデータ＆URLクリーナー",
            "Metadata & Links": "メタデータとURL",
            "Move items to macOS Trash by default (recommended)": "既定で項目をmacOSのゴミ箱へ移動する（推奨）",
            "Move to Trash (safe removal)": "ゴミ箱に入れる（安全な削除）",
            "Move to Trash (safer)": "ゴミ箱に入れる（安全）",
            "Moved safely to macOS Trash first so you can restore it anytime.": "まずmacOSのゴミ箱へ安全に移動するため、いつでも元に戻せます。",
            "My Clutter": "不要ファイル",
            "Needs care": "整理を推奨",
            "Network": "ネットワーク",
            "Network Proxy": "ネットワークプロキシ",
            "No .dmg or .pkg files in Downloads or on the Desktop.": "ダウンロードとデスクトップに .dmg／.pkg はありません。",
            "No AI artifacts match this filter": "条件に一致するAI項目はありません",
            "No Docker, OrbStack, UTM, or Parallels virtual disk images detected.": "Docker・OrbStack・UTM・Parallelsの仮想ディスクは検出されませんでした。",
            "No browser extensions found": "ブラウザ拡張機能は見つかりませんでした",
            "No build folders": "ビルドフォルダなし",
            "No cleanup sessions recorded yet": "クリーン履歴はまだありません",
            "No cloud storage found": "クラウドストレージが見つかりません",
            "No cloud storage providers found": "設定済みのクラウドプロバイダはありません",
            "No duplicates": "重複ファイルなし",
            "No exact duplicates found — files are hashed by content": "完全一致する重複ファイルはありません（SHA-256内容照合済み）",
            "No exclusions configured": "除外項目は設定されていません",
            "No extensions": "拡張機能なし",
            "No files of 100 MB or more here": "100 MB以上のファイルはありません",
            "No files untouched in over a year": "1年以上未使用のファイルはありません",
            "No installer files": "インストーラなし",
            "No installer files in Downloads or on the Desktop": "ダウンロードやデスクトップにインストーラはありません",
            "No large files": "大容量ファイルなし",
            "No large files over 100 MB": "100 MB以上の大容量ファイルはありません",
            "No leftovers": "残存ファイルなし",
            "No leftovers — every app's files are accounted for": "残存ファイルなし — すべて現在のアプリに紐付いています",
            "No local APFS snapshots are currently holding space.": "現在スペースを保持しているローカルAPFSスナップショットはありません。",
            "No local Time Machine snapshots currently mounted on /.": "現在 / にマウントされているローカルTime Machineスナップショットはありません。",
            "No local snapshots": "ローカルスナップショットなし",
            "No local sync caches worth clearing": "クリーン対象のローカル同期キャッシュはありません",
            "No near-duplicate photo bursts found.": "類似した連写写真は見つかりませんでした。",
            "No node_modules, target, .venv, .next, or Pods folders found — click Add Developer Folder… to scan custom paths.": "node_modules・target・.venv・.next・Pods は見つかりませんでした。「開発フォルダを追加…」で任意の場所を検査できます。",
            "No node_modules, target, or .venv found.": "node_modules、target、.venv は見つかりませんでした。",
            "No old files": "古いファイルなし",
            "No oversized unoptimized images or high-bitrate videos found in ~/Pictures, ~/Movies, Desktop, or Downloads": "~/Pictures・~/Movies・デスクトップ・ダウンロード内に圧縮対象の大容量画像・動画はありません",
            "No privacy traces left": "プライバシー履歴はありません",
            "No related files outside the bundle — removing the app covers everything.": "バンドル外に関連ファイルはありません — アプリ本体の削除で完了します。",
            "No removable applications found": "削除可能なアプリが見つかりません",
            "No running processes measured": "実行中のプロセスが計測されませんでした",
            "No similar photos": "類似写真なし",
            "No startup items found": "起動項目が見つかりません",
            "No suspicious persistence plists, proxy hijacks, or policy overrides found": "不審な永続化plist、プロキシ改ざん、強制ブラウザポリシーは検出されませんでした",
            "No sync cache worth clearing": "削除が必要な同期キャッシュはありません",
            "No traces left": "履歴トレースなし",
            "No tracking query parameters detected.": "追跡用クエリパラメータは検出されませんでした。",
            "No visually similar photo bursts found in ~/Pictures, Desktop, or Downloads": "~/Pictures・デスクトップ・ダウンロード内に類似・連写写真は見つかりませんでした",
            "No web push sites": "Webプッシュ許可サイトなし",
            "No websites are allowed to push desktop alerts": "デスクトップ通知が許可されているWebサイトはありません",
            "No websites are permitted to send desktop push alerts.": "デスクトップ通知を許可されているWebサイトはありません。",
            "None": "選択解除",
            "Nothing has sat unopened for two months.": "2か月以上開かれていないアプリはありません。",
            "Nothing inside this folder was mapped.": "このフォルダ内に表示できる項目はありません。",
            "Nothing lingering in this category": "このカテゴリに不要データはありません",
            "Nothing over 100 MB.": "100 MBを超えるファイルはありません。",
            "Nothing to clean — your Mac is already spotless.": "クリーン不要 — Macはすでに綺麗な状態です。",
            "Nothing to wipe.": "消去する履歴はありません。",
            "OFFLINE BY DEFAULT · OPT-IN NETWORK": "既定で完全オフライン・通信は任意のみ",
            "Off": "オフ",
            "Official Appcast": "公式Appcast",
            "Official Gemini desktop app cache": "公式Geminiデスクトップアプリのキャッシュ",
            "Offline": "オフライン",
            "Old Files": "古いファイル",
            "Old packaged .xcarchive build bundles; remove once distributed or backed up.": "過去の .xcarchive ビルドアーカイブです。配布またはバックアップ後なら削除可能です。",
            "On power adapter": "電源アダプタ使用中",
            "One scan that sweeps away system junk, developer toolchain caches, logs, and Trash bins.": "システムキャッシュ、開発ツールキャッシュ、ログ、ゴミ箱を1回のスキャンで一括整理します。",
            "One-click removal": "1クリックで安全に削除",
            "Only Apple starts up": "Apple標準項目のみ起動",
            "Only projects untouched for 30+ days and clean in Git are pre-selected by default.": "30日以上未更新かつGitに未コミット変更がないプロジェクトのみ既定で選択されます。",
            "Open ClearMyMac": "ClearMyMacを開く",
            "Open Photo & PDF Metadata Scrubber": "写真＆PDFメタデータ除去ツールを開く",
            "Open Scrubber": "クリーナーを開く",
            "Open System Settings → General → Software Update and install the pending update — macOS purges the installer automatically afterward.": "「システム設定 → 一般 → ソフトウェアアップデート」から更新を適用すると、完了後にインストーラは自動削除されます。",
            "Opt-In Non-App-Store Update Checker": "任意のアプリ更新チェッカー（App Store外）",
            "Opt-in": "任意選択",
            "Opt-in check-only mode · zero background network activity when closed": "任意の確認専用モード・閉じている間のバックグラウンド通信ゼロ",
            "Opt-in local Messages media archive; kept unselected by default to protect chat photos.": "「メッセージ」のローカル添付データ（任意選択）。大切な写真を守るため既定では未選択です。",
            "Opt-in local iOS/iPadOS backup; kept unselected by default so you only remove old device backups.": "ローカルiOS／iPadOSバックアップ（任意選択）。誤削除防止のため既定では未選択です。",
            "Opt-in memories, transcripts & local models": "任意のメモリ・会話ログ・ローカルLLMモデル",
            "Opt-in update checker for non-App-Store apps (offline by default)": "App Store外アプリの任意更新チェッカー（既定でオフライン）",
            "Orphan leftovers from previously deleted apps": "削除済みアプリの孤立した残存ファイル",
            "Orphaned — binary missing": "孤立 — 実行ファイル不在",
            "Other": "その他",
            "PDF Author & Producer Scrubber": "PDF作成者メタデータ除去",
            "Parallel git checkouts from Claude Code, Codex & Cursor.": "Claude Code・Codex・Cursorの並列Gitチェックアウト。",
            "Paste or inspect a URL with tracking parameters…": "追跡パラメータを含むURLを貼り付けて確認…",
            "Pending macOS Update Package Staged on Disk": "未適用のmacOSアップデートパッケージが待機中",
            "Perceptual similar & burst photos": "類似写真・連写ベストショット判定 (dHash)",
            "Performance": "パフォーマンス",
            "Persistence Audit": "永続化・アドウェア監査",
            "Photo & PDF Metadata Scrubber": "写真＆PDFメタデータ除去ツール",
            "Photo EXIF & GPS Stripper": "写真EXIF＆GPS位置情報クリーナー",
            "Pixel resolution & color profiles stay intact.": "画素数（解像度）とカラープロファイルはそのまま維持されます。",
            "Plain-Language \"System Data\" Explainer": "やさしい「システムデータ」内訳ガイド",
            "Plain-language breakdown of macOS System Data & known storage bugs": "macOS「システムデータ」と既知のストレージ不具合をわかりやすく解説",
            "Play macOS sound effects on scan & cleanup completion": "スキャン・クリーン完了時にmacOSサウンドを再生",
            "Power": "電源",
            "Power adapter": "電源アダプタ接続",
            "Preferences": "環境設定",
            "Preparing AI tools scan…": "AIツールのスキャンを準備中…",
            "Preparing map…": "マップを準備中…",
            "Preparing removal…": "削除を準備中…",
            "Preparing…": "準備中…",
            "Privacy": "プライバシー",
            "Privacy Traces": "プライバシー履歴",
            "Privacy traces & hijacker policy audit": "プライバシー履歴とブラウザ強制ポリシーの監査",
            "Protection": "プロテクション",
            "Pulled Ollama models in ~/.ollama/models (opt-in)": "~/.ollama/models 内の取得済みOllamaモデル（任意）",
            "Quit": "終了",
            "Quit ClearMyMac": "ClearMyMacを終了",
            "Quit asks apps to exit first, then force-quits stubborn ones — unsaved work may be lost.": "まず通常終了を要求し、応答しない場合は強制終了します（未保存の作業にご注意ください）。",
            "Rarely changed": "長期未変更",
            "Read Clipboard": "クリップボードを読込",
            "Read-only footprint of virtual Linux & macOS disks hidden inside ~/Library/Containers. Kept protected from automated deletion so container volumes are never wiped by accident.": "~/Library/Containers 内のLinux／macOS仮想ディスク容量（誤削除防止のため読み取り専用表示）。",
            "Reading your apps…": "アプリケーションを読み込み中…",
            "Rebuildable developer toolchain cache; source repositories and credentials remain untouched.": "再構築可能な開発ツールキャッシュです。ソースリポジトリや認証情報は保護されます。",
            "Rebuilt automatically by Xcode on your next build; source code and project settings are untouched.": "次回ビルド時にXcodeが自動再生成します。ソースコードや設定は一切変更されません。",
            "Rebuilt automatically by apps & CLIs — never logs you out.": "アプリとCLIが自動再生成します — ログアウトされることはありません。",
            "Recent": "最近",
            "Recent Items": "最近使った項目",
            "Recent items, download history and website data apps keep about you.": "最近使った項目、ダウンロード履歴、Webサイトデータなどのローカル履歴。",
            "Reclaim gigabytes from Claude Code, ChatGPT & Codex, Gemini, Grok, AI editors, and agent git worktrees — without touching logins, API keys, or rules.": "ログイン情報、APIキー、ルール設定を保護したまま、Claude Code・ChatGPT/Codex・Gemini・Grok・AIエディタ・Gitワークツリーから数GBを回収します。",
            "Refresh": "更新",
            "Refresh Local App List (Offline)": "ローカルアプリ一覧を更新（オフライン）",
            "Regenerable media preview/render cache; project files and chat histories are never touched.": "再生成可能なプレビュー／レンダーキャッシュです。プロジェクト本体やチャット履歴は保護されます。",
            "Regenerable video render caches and messaging media caches.": "再生成可能な動画レンダーキャッシュとメッセージメディアキャッシュ。",
            "Release Page ↗": "リリースページ ↗",
            "Remove": "削除",
            "Remove All Leftovers": "すべての残存ファイルを削除",
            "Remove Selected": "選択項目を削除",
            "Remove Startup Items": "起動項目を削除",
            "Remove exclusion": "除外を解除",
            "Remove selected items?": "選択した項目を削除しますか？",
            "Removed apps left nothing behind.": "削除済みアプリの残存ファイルはありません。",
            "Removing selected items…": "選択項目を削除中…",
            "Restore": "復元",
            "Restore items still in macOS Trash, review why each item was safe, or export a plain-text log.": "ゴミ箱に残っている項目の1クリック復元、各項目の安全理由の確認、テキスト監査ログの出力が行えます。",
            "Restored": "復元済み",
            "Restored item back to its original path.": "元の場所へ項目を復元しました。",
            "Retry": "再試行",
            "Reveal": "表示",
            "Reveal in Finder": "Finderで表示",
            "Reveals the .app bundle alongside all ~/Library caches, preferences, and containers": ".app本体と~/Library内のキャッシュ・設定・コンテナを一覧表示",
            "Review": "確認",
            "Review All": "すべて確認",
            "Review Caches": "キャッシュを確認",
            "Review Manually": "手動で確認",
            "Review Startup Items": "起動項目を確認",
            "Review Traces": "履歴トレースを確認",
            "Review Web Push Alerts": "Webプッシュ通知を確認",
            "Review in Smart Care → System Data & Backups if you already use iCloud Backup.": "iCloudバックアップを利用中なら、スマートケア → システムデータから古いバックアップを整理できます。",
            "Right-click to reveal or exclude": "右クリックでFinder表示または除外",
            "Rule-based 100% offline audit of LaunchAgents, LaunchDaemons, Browser Managed Policies, PAC Proxies, and Configuration Profiles. Every flag discloses its exact rule ID and reason.": "LaunchAgents・LaunchDaemons・ブラウザ強制ポリシー・PACプロキシ・構成プロファイルを100%オフラインで監査し、検出ルールIDと理由を明示します。",
            "Run Smart Care": "スマートケアを実行",
            "Run two or more Smart Care scans over time to see which caches or folders grew since your previous scan.": "スマートケアを2回以上実行すると、前回から増減したキャッシュやフォルダの差分が表示されます。",
            "Runaway Crash Report Log Accumulation": "クラッシュレポートログの異常蓄積",
            "Safari extensions need Full Disk Access to be listed": "Safari拡張機能の一覧表示にはフルディスクアクセスが必要です",
            "Safe in Smart Care": "スマートケアで安全に削除可",
            "Safe to Thin": "安全に整理可能",
            "Safe to clean DerivedData & old DeviceSupport in Smart Care.": "スマートケアでDerivedDataと古いDeviceSupportを安全に削除できます。",
            "Safe to clean via Smart Care — apps rebuild active caches automatically.": "スマートケアで安全に削除できます（必要なキャッシュはアプリが自動再生成します）。",
            "Safe to rebuild": "再生成可能で安全",
            "Safety & Cleanup": "安全性とクリーンアップ",
            "Sanitize & Copy Clean Link": "追跡タグを除去してコピー",
            "Save Clean Copies": "クリーンなコピーを保存",
            "Saved Application State": "保存されたアプリ状態",
            "Scam browser push alert revoker": "詐欺Webプッシュ通知の遮断・取り消し",
            "Scan": "スキャン",
            "Scan Again": "再スキャン",
            "Scan Current Tool": "現在のツールをスキャン",
            "Scan complete": "スキャン完了",
            "Scanning AI tools & worktrees…": "AIツールとワークツリーをスキャン中…",
            "Scanning Photos Library…": "写真ライブラリをスキャン中…",
            "Scans ~/Pictures, Desktop & Downloads offline. Optionally include your macOS Apple Photos Library via PhotoKit.": "~/Pictures・デスクトップ・ダウンロードをオフライン検査。任意でPhotoKit経由のApple写真ライブラリも検査できます。",
            "Schedule & Alerts": "スケジュールと通知",
            "Scheduled Preview Scans": "定期プレビュースキャン",
            "Scrub EXIF": "EXIF除去",
            "Scrub In-Place (Trash Originals)": "元ファイルをゴミ箱へ移して置換",
            "Searching related files…": "関連ファイルを検索中…",
            "See exactly what fills your disk, folder by folder — then dig in and remove in one click.": "どのフォルダがディスクを占めているか階層ごとに可視化し、1クリックで整理できます。",
            "Select 30d+ Clean Only": "30日以上放置＆Gitクリーン項目のみ選択",
            "Select All": "すべて選択",
            "Select Items": "項目を選択",
            "Select Items to Clean": "クリーンする項目を選択",
            "Select Leftovers": "残存ファイルを選択",
            "Select Orphaned/Flagged": "孤立・要注意項目を選択",
            "Select Risky Only": "危険サイトのみ選択",
            "Select Safe": "安全項目を選択",
            "Select all": "すべて選択",
            "Select apps to quit": "終了するアプリを選択",
            "Select caches first": "先にキャッシュを選択してください",
            "Select items first": "先に項目を選択してください",
            "Select items to remove": "削除する項目を選択",
            "Select push sites first": "先にプッシュ通知サイトを選択",
            "Select snapshots to thin": "整理するスナップショットを選択",
            "Settings": "設定",
            "Settings & Exclusions (⌘,)": "設定と除外リスト (⌘,)",
            "Sharpest Best Shot stays protected": "最も鮮明なベストショットは自動保護されます",
            "Show Wi-Fi name": "Wi-Fi名を表示",
            "Show in Finder": "Finderで表示",
            "Show or hide the sidebar (⌃⌘S)": "サイドバーを表示／非表示 (⌃⌘S)",
            "Shrink oversized images (ImageIO) and high-bitrate videos (hardware HEVC) 100% on-device. Every untouched original is moved to macOS Trash first and logged in Cleanup History.": "大容量画像（ImageIO）や高ビットレート動画（ハードウェアHEVC）をMac上で圧縮。元ファイルは必ず先にゴミ箱へバックアップされます。",
            "Similar Photos": "類似写真",
            "Size bars at a glance": "ひと目でわかるサイズバー",
            "Smaller items": "その他の小項目",
            "Smart Care": "スマートケア",
            "Smart Care is running…": "スマートケア実行中…",
            "Snapshots & VMs": "スナップショットとVM",
            "Sound effects on/off": "サウンド効果 オン／オフ",
            "Space Lens": "スペースレンズ",
            "Sparse Linux & VM disk images (such as Docker.raw, OrbStack, UTM, or Parallels) grow inside ~/Library/Containers and appear as System Data.": "Docker.raw・OrbStack・UTM・Parallelsなどの仮想ディスクは ~/Library/Containers 内で肥大化し、システムデータとして計上されます。",
            "Speed Test": "速度テスト",
            "Squeeze": "圧縮",
            "Stale metadata": "古いメタデータ",
            "Start Over": "やり直す",
            "Start over — back to the Space Lens start page": "やり直す — スペースレンズの開始画面に戻る",
            "Startup Items": "起動項目",
            "Stop": "停止",
            "Storage map ready to explore": "ストレージマップを表示可能",
            "Strip GPS coordinates, camera serials and PDF author tags locally, or clean utm_* & fbclid trackers from copied links.": "写真のGPS位置情報やカメラ固有番号、PDF作成者情報をローカル除去し、コピーしたURLからutm_*やfbclid追跡タグを消去します。",
            "Strip utm_*, fbclid, gclid & tracking tags from clipboard URL": "コピー中のURLから utm_*・fbclid・gclid 等の追跡タグを除去",
            "Strips hidden tracking parameters (utm_*, fbclid, gclid, igshid, si, mc_eid, mkt_tok, ref_) locally before you share links.": "リンクを共有する前に utm_*・fbclid・gclid・igshid などの追跡パラメータをローカルで除去します。",
            "Suspicious": "要注意",
            "Suspicious path": "不審なパス",
            "Sweep large & old downloads, exact duplicates, stale developer build folders (node_modules, target, .venv), and similar photos.": "大容量・古いファイル、完全重複ファイル、30日以上放置された開発ビルドフォルダ（node_modules、target、.venv）、類似写真を整理します。",
            "Sweeping for junk…": "不要ファイルをスキャン中…",
            "Switch to a non-video wallpaper in System Settings → Wallpaper if you need this SSD space back permanently.": "SSD容量を恒久的に空けたい場合は「システム設定 → 壁紙」で静止画の壁紙に変更してください。",
            "Sync cache": "同期キャッシュ",
            "Sync caches": "同期キャッシュ",
            "System": "システム",
            "System Data": "システムデータ",
            "System Data & Backups": "システムデータとバックアップ",
            "System Default": "システム標準",
            "System Junk": "システムジャンク",
            "System LaunchAgent": "システムLaunchAgent",
            "System LaunchDaemon": "システムLaunchDaemon",
            "System caches & Trash bins": "システムキャッシュとゴミ箱",
            "Temporary application cache; macOS and apps regenerate needed cache files automatically.": "一時的なアプリキャッシュです。必要なファイルはmacOSとアプリが自動再生成します。",
            "Temporary thumbnails, web caches, and diagnostic logs stored in ~/Library/Caches and ~/Library/Logs. macOS counts all of ~/Library inside System Data.": "~/Library/Caches と ~/Library/Logs に保存される一時キャッシュとログ。macOSは ~/Library 全体を「システムデータ」に計上します。",
            "Test Again": "再テスト",
            "Testing…": "測定中…",
            "The app and its traces are gone.": "アプリと関連データが削除されました。",
            "Thin older snapshots safely in Performance → Snapshots & VMs.": "「パフォーマンス → スナップショットとVM」から古いローカルスナップショットを安全に整理できます。",
            "Tick apps to uninstall several at once · expand one to review its related files": "チェックで一括アンインストール・展開して関連ファイルを確認",
            "Tools": "ツール",
            "Transcodes high-bitrate video on-device to hardware HEVC and moves the original to macOS Trash first.": "高ビットレート動画をハードウェアHEVCへ変換し、元動画は先にゴミ箱へ安全に移動します。",
            "Translations for languages you don't use.": "使用していない言語の翻訳リソース。",
            "Trash Bins": "ゴミ箱",
            "Try Again": "再試行",
            "Uncommitted edits": "未コミットの変更あり",
            "Uncommitted git edits": "未コミットのGit変更",
            "Uninstall": "アンインストール",
            "Uninstall Selected": "選択アプリをアンインストール",
            "Uninstall apps cleanly together with hidden ~/Library preferences, caches, and containers.": "アプリ本体と一緒に、~/Library内の隠し設定・キャッシュ・コンテナまで綺麗にアンインストールします。",
            "Uninstall apps or drop any .app to inspect leftovers": "アプリのアンインストールや .app ドロップで残存項目を検査",
            "Unsigned": "未署名",
            "Unused apps": "未使用のアプリ",
            "Updates (Opt-In)": "更新チェック（任意）",
            "Upgrade Cask": "Caskを更新",
            "Uptime": "稼働時間",
            "Use Applications → Leftovers and AI Tools to remove orphaned data safely.": "「アプリケーション → 残存ファイル」と「AIツール」から不要データを安全に整理できます。",
            "User LaunchAgent": "ユーザーLaunchAgent",
            "VM & Sandboxes": "VMとサンドボックス",
            "Versioned Electron V8 snapshots & downloaded extension packages": "バージョン別Electron V8スナップショットと拡張機能アーカイブ",
            "Videos, archives, and photos received in Messages or opened in Mail are cached inside ~/Library.": "「メッセージ」で受信した動画・画像や「メール」で開いた添付ファイルは ~/Library 内にキャッシュされます。",
            "Web Push Alerts": "Webプッシュ通知",
            "Web push alerts, privacy traces, extensions & EXIF/link scrubber": "Webプッシュ遮断・永続化監査・履歴消去・拡張機能・EXIF/URL除去",
            "Websites permitted to send desktop notifications across Safari, Chrome, Brave, Edge, Arc and Firefox.": "Safari・Chrome・Brave・Edge・Arc・Firefoxで通知送信が許可されているサイト。",
            "Weekly": "毎週",
            "What Changed Since Last Scan": "前回のスキャンからの変化",
            "Why safe: SHA-256 content-verified copies — one original copy is always preserved.": "安全な理由: SHA-256ハッシュで完全一致を確認済み — 元の1ファイルは必ず保持されます。",
            "Wi-Fi": "Wi-Fi",
            "Wipe Clipboard": "クリップボードを消去",
            "Working…": "処理中…",
            "Xcode, Simulators & Device Symbols": "Xcode・シミュレータ・デバイスシンボル",
            "Xcode, SwiftPM, npm, pnpm, Cargo, Gradle & uv": "Xcode・SwiftPM・npm・pnpm・Cargo・Gradle・uv",
            "Your Mac has breathing room again.": "Macの空き容量が回復しました。",
            "Your browsers run without add-ons.": "ブラウザ拡張機能はインストールされていません。",
            "Your heaviest apps": "容量の大きいアプリ",
            "Your space map has been updated.": "スペースマップを更新しました。",
            "all categories": "すべてのカテゴリ",
            "allowed to send browser desktop push alerts": "ブラウザのデスクトッププッシュ通知が許可されています",
            "app starts with your Mac": "個のアプリがMac起動時に自動実行",
            "apps not opened in over 2 months": "2か月以上開かれていないアプリ",
            "apps start with your Mac": "個のアプリがMac起動時に自動実行",
            "apps you can manage": "個の管理可能なアプリ",
            "apps, largest first": "容量順のアプリ一覧",
            "click to go back": "クリックで戻る",
            "estimated savings from on-device ImageIO & hardware HEVC compression": "（オンデバイスImageIO＆ハードウェアHEVC圧縮の推定削減量）",
            "extensions installed across your browsers · click to remove": "ブラウザに導入済みの拡張機能 · 選択して削除可能",
            "found": "検出",
            "hover a slice": "スライスにカーソルを合わせる",
            "iCloud Drive Sync Metadata Bloat": "iCloud Drive同期メタデータDBの肥大化",
            "iCloud Drive, Dropbox, Google Drive & OneDrive caches": "iCloud Drive・Dropbox・Google Drive・OneDriveのキャッシュ",
            "iCloud Drive, Dropbox, Google Drive and OneDrive aren't set up on this Mac.": "このMacにはiCloud Drive・Dropbox・Google Drive・OneDriveが設定されていません。",
            "iCloud's background sync daemon (bird) has accumulated an oversized local session database.": "iCloud同期デーモン（bird）のローカルセッションデータベースが肥大化しています。",
            "in AI tools & agents": "（AIツール＆エージェント合計）",
            "in Macintosh HD": "（Macintosh HD内）",
            "in files over 100 MB": "（100 MB以上の大容量ファイル）",
            "in files untouched for 365+ days": "（365日以上開かれていないファイル）",
            "in installer files (Downloads and Desktop)": "（ダウンロードとデスクトップのインストーラ）",
            "in leftovers from uninstalled apps": "（削除済みアプリの残存データ）",
            "in rebuildable node_modules, target, .venv, .next & Pods folders": "（再生成可能な node_modules・target・.venv・.next・Pods）",
            "in visually similar burst & near-duplicate photos (64-bit dHash)": "（64ビットdHashで検出した類似・連写写真）",
            "in your home folder": "（ホームフォルダ内）",
            "kept": "保持",
            "macOS downloads 4K live wallpaper videos into /Library/Application Support/com.apple.idleassetsd/Customer and counts them as System Data.": "macOSは4K壁紙動画を idleassetsd フォルダにキャッシュし、「システムデータ」として計上します。",
            "macOS groups caches, developer runtimes, VM disks, iOS backups, and APFS snapshots into one grey bar. Here is what is inside yours.": "macOSはキャッシュ、開発環境、仮想ディスク、iOSバックアップ、APFSスナップショットを1本の灰色のバーにまとめて表示します。あなたのMacの実際の内訳はこちらです。",
            "macOS idleassetsd has cached multiple gigabytes of 4K aerial screen-saver videos under System Data.": "macOSのidleassetsdが数GBの4K空撮スクリーンセーバー動画を「システムデータ」内にキャッシュしています。",
            "macOS keeps hourly APFS point-in-time snapshots on your internal SSD even when your backup drive isn't plugged in, preventing deleted files from freeing disk blocks immediately.": "外部バックアップドライブ未接続時もmacOSが毎時のAPFSスナップショットを内蔵SSDに保持するため、ファイルを消しても空き容量がすぐ増えないことがあります。",
            "macOS shares Wi-Fi names only with apps allowed to use Location": "macOSの仕様によりWi-Fi名の取得には位置情報アクセス許可が必要です",
            "no sync caches need clearing": "クリーンが必要な同期キャッシュはありません",
            "of cloud files on this Mac": "のクラウドファイルがこのMacにあります",
            "of clutter found": "の不要ファイルを検出",
            "of junk found": "の不要データを検出",
            "offline rule-based audit across LaunchAgents, Daemons, browser policies & PAC proxies": "LaunchAgents・Daemons・ブラウザポリシー・PACプロキシの100%オフライン監査",
            "privacy trace found": "件のプライバシー履歴を検出",
            "privacy traces found": "件のプライバシー履歴を検出",
            "removable apps": "削除可能なアプリ",
            "removed": "削除対象",
            "retrievable privacy traces on this Mac": "このMacに残っているプライバシー履歴データ",
            "running processes": "実行中プロセス",
            "startup items": "起動項目",
            "strip photo GPS/EXIF, PDF author history, and URL tracking tags 100% offline": "写真GPS/EXIF・PDF作成者履歴・URL追跡パラメータを100%オフライン除去",
            "suspicious push alert site": "件の不審なプッシュ通知サイト",
            "suspicious push alert sites": "件の不審なプッシュ通知サイト",
            "updates found · check-only by default": "件の更新を検出・既定は確認のみ（自動導入なし）",
            "wasted by exact duplicate copies": "（完全一致する重複コピーの無駄容量）",
            "~/.grok/cache (preserves auth.json & config.toml)": "~/.grok/cache（auth.json と config.toml は保護）"
        ],
        .zhHans: [
            "action.clean": "清理",
            "action.review": "查看",
            "action.scan": "扫描",
            "action.startOver": "重新开始",
            "badge.offlineByDefault": "默认完全离线 · 仅按需可选联网",
            "nav.aiTools": "AI 工具",
            "nav.applications": "应用程序",
            "nav.assistant": "助手概览",
            "nav.cloudCleanup": "云盘缓存",
            "nav.myClutter": "文件杂物",
            "nav.performance": "性能优化",
            "nav.protection": "隐私与防护",
            "nav.settings": "设置",
            "nav.smartCare": "智能清理",
            "nav.spaceLens": "空间透镜",
            "settings.exclusions": "排除项",
            "settings.finderQuickActions": "启用访达快速操作（空间透镜与彻底卸载）",
            "settings.general": "通用",
            "settings.language": "界面语言",
            "settings.optInUpdater": "启用可选应用更新检查器（仅在点击检查时联网）",
            "settings.schedule": "定时与提醒",
            "top.history": "清理历史",
            "top.systemData": "系统数据",
            "4K Aerial Wallpaper Video Cache Bloat": "4K 航拍动态壁纸缓存膨胀",
            "4K Aerial Wallpapers & Screen Savers": "4K 航拍动态壁纸与屏幕保护视频",
            "A background process appears to be crash-looping and writing gigabytes of crash dumps into DiagnosticReports.": "某个后台进程似乎陷入崩溃循环，向 DiagnosticReports 写入了数 GB 的崩溃转储文件。",
            "A downloaded macOS Software Update installer is sitting in /Library/Updates.": "/Library/Updates 中存放着已下载但尚未安装的 macOS 系统更新包。",
            "A restart may help": "建议重启以释放系统资源",
            "AI Editors": "AI 编辑器",
            "Coding Agents": "编程智能体",
            "AI Tools": "AI 工具",
            "AI Tools & Worktrees": "AI 工具与工作树",
            "Active": "活跃",
            "Active today": "今日活跃",
            "Add Developer Folder…": "添加开发目录…",
            "Add to Exclusions": "添加到排除项",
            "Add-ons can read the pages you visit. Remove the ones you don't recognise.": "浏览器扩展可能读取您访问的网页内容，请移除不认识的可疑插件。",
            "Add…": "添加…",
            "Agent Git Worktrees": "代理 Git 工作树",
            "Agent Worktrees": "代理 Git 工作树",
            "Agent git worktrees & VM sandboxes": "智能体 Git 工作树与虚拟机沙箱",
            "Alert when free SSD space drops below threshold": "当 SSD 可用空间低于阈值时发出提醒",
            "All": "全部",
            "All AI Artifacts": "全部 AI 项目",
            "All Categories": "全部分类",
            "All Junk": "全部垃圾项",
            "All Tools": "全部工具",
            "All apps": "全部应用",
            "All cleanup scanners run 100% offline. Headless CLI: ClearMyMac --cli --dry-run --json": "所有清理扫描器均 100% 离线运行。命令行模式：ClearMyMac --cli --dry-run --json",
            "All other ClearMyMac scanners remain 100% offline. Nothing is ever downloaded or installed automatically.": "ClearMyMac 其余所有扫描器均保持 100% 离线，绝不会自动下载或自动安装任何内容。",
            "Allow Opt-In Network Update Checks (Appcast XML Feeds & Homebrew Casks)": "允许按需联网检查更新（Appcast XML 源与 Homebrew Cask）",
            "Allowed": "已允许",
            "Almost done…": "即将完成…",
            "Already lean": "内存已很清爽",
            "App Databases & Sandboxed Containers": "应用数据库与沙盒容器",
            "App Languages": "多余应用语言包",
            "App Updates (Opt-In)": "应用更新（按需可选）",
            "App data": "应用数据",
            "App settings, offline databases, AI model weights, and leftover folders from uninstalled apps in ~/Library/Application Support & Containers.": "位于 ~/Library/Application Support 与 Containers 中的应用数据、本地大模型权重及已卸载应用的残留目录。",
            "Apple system items stay protected — orphaned & unsigned third-party agents are highlighted.": "Apple 系统项目始终受保护 — 孤立或未签名的第三方代理已高亮标出。",
            "Application Caches & Diagnostic Logs": "应用缓存与诊断日志",
            "Application Support": "应用支持数据",
            "Applications": "应用程序",
            "Assistant": "助手概览",
            "Audit launch persistence, spot orphaned agents, free up RAM, and unmask APFS snapshots & VM disks.": "审计开机启动项与孤立代理、释放高占用内存进程，并透视本地 APFS 时间机器快照与虚拟机磁盘。",
            "Automatic backup saved before revoking browser push permissions.": "撤销网页推送权限前会自动备份浏览器配置文件。",
            "Back to Map": "返回空间地图",
            "Back to overview": "返回概览",
            "Back to the start page": "返回起始页",
            "Battery": "电池",
            "Best Shot · Kept": "最佳照片 · 保留",
            "Block rogue browser push alerts, wipe digital traces, and scrub hidden file & link trackers.": "拦截欺诈网页推送通知、离线审计可疑驻留项、清除隐私痕迹，并抹除照片 EXIF/PDF 元数据与链接追踪参数。",
            "Broken Preferences": "损坏的偏好设置",
            "Browser & app leftovers": "浏览器与应用残留缓存",
            "Browser Extensions": "浏览器扩展",
            "Browser Policy": "浏览器托管策略",
            "Build caches, DerivedData and old simulators.": "编译缓存、DerivedData 与旧版模拟器数据。",
            "CPU": "CPU",
            "Cache/Temp": "缓存/临时",
            "Cached debug symbols and simulator caches; Xcode re-downloads them on demand when a device connects.": "缓存的调试符号与模拟器缓存；连接设备时 Xcode 会按需重新获取。",
            "Cached local preview & simulator bundles": "本地预览与模拟器缓存包",
            "Cached weights & datasets in ~/.cache/huggingface/hub (opt-in)": "~/.cache/huggingface/hub 中缓存的模型权重与数据集（手动可选）",
            "Caches": "缓存",
            "Caches & Logs": "缓存与日志",
            "Caches, Logs & Sandboxes": "缓存、日志与沙箱",
            "Caches, logs and temp files apps rebuild on their own.": "应用会自动重建的缓存、日志与临时文件。",
            "Caches, logs, Trash & dev toolchains ready to scan": "系统缓存、日志、废纸篓与开发工具链已就绪",
            "Cancel": "取消",
            "Charging…": "正在充电…",
            "Check Without Installing": "仅检查更新（不安装）",
            "Check-only by default via the app's official HTTPS release feed; nothing installs automatically.": "默认仅通过应用官方 HTTPS 更新源检查版本号，绝不自动下载安装。",
            "Checking app usage…": "正在检查应用使用情况…",
            "Checking cloud storage…": "正在检查云盘缓存…",
            "Checking what slows you down…": "正在检查性能瓶颈…",
            "Checking…": "正在检查…",
            "Choose Files…": "选择文件…",
            "Claude Code, Codex, Gemini, Grok & agent worktrees": "Claude Code、Codex、Gemini、Grok 与代理工作树",
            "Claude, ChatGPT, Codex, Gemini & Grok caches": "Claude、ChatGPT、Codex、Gemini 与 Grok 缓存",
            "Clean": "清理",
            "Clean Copied Link": "净化已复制链接",
            "Clean Logs in Smart Care and check Performance → Startup Items for orphaned LaunchAgents.": "请在“智能清理”中清除日志，并在“性能优化 → 启动项”中排查孤立的 LaunchAgent。",
            "Clean selected AI tool items?": "要清理所选的 AI 工具项目吗？",
            "Clean — no embedded GPS/EXIF/author tags detected": "干净 — 未检测到内嵌 GPS/EXIF 或作者标签",
            "Cleaned caches, leftovers, and compressed originals move to Trash first and are logged in Cleanup History for 1-click restore.": "清理的缓存、卸载残留与压缩前的原文件都会先移入废纸篓，并记录到清理历史中支持一键恢复。",
            "Cleaning selected AI artifacts…": "正在清理所选 AI 缓存项…",
            "Cleaning up…": "正在清理…",
            "Cleanup History & Storage Trends": "清理历史与存储空间趋势",
            "Cleanup history, 1-click Trash restore & storage growth trends": "清理历史、废纸篓一键恢复与存储增长趋势",
            "Clear All": "全部清除",
            "Clear List": "清空列表",
            "Clear Selection": "清除选择",
            "Click Add… or right-click any item in a scan list to exclude it.": "点击“添加…”或在扫描列表中右键点击任意项目即可将其排除。",
            "Click Refresh Local App List (Offline) or Check Without Installing": "点击“刷新本地应用列表（离线）”或“仅检查更新（不安装）”",
            "Click a slice or a folder to go inside · click the centre to go back": "点击扇区或文件夹进入下一层 · 点击中心返回上一级",
            "Clipboard Tracking-Link Sanitizer": "剪贴板追踪链接净化器",
            "Clipboard URL Tracker Cleaner": "剪贴板链接追踪参数清理",
            "Clipboard already clean": "剪贴板链接已很干净",
            "Clipboard cleared.": "剪贴板已清空。",
            "Clipboard runs 100% offline — nothing leaves your Mac.": "剪贴板净化 100% 本地运行 — 任何内容都不会离开您的 Mac。",
            "Cloud Cleanup": "云盘缓存",
            "Compiled bundler output recreated on next build; source components and configs stay untouched.": "打包编译产物会在下次构建时自动重新生成；源码组件与配置文件不受影响。",
            "Compiled target artifacts recreated by cargo build or mvn package; source code is untouched.": "编译产物可通过 cargo build 或 mvn package 随时重建，源代码毫发无损。",
            "Complete app + ~/Library leftover removal": "完整移除应用与 ~/Library 残留文件",
            "Compresses image on-device via Apple ImageIO and moves the untouched original to macOS Trash first for 1-click restore.": "通过 Apple ImageIO 在本机压缩图片，并将无损原图先移入废纸篓以便随时一键恢复。",
            "Configuration Profile": "描述文件",
            "Container & VM disk images are read-only insights so active volumes stay safe.": "容器与虚拟机磁盘映像为只读安全展示，防止破坏活跃数据卷。",
            "Container & Virtual Machine Disk Images": "容器与虚拟机磁盘映像",
            "Container & Virtual Machine Disks": "容器与虚拟机磁盘文件",
            "Containers": "沙盒容器",
            "Cookies & Website Data": "Cookie 与网站数据",
            "Copy Path": "复制路径",
            "Corrupt settings files and dead symlinks.": "损坏的设置文件与失效符号链接。",
            "Creative & Messaging Caches": "创作与通讯应用缓存",
            "Daily": "每天",
            "Delete Local Snapshots": "删除本地快照",
            "Dependency tree recreated anytime via npm, pnpm, yarn, or bun install; package.json & lockfiles stay untouched.": "随时可通过 npm、pnpm、yarn 或 bun install 重建；package.json 与锁文件保持不变。",
            "DerivedData, iOS/watchOS simulator runtimes, and device debug symbols in ~/Library/Developer — often the #1 hidden culprit behind 50–200 GB System Data on developer Macs.": "~/Library/Developer 中的 DerivedData、模拟器运行时与真机调试符号 — 往往是开发者 Mac 上“系统数据”高达 50–200 GB 的头号元凶。",
            "Deselect All": "取消全选",
            "Deselect Shown": "取消选择当前显示项",
            "Deselect all": "取消全选",
            "Desktop Codex app cache & update bundles": "桌面版 Codex 应用缓存与更新包",
            "Detect ~/Library leftovers when an app is moved to Trash": "将应用移入废纸篓时自动检测 ~/Library 关联残留",
            "Dev Build Folders": "开发构建目录",
            "Dev project purge (node_modules, target, .venv)": "开发项目构建目录清理 (node_modules, target, .venv)",
            "Development Junk": "开发工具垃圾",
            "Diagnostic and crash log history; apps create fresh log files automatically when needed.": "历史诊断与崩溃日志；应用会在需要时自动创建新日志文件。",
            "Diagnostic logs & crash reports": "诊断日志与崩溃报告",
            "Digging through your files…": "正在检索大文件与杂物…",
            "Disk": "磁盘",
            "Do NOT delete session/db manually while syncing — let iCloud finish syncing or toggle Optimize Mac Storage in System Settings → Apple Account → iCloud.": "切勿在同步期间手动强删 session/db — 请等待 iCloud 完成同步，或在“系统设置 → Apple 账户 → iCloud”中检查“优化 Mac 储存空间”。",
            "Done": "完成",
            "Downloaded HuggingFace, Ollama & LM Studio model weights.": "已下载的 HuggingFace、Ollama 与 LM Studio 本地模型权重。",
            "Downloaded package archive cache; package managers fetch needed versions again automatically.": "已下载的软件包归档缓存；包管理器会在需要时自动重新拉取。",
            "Downloads History": "下载历史记录",
            "Drag & drop any .app onto this window to inspect instantly": "将任意 .app 拖入窗口即可立即检查",
            "Drop Application to Inspect & Uninstall": "拖放应用程序以检查并彻底卸载",
            "Drop JPEG, PNG, HEIC, TIFF, WebP, or PDF files to strip GPS coordinates, camera serials, device maker notes, and PDF author/creator history.": "拖入 JPEG、PNG、HEIC、TIFF、WebP 或 PDF 文件，一键剥离 GPS 坐标、相机序列号与 PDF 作者历史。",
            "Drop photos or PDFs here, or click Choose Files…": "将照片或 PDF 拖放到此处，或点击“选择文件…”",
            "Duplicates": "重复文件",
            "EXIF / PDF metadata & tracking-link scrubber": "照片 EXIF / PDF 元数据与追踪链接净化器",
            "Enable Finder Quick Actions (Space Lens & Uninstall)": "启用访达快速操作（空间透镜与彻底卸载）",
            "Enable Opt-In App Update Checker (uses network only on Check)": "启用可选应用更新检查器（仅在点击检查时联网）",
            "Estimating…": "正在估算…",
            "Ethernet": "以太网",
            "Every Smart Care, AI Tools, Clutter, or CLI cleanup session appears here with paths, safety reasons, and 1-click Trash restore.": "每次通过智能清理、AI 工具、文件杂物或命令行执行的清理都会记录在此，附带完整路径、安全说明与废纸篓一键恢复。",
            "Every app is in use": "所有应用近期均在使用",
            "Every file is one of a kind.": "所有文件均独一无二。",
            "Everything goes to the Trash, so you can still restore it.": "所有内容都会移入废纸篓，您随时可以恢复。",
            "Everything was touched this year.": "所有文件均在一年内访问过。",
            "Exact SHA-256 duplicates & large downloads": "SHA-256 精确重复文件与大型下载项",
            "Excellent": "极佳",
            "Exclude": "排除",
            "Excluded Paths & Applications": "已排除的路径与应用程序",
            "Exclusions": "排除项",
            "Explain System Data": "解读系统数据",
            "Export Log (.txt)": "导出日志 (.txt)",
            "Fair": "一般",
            "Files already sitting in your Trash.": "已放入废纸篓中的文件。",
            "Files are deleted permanently. This cannot be undone.": "文件将被永久删除，无法撤销。",
            "Files outside the app bundle (matched by bundle id + name)": "应用包外的关联文件（按 Bundle ID 与名称匹配）",
            "Files you previously moved to the Trash bin.": "您此前已移入废纸篓中的文件。",
            "Filter AI artifacts…": "筛选 AI 缓存项…",
            "Filter apps…": "筛选应用…",
            "Filter items…": "筛选项目…",
            "Filter leftovers…": "筛选残留项…",
            "Finder Integration, Sentinel & Interface": "访达集成、废纸篓哨兵与界面",
            "Folder-by-folder map": "逐级文件夹空间地图",
            "Forgotten .dmg & .pkg installers": "遗忘在下载目录中的 .dmg 与 .pkg 安装包",
            "Free Up": "释放",
            "Freeing cloud cache…": "正在释放云盘缓存…",
            "Freeing…": "正在释放…",
            "Full device backups created by Finder live in ~/Library/Application Support/MobileSync/Backup under System Data.": "通过访达创建的整机备份存放在 ~/Library/Application Support/MobileSync/Backup 中，计入“系统数据”。",
            "General": "通用",
            "Good": "良好",
            "Grant Full Disk Access to also audit Safari notification permissions.": "授予“完全磁盘访问权限”后即可同时审计 Safari 通知权限。",
            "Group Containers": "群组容器",
            "Headless Cowork VM image; recreated on demand if Cowork runs": "无界面 Cowork 虚拟机镜像；再次运行 Cowork 时按需重建",
            "Heaviest apps": "大型应用",
            "Heaviest right now": "当前内存占用最高",
            "Heavy Consumers": "高占用进程",
            "Heavy apps & memory hogs": "高内存与高 CPU 占用进程",
            "High Risk": "高风险",
            "History": "清理历史",
            "Home": "主目录",
            "Home Folder": "个人主目录",
            "Homebrew Cask": "Homebrew Cask",
            "In Downloads, Documents, Desktop and your media folders · nothing is selected until you choose": "扫描下载、文稿、桌面与媒体目录 · 所有项目均由您确认后再移入废纸篓",
            "Include": "包含",
            "Include Apple Photos Library": "扫描 Apple“照片”图库",
            "Info": "提示",
            "Inspect Leftovers": "检查残留文件",
            "Installers": "安装包",
            "Installs a lightweight user LaunchAgent that runs Smart Care in preview-only mode (--dry-run) and posts a local macOS summary notification. It never deletes files automatically.": "安装轻量级用户态 LaunchAgent，以纯预览模式（--dry-run）运行智能清理并发送本地通知，绝不会自动删除任何文件。",
            "Interactive visual map of folders filling your drive": "交互式可视化透视占据磁盘的文件夹层级",
            "Interface Language": "界面语言",
            "Isolated Python virtual environment recreated from pyproject.toml or requirements.txt.": "隔离的 Python 虚拟环境，可随时根据 pyproject.toml 或 requirements.txt 重建。",
            "Items already in the Trash are deleted permanently.": "已在废纸篓中的项目将被永久删除。",
            "Empty the Trash when you are ready to get this space back.": "准备好后清空废纸篓，即可收回这部分空间。",
            "Items are deleted permanently. This cannot be undone.": "项目将被永久删除，此操作无法撤销。",
            "Items are moved to the Trash & logged in History so you can restore them in 1 click.": "项目将移至废纸篓并记入清理历史，支持一键恢复。",
            "Items are moved to the Trash so you can restore them if needed.": "项目将移至废纸篓，需要时可随时恢复。",
            "Items are moved to the Trash — you can still restore them.": "项目将移至废纸篓 — 您随时可以恢复它们。",
            "Items inside these folders or app bundles are hidden from cleanup scans.": "位于这些文件夹或应用包内的项目将在清理扫描中自动跳过。",
            "Keep cloud storage light on disk without touching what's synced.": "在不影响云端同步文件的前提下，释放云盘在本地占用的同步缓存。",
            "Kept protected from automated deletion; prune unused images inside Docker/OrbStack.": "默认受保护不会自动删除；请在 Docker 或 OrbStack 内清理未使用的镜像。",
            "Large": "大文件",
            "Large Files": "大文件",
            "Large, old, and duplicate files in your home folders": "主目录中的大文件、旧文件、重复项与开发构建目录",
            "Launch Agent": "启动代理",
            "Launch Agents": "启动代理",
            "User Data & Settings": "用户数据与设置",
            "Selected": "已选择",
            "Not selected": "未选择",
            "Select": "选择",
            "Deselect": "取消选择",
            "Folders": "文件夹",
            "Enclosing Folder": "上层文件夹",
            "Space Lens map": "Space Lens 地图",
            "The list beside the map has one row per item.": "地图旁的列表中每个项目占一行。",
            "Launch Daemon": "守护进程",
            "Launch Daemons": "守护进程",
            "Leftovers": "卸载残留",
            "Local APFS snapshots & virtual disks": "本地 APFS 快照与虚拟机磁盘",
            "Local LLMs": "本地大模型",
            "Local Model Weights": "本地大模型权重",
            "Local Scrubber": "本地隐私净化",
            "Local Time Machine APFS snapshots and virtual machine disk images hidden inside System Data.": "隐藏在“系统数据”中的本地时间机器 APFS 快照与虚拟机磁盘映像。",
            "Attachments you opened from Mail. One you edited afterwards may be saved only here, so look before you remove it.": "从“邮件”中打开过的附件。之后编辑过的附件可能只保存在这里，移除前请先查看。",
            "Local iOS backups, Mail downloads and Messages attachments.": "本地 iOS 备份、邮件下载附件与信息附件。",
            "Local iPhone & iPad Backups": "本地 iPhone 与 iPad 备份",
            "Local images generated during Codex sessions": "Codex 会话期间生成的本地图像",
            "Local prompt transcripts, auto-memories & generated media.": "本地对话记录、自动记忆笔记与生成媒体文件。",
            "Login Item": "登录项",
            "Login items & orphaned launch agents": "登录项与孤立启动代理",
            "Login items, orphaned agents, active RAM hogs & APFS snapshots": "开机登录项、孤立代理、高内存进程与本地 APFS 快照",
            "Logins, API keys, settings.json, config.toml and CLAUDE.md/AGENTS.md rules are never touched.": "登录凭证、API 密钥、settings.json、config.toml 以及 CLAUDE.md/AGENTS.md 规则绝不会被触碰。",
            "Logs": "日志",
            "Looking for installers…": "正在查找安装包…",
            "Looking for traces…": "正在扫描隐私与防护项…",
            "Low-storage threshold:": "低空间提醒阈值：",
            "Mac Health:": "Mac 健康度：",
            "Macintosh HD": "Macintosh HD",
            "Look through both before you remove anything: an attachment you opened and edited may be saved only here.": "移除前请先查看这两处：打开并编辑过的附件可能只保存在这里。",
            "Malformed or broken settings file; moving it to Trash lets the app write clean defaults.": "损坏的偏好设置文件；移至废纸篓后应用会自动重新生成正常配置。",
            "Manage All Apps": "管理全部应用",
            "Managed by macOS": "由 macOS 系统管理",
            "Managed by macOS idleassetsd; switch to a static wallpaper if disk space is tight.": "由 macOS idleassetsd 自动管理；若磁盘紧张，可在系统设置中切换为静态壁纸。",
            "Managed by your local Homebrew Caskroom; preview updates first or upgrade on demand.": "由本地 Homebrew Caskroom 管理；可先预览版本，再按需手动升级。",
            "Map": "空间图",
            "Map My Space": "扫描磁盘空间",
            "Mapping your space…": "正在绘制磁盘空间图…",
            "Measuring ~/Library & known macOS storage bug paths…": "正在测量 ~/Library 与已知的 macOS 存储异常路径…",
            "Measuring…": "正在测量…",
            "Media Squeezer": "媒体瘦身压缩",
            "Memories & Transcripts": "记忆与对话记录",
            "Memories, Sessions & Media": "记忆、会话与生成媒体",
            "Memory": "内存",
            "Messages & Mail Downloaded Attachments": "“信息”与“邮件”本地附件缓存",
            "Metadata & Link Scrubber": "元数据与追踪链接净化器",
            "Metadata & Links": "元数据与链接",
            "Move items to macOS Trash by default (recommended)": "默认将清理项目移至 macOS 废纸篓（推荐）",
            "Move to Trash (safe removal)": "移至废纸篓（安全移除）",
            "Move to Trash (safer)": "移至废纸篓（更安全）",
            "Moved safely to macOS Trash first so you can restore it anytime.": "会先安全移至 macOS 废纸篓，您可随时一键恢复。",
            "My Clutter": "文件杂物",
            "Needs care": "建议清理",
            "Network": "网络",
            "Network Proxy": "网络代理",
            "No .dmg or .pkg files in Downloads or on the Desktop.": "“下载”与“桌面”中没有 .dmg 或 .pkg 安装包。",
            "No AI artifacts match this filter": "没有匹配当前筛选条件的 AI 项目",
            "No Docker, OrbStack, UTM, or Parallels virtual disk images detected.": "未检测到 Docker、OrbStack、UTM 或 Parallels 虚拟机磁盘。",
            "No browser extensions found": "未发现浏览器扩展",
            "No build folders": "未发现构建目录",
            "No cleanup sessions recorded yet": "暂无清理历史记录",
            "No cloud storage found": "未检测到云盘目录",
            "No cloud storage providers found": "未在此 Mac 上找到云存储服务",
            "No duplicates": "没有重复文件",
            "No exact duplicates found — files are hashed by content": "未发现完全重复文件（已按文件内容哈希校验）",
            "No exclusions configured": "尚未配置任何排除项",
            "No extensions": "未安装浏览器扩展",
            "No files of 100 MB or more here": "此处没有 100 MB 及以上的文件",
            "No files untouched in over a year": "没有超过一年未访问的文件",
            "No installer files": "未发现安装包",
            "No installer files in Downloads or on the Desktop": "“下载”与“桌面”中没有安装包文件",
            "No large files": "没有大文件",
            "No large files over 100 MB": "没有超过 100 MB 的大文件",
            "No leftovers": "没有应用残留",
            "No leftovers — every app's files are accounted for": "没有孤立残留 — 所有文件均归属已安装应用",
            "No local APFS snapshots are currently holding space.": "当前没有占用空间的本地 APFS 快照。",
            "No local Time Machine snapshots currently mounted on /.": "当前根卷 / 上没有挂载本地时间机器快照。",
            "No local snapshots": "无本地快照",
            "No local sync caches worth clearing": "没有需要清理的本地同步缓存",
            "No near-duplicate photo bursts found.": "未发现近似连拍或重复照片。",
            "No node_modules, target, .venv, .next, or Pods folders found — click Add Developer Folder… to scan custom paths.": "未找到 node_modules、target、.venv、.next 或 Pods 目录 — 点击“添加开发目录…”可扫描自定义路径。",
            "No node_modules, target, or .venv found.": "未找到 node_modules、target 或 .venv 目录。",
            "No old files": "没有陈旧文件",
            "No oversized unoptimized images or high-bitrate videos found in ~/Pictures, ~/Movies, Desktop, or Downloads": "在“图片”、“影片”、“桌面”与“下载”中未发现需要瘦身的大体积图片或高码率视频",
            "No privacy traces left": "没有残留的隐私痕迹",
            "No related files outside the bundle — removing the app covers everything.": "应用包外没有其他关联文件 — 移除应用本体即可彻底清理。",
            "No removable applications found": "未找到可移除的应用程序",
            "No running processes measured": "未测量到运行中的进程",
            "No similar photos": "没有相似照片",
            "No startup items found": "未找到启动项",
            "No suspicious persistence plists, proxy hijacks, or policy overrides found": "未发现可疑驻留 plist、代理劫持或强制浏览器策略",
            "No sync cache worth clearing": "暂无需要清理的同步缓存",
            "No traces left": "没有隐私痕迹",
            "No tracking query parameters detected.": "未检测到追踪查询参数。",
            "No visually similar photo bursts found in ~/Pictures, Desktop, or Downloads": "在“图片”、“桌面”与“下载”中未发现视觉相似的连拍照片",
            "No web push sites": "无网页推送授权网站",
            "No websites are allowed to push desktop alerts": "没有任何网站获准发送桌面推送通知",
            "No websites are permitted to send desktop push alerts.": "当前没有任何网站获准发送桌面推送通知。",
            "None": "全不选",
            "Nothing has sat unopened for two months.": "没有超过两个月未打开的应用。",
            "Nothing inside this folder was mapped.": "此文件夹内没有可映射的内容。",
            "Nothing lingering in this category": "此分类下没有残留项目",
            "Nothing over 100 MB.": "没有超过 100 MB 的文件。",
            "Nothing to clean — your Mac is already spotless.": "无需清理 — 您的 Mac 已经非常干净。",
            "Nothing to wipe.": "没有需要擦除的痕迹。",
            "OFFLINE BY DEFAULT · OPT-IN NETWORK": "默认完全离线 · 仅按需可选联网",
            "Off": "关闭",
            "Official Appcast": "官方 Appcast",
            "Official Gemini desktop app cache": "官方 Gemini 桌面应用缓存",
            "Offline": "离线",
            "Old Files": "陈旧文件",
            "Old packaged .xcarchive build bundles; remove once distributed or backed up.": "旧版 .xcarchive 归档包；确认已分发或备份后即可清理。",
            "On power adapter": "已连接电源适配器",
            "One scan that sweeps away system junk, developer toolchain caches, logs, and Trash bins.": "一次扫描即可清理系统缓存、开发工具链缓存、诊断日志与废纸篓。",
            "One-click removal": "一键安全移除",
            "Only Apple starts up": "仅有 Apple 系统服务随开机启动",
            "Only projects untouched for 30+ days and clean in Git are pre-selected by default.": "默认仅预选超过 30 天未修改且 Git 工作区无未提交更改的项目。",
            "Open ClearMyMac": "打开 ClearMyMac",
            "Open Photo & PDF Metadata Scrubber": "打开照片与 PDF 元数据净化器",
            "Open Scrubber": "打开净化器",
            "Open System Settings → General → Software Update and install the pending update — macOS purges the installer automatically afterward.": "打开“系统设置 → 通用 → 软件更新”完成更新安装后，macOS 会自动清除暂存安装包。",
            "Opt-In Non-App-Store Update Checker": "非 App Store 应用可选更新检查器",
            "Opt-in": "手动可选",
            "Opt-in check-only mode · zero background network activity when closed": "按需仅检查模式 · 关闭后零后台网络活动",
            "Opt-in local Messages media archive; kept unselected by default to protect chat photos.": "“信息”本地媒体附件（手动可选）；默认不勾选以保护聊天照片。",
            "Opt-in local iOS/iPadOS backup; kept unselected by default so you only remove old device backups.": "本地 iOS/iPadOS 设备备份（手动可选）；默认不勾选，仅在您确认清理旧备份时移除。",
            "Opt-in memories, transcripts & local models": "可选清理的记忆库、对话记录与本地大模型",
            "Opt-in update checker for non-App-Store apps (offline by default)": "非 App Store 应用的可选更新检查器（默认离线）",
            "Orphan leftovers from previously deleted apps": "已删除应用遗留的孤立残留文件",
            "Orphaned — binary missing": "孤立项 — 可执行文件已不存在",
            "Other": "其他",
            "PDF Author & Producer Scrubber": "PDF 作者与生成器信息抹除",
            "Parallel git checkouts from Claude Code, Codex & Cursor.": "来自 Claude Code、Codex 与 Cursor 的并行 Git 工作副本。",
            "Paste or inspect a URL with tracking parameters…": "粘贴或检查包含追踪参数的链接…",
            "Pending macOS Update Package Staged on Disk": "磁盘上暂存了待安装的 macOS 更新包",
            "Perceptual similar & burst photos": "感知哈希相似照片与连拍优选",
            "Performance": "性能优化",
            "Persistence Audit": "驻留与广告软件审计",
            "Photo & PDF Metadata Scrubber": "照片与 PDF 元数据净化器",
            "Photo EXIF & GPS Stripper": "照片 EXIF 与 GPS 抹除器",
            "Pixel resolution & color profiles stay intact.": "像素分辨率与色彩配置文件保持无损不变。",
            "Plain-Language \"System Data\" Explainer": "通俗解读 macOS“系统数据”",
            "Plain-language breakdown of macOS System Data & known storage bugs": "通俗解读 macOS“系统数据”与已知存储膨胀问题",
            "Play macOS sound effects on scan & cleanup completion": "扫描与清理完成时播放 macOS 音效",
            "Power": "电源",
            "Power adapter": "外接电源供电",
            "Preferences": "偏好设置",
            "Preparing AI tools scan…": "正在准备扫描 AI 工具…",
            "Preparing map…": "正在准备空间地图…",
            "Preparing removal…": "正在准备移除…",
            "Preparing…": "正在准备…",
            "Privacy": "隐私数据",
            "Privacy Traces": "隐私痕迹",
            "Privacy traces & hijacker policy audit": "隐私痕迹与浏览器劫持策略审计",
            "Protection": "隐私与防护",
            "Pulled Ollama models in ~/.ollama/models (opt-in)": "~/.ollama/models 中拉取的 Ollama 本地模型（手动可选）",
            "Quit": "退出",
            "Quit ClearMyMac": "退出 ClearMyMac",
            "Quit asks apps to exit first, then force-quits stubborn ones — unsaved work may be lost.": "退出会先请求应用正常关闭，无响应时再强制退出 — 请先保存未完成的工作。",
            "Rarely changed": "极少变动",
            "Read Clipboard": "读取剪贴板",
            "Read-only footprint of virtual Linux & macOS disks hidden inside ~/Library/Containers. Kept protected from automated deletion so container volumes are never wiped by accident.": "位于 ~/Library/Containers 内的虚拟机与容器磁盘体积（只读展示，防止误删容器数据卷）。",
            "Reading your apps…": "正在读取应用程序…",
            "Rebuildable developer toolchain cache; source repositories and credentials remain untouched.": "可自动重建的开发工具链缓存；源代码仓库与凭据不受任何影响。",
            "Rebuilt automatically by Xcode on your next build; source code and project settings are untouched.": "下次编译时由 Xcode 自动重建，源代码与项目配置毫发无损。",
            "Rebuilt automatically by apps & CLIs — never logs you out.": "由应用与命令行工具自动重建 — 绝不会退出您的登录态。",
            "Recent": "近期",
            "Recent Items": "最近使用的项目",
            "Recent items, download history and website data apps keep about you.": "最近使用的项目、下载历史以及应用在本地保留的网站数据。",
            "Reclaim gigabytes from Claude Code, ChatGPT & Codex, Gemini, Grok, AI editors, and agent git worktrees — without touching logins, API keys, or rules.": "在不触碰登录态、API 密钥与规则文件的前提下，从 Claude Code、ChatGPT/Codex、Gemini、Grok、AI 编辑器与代理 Git 工作树中释放数 GB 空间。",
            "Refresh": "刷新",
            "Refresh Local App List (Offline)": "刷新本地应用列表（离线）",
            "Regenerable media preview/render cache; project files and chat histories are never touched.": "可自动再生的媒体预览与渲染缓存；项目工程文件与聊天记录绝不会被触碰。",
            "Regenerable video render caches and messaging media caches.": "可自动重建的视频渲染缓存与聊天媒体缓存。",
            "Release Page ↗": "发布页面 ↗",
            "Remove": "移除",
            "Remove All Leftovers": "移除全部残留",
            "Remove Selected": "移除所选项目",
            "Remove Startup Items": "移除启动项",
            "Remove exclusion": "移除此排除项",
            "Remove selected items?": "要移除所选项目吗？",
            "Removed apps left nothing behind.": "已卸载的应用没有留下任何残留。",
            "Removing selected items…": "正在移除所选项目…",
            "Restore": "恢复",
            "Restore items still in macOS Trash, review why each item was safe, or export a plain-text log.": "一键恢复仍保留在废纸篓中的项目、查看每项清理的安全依据，或导出纯文本审计日志。",
            "Restored": "已恢复",
            "Restored item back to its original path.": "已将项目恢复至原始路径。",
            "Retry": "重试",
            "Reveal": "显示",
            "Reveal in Finder": "在访达中显示",
            "Reveals the .app bundle alongside all ~/Library caches, preferences, and containers": "显示 .app 应用包及其在 ~/Library 中的所有缓存、偏好设置与容器",
            "Review": "查看",
            "Review All": "查看全部",
            "Review Caches": "查看缓存",
            "Review Manually": "建议手动确认",
            "Review Startup Items": "查看启动项",
            "Review Traces": "查看隐私痕迹",
            "Review Web Push Alerts": "查看网页推送通知",
            "Review in Smart Care → System Data & Backups if you already use iCloud Backup.": "如果您已开启 iCloud 云备份，可在“智能清理 → 系统数据与设备备份”中按需清理旧备份。",
            "Right-click to reveal or exclude": "右键可在访达中显示或排除",
            "Rule-based 100% offline audit of LaunchAgents, LaunchDaemons, Browser Managed Policies, PAC Proxies, and Configuration Profiles. Every flag discloses its exact rule ID and reason.": "100% 离线规则化审计 LaunchAgents、LaunchDaemons、浏览器托管策略、PAC 代理与描述文件，每条告警均公开精确规则 ID 与原因。",
            "Run Smart Care": "运行智能清理",
            "Run two or more Smart Care scans over time to see which caches or folders grew since your previous scan.": "运行两次或更多次智能清理扫描后，此处将显示自上次扫描以来增长的缓存与目录。",
            "Runaway Crash Report Log Accumulation": "崩溃报告日志异常堆积",
            "Safari extensions need Full Disk Access to be listed": "列出 Safari 扩展需要授予完全磁盘访问权限",
            "Safe in Smart Care": "可在智能清理中安全清理",
            "Safe to Thin": "可安全精简",
            "Safe to clean DerivedData & old DeviceSupport in Smart Care.": "可在“智能清理”中安全清理 DerivedData 与旧版真机支持包。",
            "Safe to clean via Smart Care — apps rebuild active caches automatically.": "可通过“智能清理”安全清除 — 应用会自动重建所需缓存。",
            "Safe to rebuild": "安全可重建",
            "Safety & Cleanup": "安全与清理策略",
            "Sanitize & Copy Clean Link": "净化并复制干净链接",
            "Save Clean Copies": "另存为干净副本",
            "Saved Application State": "已保存的应用状态",
            "Scam browser push alert revoker": "欺诈浏览器推送通知拦截器",
            "Scan": "扫描",
            "Scan Again": "重新扫描",
            "Scan Current Tool": "扫描当前工具",
            "Scan complete": "扫描完成",
            "Scanning AI tools & worktrees…": "正在扫描 AI 工具与工作树…",
            "Scanning Photos Library…": "正在扫描照片图库…",
            "Scans ~/Pictures, Desktop & Downloads offline. Optionally include your macOS Apple Photos Library via PhotoKit.": "离线扫描“图片”、“桌面”与“下载”，也可按需通过 PhotoKit 扫描系统“照片”图库。",
            "Schedule & Alerts": "定时与提醒",
            "Scheduled Preview Scans": "定时预览扫描",
            "Scrub EXIF": "抹除 EXIF",
            "Scrub In-Place (Trash Originals)": "原位净化（原件移入废纸篓）",
            "Searching related files…": "正在查找关联文件…",
            "See exactly what fills your disk, folder by folder — then dig in and remove in one click.": "逐层直观查看占用磁盘空间的文件夹，一键深入定位并安全清理。",
            "Select 30d+ Clean Only": "仅选闲置 30 天以上且 Git 干净项目",
            "Select All": "全选",
            "Select Items": "选择项目",
            "Select Items to Clean": "选择要清理的项目",
            "Select Leftovers": "选择残留项",
            "Select Orphaned/Flagged": "选择孤立/异常项",
            "Select Risky Only": "仅选高风险网站",
            "Select Safe": "仅选安全项",
            "Select all": "全选",
            "Select apps to quit": "选择要退出的应用",
            "Select caches first": "请先选择缓存",
            "Select items first": "请先选择项目",
            "Select items to remove": "选择要移除的项目",
            "Select push sites first": "请先选择推送网站",
            "Select snapshots to thin": "选择要精简的快照",
            "Settings": "设置",
            "Settings & Exclusions (⌘,)": "设置与排除项 (⌘,)",
            "Sharpest Best Shot stays protected": "最清晰的最佳照片将自动保留",
            "Show Wi-Fi name": "显示 Wi-Fi 名称",
            "Show in Finder": "在访达中显示",
            "Show or hide the sidebar (⌃⌘S)": "显示或隐藏侧边栏 (⌃⌘S)",
            "Shrink oversized images (ImageIO) and high-bitrate videos (hardware HEVC) 100% on-device. Every untouched original is moved to macOS Trash first and logged in Cleanup History.": "100% 在本机压缩大体积图片（ImageIO）与高码率视频（硬件 HEVC），原文件会先安全移入废纸篓并记录到清理历史。",
            "Similar Photos": "相似照片",
            "Size bars at a glance": "直观容量占比条",
            "Smaller items": "较小项目",
            "Smart Care": "智能清理",
            "Smart Care is running…": "智能清理正在运行…",
            "Snapshots & VMs": "快照与虚拟机",
            "Sound effects on/off": "开启/关闭音效",
            "Space Lens": "空间透镜",
            "Sparse Linux & VM disk images (such as Docker.raw, OrbStack, UTM, or Parallels) grow inside ~/Library/Containers and appear as System Data.": "Docker.raw、OrbStack、UTM 或 Parallels 等虚拟磁盘文件存储在 ~/Library/Containers 中，会被计入“系统数据”。",
            "Speed Test": "网速测试",
            "Squeeze": "压缩",
            "Stale metadata": "失效元数据",
            "Start Over": "重新开始",
            "Start over — back to the Space Lens start page": "重新开始 — 返回空间透镜起始页",
            "Startup Items": "启动项",
            "Stop": "停止",
            "Storage map ready to explore": "空间地图已就绪",
            "Strip GPS coordinates, camera serials and PDF author tags locally, or clean utm_* & fbclid trackers from copied links.": "在本地抹除照片 GPS 坐标、相机序列号与 PDF 作者信息，或一键清除剪贴板链接中的 utm_*、fbclid 等追踪参数。",
            "Strip utm_*, fbclid, gclid & tracking tags from clipboard URL": "从剪贴板链接中剥离 utm_*、fbclid、gclid 等追踪参数",
            "Strips hidden tracking parameters (utm_*, fbclid, gclid, igshid, si, mc_eid, mkt_tok, ref_) locally before you share links.": "分享链接前在本地自动剥离 utm_*、fbclid、gclid、igshid 等隐藏追踪参数。",
            "Suspicious": "可疑",
            "Suspicious path": "可疑路径",
            "Sweep large & old downloads, exact duplicates, stale developer build folders (node_modules, target, .venv), and similar photos.": "清扫大文件与旧下载、SHA-256 完全重复项、闲置开发构建目录（node_modules、target、.venv）、相似连拍照片与大体积媒体。",
            "Sweeping for junk…": "正在扫描系统垃圾…",
            "Switch to a non-video wallpaper in System Settings → Wallpaper if you need this SSD space back permanently.": "如需永久收回这部分 SSD 空间，请在“系统设置 → 墙纸”中切换为静态图片壁纸。",
            "Sync cache": "同步缓存",
            "Sync caches": "同步缓存",
            "System": "系统",
            "System Data": "系统数据",
            "System Data & Backups": "系统数据与设备备份",
            "System Default": "跟随系统语言",
            "System Junk": "系统垃圾",
            "System LaunchAgent": "系统级 LaunchAgent",
            "System LaunchDaemon": "系统级守护进程",
            "System caches & Trash bins": "系统缓存与废纸篓",
            "Temporary application cache; macOS and apps regenerate needed cache files automatically.": "临时应用缓存；macOS 与应用程序会在需要时自动重建。",
            "Temporary thumbnails, web caches, and diagnostic logs stored in ~/Library/Caches and ~/Library/Logs. macOS counts all of ~/Library inside System Data.": "存储在 ~/Library/Caches 和 ~/Library/Logs 中的缩略图、网页缓存与诊断日志；macOS 会将整个 ~/Library 计入“系统数据”。",
            "Test Again": "重新测速",
            "Testing…": "正在测速…",
            "The app and its traces are gone.": "应用及其残留已清理完毕。",
            "Thin older snapshots safely in Performance → Snapshots & VMs.": "可在“性能优化 → 快照与虚拟机”中安全精简旧的本地快照。",
            "Tick apps to uninstall several at once · expand one to review its related files": "勾选应用可批量卸载 · 展开单行可查看关联文件",
            "Tools": "工具",
            "Transcodes high-bitrate video on-device to hardware HEVC and moves the original to macOS Trash first.": "在本机通过硬件加速转码为高压缩率 HEVC 视频，并将原视频先安全移入废纸篓。",
            "Translations for languages you don't use.": "当前未使用的应用语言翻译包。",
            "Trash Bins": "废纸篓",
            "Try Again": "重试",
            "Uncommitted edits": "存在未提交修改",
            "Uncommitted git edits": "未提交的 Git 修改",
            "Uninstall": "卸载",
            "Uninstall Selected": "卸载所选应用",
            "Uninstall apps cleanly together with hidden ~/Library preferences, caches, and containers.": "干净卸载应用程序，并一并清理 ~/Library 中隐藏的偏好设置、缓存与容器。",
            "Uninstall apps or drop any .app to inspect leftovers": "彻底卸载应用，或拖入 .app 立即检查关联残留",
            "Unsigned": "未签名",
            "Unused apps": "长期未用应用",
            "Updates (Opt-In)": "更新检查（可选）",
            "Upgrade Cask": "升级 Cask",
            "Uptime": "运行时间",
            "Use Applications → Leftovers and AI Tools to remove orphaned data safely.": "可通过“应用程序 → 卸载残留”和“AI 工具”安全清理孤立数据。",
            "User LaunchAgent": "用户级 LaunchAgent",
            "VM & Sandboxes": "虚拟机与沙箱",
            "Versioned Electron V8 snapshots & downloaded extension packages": "历史版本 Electron V8 快照与已下载扩展安装包",
            "Videos, archives, and photos received in Messages or opened in Mail are cached inside ~/Library.": "在“信息”中接收或在“邮件”中打开过的视频、压缩包与照片会缓存在 ~/Library 中。",
            "Web Push Alerts": "网页推送通知",
            "Web push alerts, privacy traces, extensions & EXIF/link scrubber": "网页推送拦截、驻留审计、隐私痕迹、扩展与 EXIF/链接净化",
            "Websites permitted to send desktop notifications across Safari, Chrome, Brave, Edge, Arc and Firefox.": "在 Safari、Chrome、Brave、Edge、Arc 与 Firefox 中获准发送桌面通知的网站。",
            "Weekly": "每周",
            "What Changed Since Last Scan": "自上次扫描以来的空间变化",
            "Why safe: SHA-256 content-verified copies — one original copy is always preserved.": "安全说明：经 SHA-256 内容校验完全一致 — 始终保留一份原始文件。",
            "Wi-Fi": "Wi-Fi",
            "Wipe Clipboard": "清空剪贴板",
            "Working…": "正在处理…",
            "Xcode, Simulators & Device Symbols": "Xcode、模拟器与真机调试符号",
            "Xcode, SwiftPM, npm, pnpm, Cargo, Gradle & uv": "Xcode、SwiftPM、npm、pnpm、Cargo、Gradle 与 uv",
            "Your Mac has breathing room again.": "您的 Mac 已重获充裕空间。",
            "Your browsers run without add-ons.": "您的浏览器未安装任何扩展插件。",
            "Your heaviest apps": "占用空间最大的应用",
            "Your space map has been updated.": "磁盘空间地图已更新。",
            "all categories": "所有分类",
            "allowed to send browser desktop push alerts": "获准发送浏览器桌面推送通知",
            "app starts with your Mac": "个应用随 Mac 开机启动",
            "apps not opened in over 2 months": "个超过 2 个月未打开的应用",
            "apps start with your Mac": "个应用随 Mac 开机启动",
            "apps you can manage": "个可管理的应用",
            "apps, largest first": "个应用（按体积从大到小）",
            "click to go back": "点击返回上级",
            "estimated savings from on-device ImageIO & hardware HEVC compression": "设备端 ImageIO 与硬件 HEVC 压缩预计可省空间",
            "extensions installed across your browsers · click to remove": "浏览器中已安装的扩展体积 · 勾选即可移除",
            "found": "已发现",
            "hover a slice": "悬停扇区查看详情",
            "iCloud Drive Sync Metadata Bloat": "iCloud 云盘同步元数据膨胀",
            "iCloud Drive, Dropbox, Google Drive & OneDrive caches": "iCloud Drive、Dropbox、Google Drive 与 OneDrive 本地缓存",
            "iCloud Drive, Dropbox, Google Drive and OneDrive aren't set up on this Mac.": "此 Mac 上尚未配置 iCloud Drive、Dropbox、Google Drive 或 OneDrive。",
            "iCloud's background sync daemon (bird) has accumulated an oversized local session database.": "iCloud 后台同步服务（bird）积累了体积异常庞大的本地会话数据库。",
            "in AI tools & agents": "AI 工具与智能体占用",
            "in Macintosh HD": "位于 Macintosh HD",
            "in files over 100 MB": "超过 100 MB 的大型文件",
            "in files untouched for 365+ days": "超过 365 天未打开的陈旧文件",
            "in installer files (Downloads and Desktop)": "位于“下载”和“桌面”的安装包",
            "in leftovers from uninstalled apps": "已卸载应用遗留的残留文件",
            "in rebuildable node_modules, target, .venv, .next & Pods folders": "可随时重建的 node_modules、target、.venv、.next 与 Pods 目录",
            "in visually similar burst & near-duplicate photos (64-bit dHash)": "64 位感知哈希识别的相似连拍照片",
            "in your home folder": "位于个人主目录",
            "kept": "保留",
            "macOS downloads 4K live wallpaper videos into /Library/Application Support/com.apple.idleassetsd/Customer and counts them as System Data.": "macOS 会将 4K 动态壁纸视频下载到 idleassetsd 目录中，并计入“系统数据”。",
            "macOS groups caches, developer runtimes, VM disks, iOS backups, and APFS snapshots into one grey bar. Here is what is inside yours.": "macOS 将应用缓存、开发工具、虚拟机磁盘、iOS 备份与 APFS 快照全部归入一条灰色“系统数据”条中。以下是您本机的真实构成：",
            "macOS idleassetsd has cached multiple gigabytes of 4K aerial screen-saver videos under System Data.": "macOS 的 idleassetsd 服务在“系统数据”中缓存了数 GB 的 4K 航拍屏保视频。",
            "macOS keeps hourly APFS point-in-time snapshots on your internal SSD even when your backup drive isn't plugged in, preventing deleted files from freeing disk blocks immediately.": "即使未连接外置备份盘，macOS 也会在内置 SSD 上保留每小时 APFS 本地快照，导致删除大文件后空间不会立即释放。",
            "macOS shares Wi-Fi names only with apps allowed to use Location": "macOS 仅向获准使用“定位服务”的应用提供 Wi-Fi 名称",
            "no sync caches need clearing": "无需清理同步缓存",
            "of cloud files on this Mac": "本地云盘文件占用",
            "of clutter found": "可整理杂物文件",
            "of junk found": "可清理垃圾",
            "offline rule-based audit across LaunchAgents, Daemons, browser policies & PAC proxies": "针对 LaunchAgents、Daemons、浏览器策略与 PAC 代理的 100% 离线规则审计",
            "privacy trace found": "项隐私痕迹",
            "privacy traces found": "项隐私痕迹",
            "removable apps": "个可移除应用",
            "removed": "移除",
            "retrievable privacy traces on this Mac": "此 Mac 上可清理的隐私浏览与使用痕迹",
            "running processes": "个运行中进程",
            "startup items": "个启动项",
            "strip photo GPS/EXIF, PDF author history, and URL tracking tags 100% offline": "100% 离线抹除照片 GPS/EXIF、PDF 作者历史与 URL 追踪标签",
            "suspicious push alert site": "个可疑推送通知网站",
            "suspicious push alert sites": "个可疑推送通知网站",
            "updates found · check-only by default": "个可用更新 · 默认仅检查不自动安装",
            "wasted by exact duplicate copies": "完全重复副本占用的冗余空间",
            "~/.grok/cache (preserves auth.json & config.toml)": "~/.grok/cache（保留 auth.json 与 config.toml）"
        ]
    ]
}

@MainActor
public func L(_ text: String) -> String {
    AppLocalizer.shared.tr(text)
}

extension Section {
    @MainActor
    var localizedTitle: String {
        AppLocalizer.shared.tr(rawValue)
    }
}
