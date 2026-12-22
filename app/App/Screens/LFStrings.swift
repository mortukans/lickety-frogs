import Foundation

/// Texts by the keys of strings.en.json. The String Catalog (Localizable.xcstrings) holds the same keys;
/// strings.en.json in the bundle is the fallback, so a key never shows up raw on screen.
/// Placeholders are written `{n}`, `{p}`, ... exactly as in the design files.
enum LFText {
    private static let fallback: [String: String] = {
        guard let url = Bundle.main.url(forResource: "strings.en", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: String] else { return [:] }
        return object.merging(LFText.extra) { first, _ in first }
    }()

    /// Texts the design files do not have yet. Also in Localizable.xcstrings.
    static let extra: [String: String] = [
        "ad.none": "No ad available right now",
        "ad.early": "The ad was closed early, so there is no reward.",
        "buy.thanks": "Thank you! It is yours now.",
        "buy.pending": "Your purchase is waiting for approval.",
        "buy.failed": "The purchase did not go through. You can try again.",
        "buy.restored": "Your purchase is active again.",
        "buy.notfound": "No earlier purchase was found.",
        "net.offline": "The shop needs the internet. Check your connection.",
        "net.retry": "Try again",
        "net.loading": "Loading prices",
        "rem.title": "Want a reminder when tomorrow's picture is ready?",
        "rem.yes": "Yes, please",
        "rem.no": "No thanks",
        "rem.denied": "Allow notifications for this game in the Settings app.",
        "pay.year.only": "{p} a year",
        "pay.terms.yearonly": "{p} per year. Renews automatically until you cancel in your App Store settings.",
        "set.manage": "Manage subscription",
        "set.policy": "Privacy policy",
        "gallery.empty": "Win a level and its picture shows up here.",
        "gallery.replay": "Play again",
        "a11y.coins": "{n} coins",
        "a11y.stars": "{n} of 3 stars",
        "a11y.progress": "{n} percent eaten",
        "a11y.gus": "Gus the frog",
        "a11y.pad.locked": "Level {n}, locked",
        "a11y.pad.level": "Level {n}, {s} stars",
        "a11y.hat.on": "{h}, worn",
        "a11y.selected": "Selected",
        "hats.bought": "New hat!",
        "shop.boxgot": "2 of each booster added",
    ]

    static func t(_ key: String, _ values: [String: CustomStringConvertible] = [:]) -> String {
        var text = NSLocalizedString(key, tableName: nil, bundle: .main, value: "\u{1}", comment: "")
        if text == "\u{1}" || text == key {
            text = fallback[key] ?? extra[key] ?? key
        }
        for (name, value) in values {
            text = text.replacingOccurrences(of: "{\(name)}", with: value.description)
        }
        return text
    }

    /// 2480 -> "2 480", the way the prototype writes coin amounts.
    static func number(_ value: Int) -> String {
        let digits = String(abs(value))
        var out = ""
        for (index, char) in digits.enumerated() {
            if index > 0, (digits.count - index) % 3 == 0 { out.append("\u{2009}") }
            out.append(char)
        }
        return value < 0 ? "-" + out : out
    }
}

/// Short form for views.
func L(_ key: String, _ values: [String: CustomStringConvertible] = [:]) -> String {
    return LFText.t(key, values)
}
