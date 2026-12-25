import Foundation

/// The rows of a game's settings.tsv a profile covers (`GameSettingsFile.allExplicitRows`; pure: in the logic tests).
enum ExplicitRowsLogic {
    /// `legacyKeys`: current name → older name.  A row is brought to its current name BEFORE the kept keys are left out: « Standard » took `DM_USER` for a
    /// profile's row and put the game back on account 1.
    static func rows(_ rows: [(String, String)], legacyKeys: [String: String], kept: [String]) -> [String: String] {
        var out: [String: String] = [:]
        for (k, v) in rows where k != "DM_PRESET" && k != "PRESET" {
            let canonical = legacyKeys.first(where: { $0.value == k })?.key ?? k
            if !kept.contains(canonical), !kept.contains(k), out[canonical] == nil { out[canonical] = v }
        }
        return out
    }

    /// Unknown host rows and personal settings are not part of a runtime preset.
    static func resetKeys(_ all: [(String, String)], known: Set<String>, legacyKeys: [String: String], kept: [String]) -> [String] {
        let overrides = rows(all, legacyKeys: legacyKeys, kept: kept).keys.filter { known.contains($0) }
        return overrides + ["DM_PRESET", "PRESET"]
    }

    /// Only undo graphics rows the shortcut actually changed. Empty means the old
    /// value was inherited, not an explicit override of the current profile.
    static func heatEdits(shadows: Bool, trilinear: Bool) -> [String: String] {
        var edits: [String: String] = [:]
        if shadows { edits["skip_shadows"] = "rate2" }
        if trilinear { edits["no_trilinear"] = "1" }
        return edits
    }

    static func undoHeat(_ rows: [(String, String)], previous: [String: String]) -> [(String, String)] {
        var result = rows
        for (key, applied) in heatEdits(shadows: true, trilinear: true) {
            guard let old = previous[key], result.first(where: { $0.0 == key })?.1 == applied else { continue }
            result.removeAll { $0.0 == key }
            if !old.isEmpty { result.append((key, old)) }
        }
        return result
    }
}
