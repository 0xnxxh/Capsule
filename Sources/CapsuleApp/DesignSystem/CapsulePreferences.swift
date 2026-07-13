import Foundation
import SwiftUI

enum AppPreferenceKeys {
    static let appearanceMode = "capsule.appearanceMode"
    static let language = "capsule.language"
    static let sidebarExpanded = "capsule.sidebarExpanded"
}

enum AppearanceMode: String, Codable, CaseIterable, Sendable {
    case system
    case light
    case dark

    init(storedValue: String?) {
        self = storedValue.flatMap(Self.init(rawValue:)) ?? .system
    }

    var preferredColorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

enum AppLanguage: String, Codable, CaseIterable, Sendable {
    case system
    case english
    case simplifiedChinese

    init(storedValue: String?) {
        self = storedValue.flatMap(Self.init(rawValue:)) ?? .system
    }

    var localeOverride: Locale? {
        switch self {
        case .system: nil
        case .english: Locale(identifier: "en_US")
        case .simplifiedChinese: Locale(identifier: "zh_Hans_CN")
        }
    }

    var locale: Locale {
        localeOverride ?? .autoupdatingCurrent
    }
}

final class AppPreferenceStore {
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var appearanceMode: AppearanceMode {
        get {
            AppearanceMode(
                storedValue: defaults.string(
                    forKey: AppPreferenceKeys.appearanceMode
                )
            )
        }
        set {
            defaults.set(
                newValue.rawValue,
                forKey: AppPreferenceKeys.appearanceMode
            )
        }
    }

    var language: AppLanguage {
        get {
            AppLanguage(
                storedValue: defaults.string(forKey: AppPreferenceKeys.language)
            )
        }
        set {
            defaults.set(newValue.rawValue, forKey: AppPreferenceKeys.language)
        }
    }

    /// User-controlled Application Sidebar chrome. Geometry still decides whether
    /// an expanded sidebar can dock or must use an overlay.
    var sidebarExpanded: Bool {
        get {
            if defaults.object(forKey: AppPreferenceKeys.sidebarExpanded) == nil {
                return true
            }
            return defaults.bool(forKey: AppPreferenceKeys.sidebarExpanded)
        }
        set {
            defaults.set(newValue, forKey: AppPreferenceKeys.sidebarExpanded)
        }
    }
}
