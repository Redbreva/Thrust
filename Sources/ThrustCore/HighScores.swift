import BBCHighScores
import Foundation

public struct HighScoreEntry: BBCHighScoreRecord {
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
    private let store: BBCHighScoreStore<HighScoreEntry>

    public var entries: [HighScoreEntry] { store.entries }

    public init(url: URL? = HighScoreStore.defaultURL()) {
        self.store = BBCHighScoreStore(
            fileURL: url,
            maxEntries: Self.capacity,
            defaultHighest: 0,
            seed: Self.defaults
        )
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
        BBCHighScoreStore<HighScoreEntry>.defaultURL(appFolder: "Thrust")
    }

    public func qualifies(_ score: Int) -> Bool {
        store.qualifies(score)
    }

    /// Inserts the score and returns its position, or nil if it did not make the table.
    @discardableResult
    public func insert(_ entry: HighScoreEntry) -> Int? {
        guard store.qualifies(entry.score) else { return nil }
        var e = entry
        e.initials = String(e.initials.uppercased().prefix(3))
        return store.insert(e)
    }
}
