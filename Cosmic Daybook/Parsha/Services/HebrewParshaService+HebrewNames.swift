// HebrewParshaService+HebrewNames.swift
// Each parsha's name in Hebrew, for the This week sheet ("Miketz · מקץ").

import Foundation

extension HebrewParshaService {

    private static let hebrewNames: [String: String] = [
        "bereishit": "בראשית", "noach": "נח", "lech-lecha": "לך לך", "vayera": "וירא",
        "chayei-sarah": "חיי שרה", "toldot": "תולדות", "vayetzei": "ויצא", "vayishlach": "וישלח",
        "vayeshev": "וישב", "miketz": "מקץ", "vayigash": "ויגש", "vayechi": "ויחי",
        "shemot": "שמות", "vaera": "וארא", "bo": "בא", "beshalach": "בשלח", "yitro": "יתרו",
        "mishpatim": "משפטים", "terumah": "תרומה", "tetzaveh": "תצוה", "ki-tisa": "כי תשא",
        "vayakhel": "ויקהל", "pekudei": "פקודי", "vayikra": "ויקרא", "tzav": "צו", "shemini": "שמיני",
        "tazria": "תזריע", "metzora": "מצורע", "acharei-mot": "אחרי מות", "kedoshim": "קדושים",
        "emor": "אמור", "behar": "בהר", "bechukotai": "בחקתי", "bamidbar": "במדבר", "naso": "נשא",
        "behaalotecha": "בהעלתך", "shelach": "שלח", "korach": "קרח", "chukat": "חקת", "balak": "בלק",
        "pinchas": "פינחס", "matot": "מטות", "masei": "מסעי", "devarim": "דברים",
        "vaetchanan": "ואתחנן", "eikev": "עקב", "reeh": "ראה", "shoftim": "שופטים",
        "ki-teitzei": "כי תצא", "ki-tavo": "כי תבוא", "nitzavim": "נצבים", "vayelech": "וילך",
        "haazinu": "האזינו", "vzot-haberachah": "וזאת הברכה"
    ]

    /// The parsha's name in Hebrew; a combined week joins its two halves.
    /// Nil for a key this list doesn't know.
    static func hebrewName(forKey key: String) -> String? {
        if let name = hebrewNames[key] { return name }
        guard let pair = doubledPairs.first(where: { $0.combined == key }),
              let first = hebrewNames[pair.first], let second = hebrewNames[pair.second] else { return nil }
        return "\(first)–\(second)"
    }
}
