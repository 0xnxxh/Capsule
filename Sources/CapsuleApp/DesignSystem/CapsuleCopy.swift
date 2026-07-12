import Foundation

enum CapsuleCopy {
    static func localized(_ key: String, locale: Locale) -> String {
        localizedBundle(for: locale).localizedString(
            forKey: key,
            value: key,
            table: "Localizable"
        )
    }

    static func localized(_ key: String) -> String {
        localized(key, locale: .autoupdatingCurrent)
    }

    static func formatted(
        _ key: String,
        locale: Locale,
        _ arguments: CVarArg...
    ) -> String {
        String(
            format: localized(key, locale: locale),
            locale: locale,
            arguments: arguments
        )
    }

    private static func localizedBundle(for locale: Locale) -> Bundle {
        let language = locale.language.languageCode?.identifier
        let localization = language == "zh" ? "zh-Hans" : "en"
        guard let path = Bundle.module.path(
            forResource: localization,
            ofType: "lproj"
        ), let bundle = Bundle(path: path) else {
            return .module
        }
        return bundle
    }
}
