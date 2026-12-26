import Foundation

/// The same section mapping is used by search, external shortcuts and the advanced sheet.
enum SettingsToolGroup: String, CaseIterable, Hashable {
    case online, storage, signing, system, technical

    static func containing(_ anchor: String) -> Self? {
        switch anchor {
        case "profils", "packs", "moteur": return .online
        case "stockage", "sauvegardes": return .storage
        case "signature", "certificat", "export": return .signing
        case "accessibilite", "games", "console", "icloud": return .system
        case "accel", "metalfx", "memless", "preuves", "hcv", "diagnostic", "logs": return .technical
        default: return nil
        }
    }
}

/// The matching rule of the settings' search fields (pure, unit-tested): every word typed must be found somewhere in the setting's texts,
/// in any order, whatever the case and the accents.
enum SettingsSearchLogic {
    static func fold(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .replacingOccurrences(of: "’", with: "'")
    }

    /// The words of a query; none: the field is empty, the screen is shown as usual.
    static func words(_ query: String) -> [String] {
        fold(query).split(whereSeparator: \.isWhitespace).map(String.init)
    }

    static func matches(_ query: String, texts: [String]) -> Bool {
        matches(words: words(query), texts: texts)
    }

    /// A complete form can reuse the normalized query across all of its rows.
    static func matches(words wanted: [String], texts: [String]) -> Bool {
        guard !wanted.isEmpty else { return true }
        let haystack = fold(texts.joined(separator: "\n"))
        return wanted.allSatisfy { haystack.contains($0) }
    }
}
