import Foundation

/// Texts of the play field by key ("combo.1", "play.wait"). The String Catalog wins; strings.en.json is the fallback.
/// "{n}"-style placeholders are filled from `values`.
enum PlayText {
    private static let missing = "\u{1}missing"
    private static let fallback: [String: String] = {
        guard let url = Bundle.main.url(forResource: "strings.en", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        var flat: [String: String] = [:]
        func walk(_ value: Any, _ prefix: String) {
            if let text = value as? String {
                flat[prefix] = text
            } else if let dictionary = value as? [String: Any] {
                for (key, inner) in dictionary { walk(inner, prefix.isEmpty ? key : prefix + "." + key) }
            }
        }
        walk(object, "")
        return flat
    }()

    static func t(_ key: String, _ values: [String: String] = [:]) -> String {
        var text = Bundle.main.localizedString(forKey: key, value: missing, table: nil)
        if text == missing || text == key { text = fallback[key] ?? key }
        for (name, value) in values { text = text.replacingOccurrences(of: "{\(name)}", with: value) }
        return text
    }

    static func t(_ key: String, n: Int) -> String { return t(key, ["n": String(n)]) }

    /// "red", "sky" ... for VoiceOver.
    static func colorName(_ color: Int) -> String {
        return CandyColor(rawValue: color)?.assetName ?? ""
    }
}
