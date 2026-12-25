import Foundation

/// Launch-only pipeline preparation. `auto` means the engine's heuristic, not inheritance.
/// Only a missing pso_head follows the app setting. The former 8% option is still readable.
enum StartupWarmup: String {
    case follow, fast = "5", smart = "auto", full = "100", legacyEight = "8"

    static let appKey = "global_pso_head"
    static let gameKey = "pso_head"
    static let globalOptions: [Self] = [.fast, .smart, .full]
    static let gameOptions: [Self] = [.follow] + globalOptions

    static func global(_ raw: String?) -> Self {
        let key = raw?.prefix { $0 != "#" }.trimmingCharacters(in: .whitespaces) ?? ""
        guard let mode = Self(rawValue: key), globalOptions.contains(mode) else { return .full }
        return mode
    }

    static func game(_ raw: String?) -> Self {
        Self(rawValue: raw ?? "") ?? .follow
    }

    func stepped(_ delta: Int) -> Self {
        let choices = Self.gameOptions
        guard let i = choices.firstIndex(of: self) else { return .follow }
        return choices[(i + (delta < 0 ? -1 : 1) + choices.count) % choices.count]
    }
}

/// Mirrors `global_game_preset` in the boot chain. `auto` is never written to a game's profile.
enum GlobalGamePreset: String, CaseIterable {
    case auto, quality, performance, balanced, stable, eco = "performance_8gb", framegen2x = "framegen_2x", memory, coolboost

    // One order for every quick picker and the in-game controller. Auto is a reset action;
    // existing CoolBoost selections still resolve, but belong in experimental settings.
    static let tiers: [Self] = [.quality, .performance, .balanced, .stable, .eco, .framegen2x]
    static var resetIndex: Int { tiers.count }
    static var overlayCount: Int { tiers.count + 1 }

    static let key = "global_game_preset"

    init(setting: String?) {
        let raw = setting?.prefix { $0 != "#" }.trimmingCharacters(in: .whitespaces) ?? ""
        self = Self(rawValue: raw) ?? .auto
    }

    func resolved(for id: String) -> String {
        guard self == .auto else { return rawValue }
        // Preserve the upstream memory exception only when no global profile was selected.
        return id.uppercased() == "0400486024DEC000" ? Self.memory.rawValue : "standard"
    }

    static func explicitPreset(in rows: [(String, String)]) -> String? {
        guard let row = rows.last(where: { ["DM_PRESET", "PRESET"].contains($0.0.uppercased()) }), !row.1.isEmpty else { return nil }
        return row.1
    }
}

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
