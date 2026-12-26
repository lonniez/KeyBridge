import Foundation

/// 极简零依赖中英双语本地化助手（自动跟随 macOS 系统首选语言，支持 KEYBRIDGE_LANG=en/zh 覆写）
enum L10n {
    static let isChinese: Bool = {
        if let override = ProcessInfo.processInfo.environment["KEYBRIDGE_LANG"]?.lowercased() {
            return override.hasPrefix("zh")
        }
        guard let first = Locale.preferredLanguages.first?.lowercased() else { return false }
        return first.hasPrefix("zh")
    }()

    static func t(_ zh: String, _ en: String) -> String {
        isChinese ? zh : en
    }
}
