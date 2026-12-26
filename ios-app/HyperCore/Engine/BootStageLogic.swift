import Foundation

/// Log-driven boot stages. No total is inferred across batches with different units.
enum BootStage: Equatable, Sendable {
    case starting, loading, shaders, pipelines, warmed, waiting
    case prebuild(done: Int?, total: Int, finished: Bool)

    /// Late library compilation and background warm-up messages do not rewind the visible stage.
    func accepts(_ next: BootStage) -> Bool {
        switch next {
        case .starting: return false
        case .loading: return self == .starting
        case .shaders: return self == .starting || self == .loading
        case .pipelines, .warmed: return self == .starting || self == .loading || self == .shaders || self == .pipelines
        case .waiting:
            if case .prebuild = self { return false }  // keep its final pair count
            return true
        case .prebuild(let done, let total, _):
            if case .prebuild(let previous, let count, let finished) = self, total == count {
                return !finished && (done ?? -1) >= (previous ?? -1)
            }
            return true
        }
    }

    private static let progressRegex = try? NSRegularExpression(pattern: #"pipeline prepare: (\d+) of (\d+) lines"#)
    private static let finishedRegex = try? NSRegularExpression(pattern: #"pipeline prepare: (\d+) lines \("#)
    private static let pairRegex = try? NSRegularExpression(pattern: #"pipeline prebuild(?:: (\d+) shader pairs of |: (\d+) of (\d+) pairs\b| done: (\d+) pairs\b)"#)

    /// No fixed stage count: a cache hit can skip a phase, and a second prebuild can follow a full warm-up bar.
    static func stageSignal(in text: String, progress: (done: Int, total: Int)?) -> BootStage? {
        if text.contains("pipeline prebuild"), let matches = pairRegex?.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            for match in matches.reversed() {
                func number(_ index: Int) -> Int? { Range(match.range(at: index), in: text).flatMap { Int(text[$0]) } }
                if let n = number(4), n > 0 { return .prebuild(done: n, total: n, finished: true) }
                if let x = number(2), let n = number(3), n > 0, x <= n { return .prebuild(done: x, total: n, finished: false) }
                if let n = number(1), n > 0 { return .prebuild(done: nil, total: n, finished: false) }
            }
        }
        if text.contains("pipeline prebuild: no prebuild pairs") || text.contains("pipeline prewarm tail: started in the background") { return .waiting }
        if let progress { return progress.done == progress.total ? .warmed : .pipelines }
        if text.contains("pipeline prepare: the prewarm lists hold nothing to build") { return .waiting }
        if text.contains("pipeline prepare:") { return .pipelines }
        if text.contains("shader libraries") { return .shaders }
        if text.contains("[dm] main: base ") { return .loading }
        return nil
    }

    /// The last pipeline progress in `text`: `pipeline prepare: X of N lines done after …` gives (X, N), the closing `pipeline prepare: N lines (…) in … s` gives (N, N). `head X of Y lines done` has
    /// no `pipeline prepare: <digit>` and is not matched. nil when the text has neither.
    static func pipelineProgress(in text: String) -> (done: Int, total: Int)? {
        var best: (at: Int, done: Int, total: Int)?
        let whole = NSRange(text.startIndex..., in: text)
        func int(_ m: NSTextCheckingResult, _ i: Int) -> Int? { Range(m.range(at: i), in: text).flatMap { Int(text[$0]) } }
        for m in progressRegex?.matches(in: text, range: whole) ?? [] {
            if let x = int(m, 1), let n = int(m, 2), n > 0, x <= n, m.range.location >= (best?.at ?? 0) { best = (m.range.location, x, n) }
        }
        for m in finishedRegex?.matches(in: text, range: whole) ?? [] {
            if let n = int(m, 1), n > 0, m.range.location >= (best?.at ?? 0) { best = (m.range.location, n, n) }
        }
        return best.map { ($0.done, $0.total) }
    }
}

/// Only the engine's explicit archive counters for the last launch that reached its first frame.
/// These describe the prepare batch, not a hit rate for the game or the size of the on-disk archive.
struct BootArchiveSample: Equatable, Sendable {
    let indexed: Int
    let compiled: Int

    private static let counters = try? NSRegularExpression(pattern: #"pipeline prepare: \d+ lines \([^\r\n]*archive compile-only: (\d+) indexed, (\d+) compiled\b"#)

    static func parse(_ text: String) -> Self? {
        guard text.contains("archive compile-only:"),
              let match = counters?.matches(in: text, range: NSRange(text.startIndex..., in: text)).last,
              let a = Range(match.range(at: 1), in: text), let indexed = Int(text[a]),
              let b = Range(match.range(at: 2), in: text), let compiled = Int(text[b]) else { return nil }
        return Self(indexed: indexed, compiled: compiled)
    }

    private static func key(_ id: String) -> String { "lastBootArchive.\(id.uppercased())" }

    static func record(_ sample: Self?, for id: String, defaults: UserDefaults = .standard) {
        guard !id.isEmpty else { return }
        if let sample {
            defaults.set([sample.indexed, sample.compiled], forKey: key(id))
        } else {
            defaults.removeObject(forKey: key(id))
        }
    }

    static func last(for id: String, defaults: UserDefaults = .standard) -> Self? {
        guard let values = defaults.array(forKey: key(id)) as? [Int], values.count == 2,
              values.allSatisfy({ $0 >= 0 }) else { return nil }
        return Self(indexed: values[0], compiled: values[1])
    }
}
