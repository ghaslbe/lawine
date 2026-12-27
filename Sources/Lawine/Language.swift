import Foundation

/// Sprache der Oberfläche; Standard ist die Systemsprache, Umschalten im Menü mit G
enum Language {
    static var english: Bool = {
        if let s = UserDefaults.standard.string(forKey: "sprache") { return s == "en" }
        return !(Locale.preferredLanguages.first ?? "en").hasPrefix("de")
    }()
    static func toggle() { english.toggle(); UserDefaults.standard.set(english ? "en" : "de", forKey: "sprache") }
}
func tr(_ de: String, _ en: String) -> String { Language.english ? en : de }
/// Dezimalzahl mit Komma bzw. Punkt
func dec(_ v: Float) -> String { let s = String(format: "%.1f", v); return Language.english ? s : s.replacingOccurrences(of: ".", with: ",") }
