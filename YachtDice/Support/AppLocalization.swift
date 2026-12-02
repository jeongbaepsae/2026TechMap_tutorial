import Foundation
import Observation

enum AppLanguage: String, CaseIterable {
    case system, ko, en

    var title: String {
        switch self {
        case .system: L10n.tr("language.system")
        case .ko: "한국어"
        case .en: "English"
        }
    }
}

@MainActor @Observable
final class AppLocalization {
    static let preferenceKey = "appLanguage"
    static let shared = AppLocalization(observeSystemChanges: true)

    var selection: AppLanguage {
        didSet { defaults.set(selection.rawValue, forKey: Self.preferenceKey) }
    }
    private(set) var systemLanguages: [String]
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let bundles: [String: Bundle]
    @ObservationIgnored private var localeObserver: NSObjectProtocol?

    init(defaults: UserDefaults = .standard,
         systemLanguages: [String] = Locale.preferredLanguages,
         observeSystemChanges: Bool = false) {
        self.defaults = defaults
        self.systemLanguages = systemLanguages
        selection = AppLanguage(rawValue: defaults.string(forKey: Self.preferenceKey) ?? "system") ?? .system
        bundles = Dictionary(uniqueKeysWithValues: ["ko", "en"].compactMap { code in
            guard let path = Bundle.main.path(forResource: code, ofType: "lproj"),
                  let bundle = Bundle(path: path) else { return nil }
            return (code, bundle)
        })
        if observeSystemChanges {
            localeObserver = NotificationCenter.default.addObserver(
                forName: NSLocale.currentLocaleDidChangeNotification, object: nil, queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in self?.refreshSystemLanguages() }
            }
        }
    }

    var languageCode: String {
        guard selection == .system else { return selection.rawValue }
        return Bundle.preferredLocalizations(from: ["en", "ko"], forPreferences: systemLanguages).first ?? "en"
    }

    var locale: Locale { Locale(identifier: languageCode) }

    func refreshSystemLanguages(_ languages: [String] = Locale.preferredLanguages) {
        systemLanguages = languages
    }

    func text(_ key: String, arguments: [CVarArg] = []) -> String {
        let bundle = bundles[languageCode] ?? bundles["en"] ?? .main
        let format = bundle.localizedString(forKey: key, value: nil, table: "Localizable")
        guard !arguments.isEmpty else { return format }
        return String(format: format, locale: locale, arguments: arguments)
    }
}

enum L10n {
    static func tr(_ key: String, _ arguments: CVarArg...) -> String {
        AppLocalization.shared.text(key, arguments: arguments)
    }

    static func people(_ count: Int) -> String {
        tr(count == 1 ? "people.one" : "people.many", count)
    }
}
