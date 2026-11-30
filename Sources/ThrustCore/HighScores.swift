import Foundation

public struct HighScoreEntry: Codable, Sendable, Equatable {
    public var initials: String
    public var score: Int
    public var planet: Int

    public init(initials: String, score: Int, planet: Int) {
        self.initials = initials
        self.score = score
        self.planet = planet
    }
}

/// Top-8 table stored as JSON in Application Support/Thrust.
public final class HighScoreStore {
    public static let capacity = 8
    public private(set) var entries: [HighScoreEntry]
    private let url: URL?

    public init(url: URL? = HighScoreStore.defaultURL()) {
        self.url = url
        if let url, let data = try? Data(contentsOf: url),
           let saved = try? JSONDecoder().decode([HighScoreEntry].self, from: data) {
            entries = saved
        } else {
            entries = HighScoreStore.defaults
        }
        entries.sort { $0.score > $1.score }
    }

    public static let defaults: [HighScoreEntry] = [
        HighScoreEntry(initials: "ACE", score: 30_000, planet: 6),
        HighScoreEntry(initials: "ORB", score: 25_000, planet: 5),
        HighScoreEntry(initials: "VEX", score: 20_000, planet: 4),
        HighScoreEntry(initials: "KIT", score: 15_000, planet: 3),
        HighScoreEntry(initials: "RAY", score: 10_000, planet: 2),
        HighScoreEntry(initials: "SAL", score: 7_500, planet: 2),
        HighScoreEntry(initials: "JET", score: 5_000, planet: 1),
        HighScoreEntry(initials: "MAX", score: 2_500, planet: 1)
    ]

    public static func defaultURL() -> URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        return base.appendingPathComponent("Thrust", isDirectory: true).appendingPathComponent("highscores.json")
    }

    public func qualifies(_ score: Int) -> Bool {
        score > 0 && (entries.count < HighScoreStore.capacity || score > (entries.last?.score ?? 0))
    }

    /// Inserts the score and returns its position, or nil if it did not make the table.
    @discardableResult
    public func insert(_ entry: HighScoreEntry) -> Int? {
        guard qualifies(entry.score) else { return nil }
        var e = entry
        e.initials = String(e.initials.uppercased().prefix(3))
        let index = entries.firstIndex { $0.score < e.score } ?? entries.count
        entries.insert(e, at: index)
        if entries.count > HighScoreStore.capacity { entries.removeLast(entries.count - HighScoreStore.capacity) }
        save()
        return index < HighScoreStore.capacity ? index : nil
    }

    private func save() {
        guard let url else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(entries) {
            try? data.write(to: url, options: .atomic)
        }
    }
}
