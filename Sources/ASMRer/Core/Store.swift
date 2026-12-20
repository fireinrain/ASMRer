import Foundation

struct SavedPlayer: Codable {
    var queue: [QueueItem] = []
    var index = -1
    var position: Double = 0
    var repeatMode: RepeatMode = .off
    var shuffle = false
    var volume: Double = 80
    var speed: Double = 1
}

/// Raw aggregated listening data (port of `StatsData` in `src/store.ts`).
struct StatsData: Codable {
    struct WorkStat: Codable {
        var title: String
        var circle: String
        var vas: [String]
        var seconds: Double
        var plays: Int
        var coverRemote: String?
    }

    struct TrackStat: Codable {
        var title: String
        var workId: Int
        var seconds: Double
        var plays: Int
    }

    struct NamedStat: Codable {
        var name: String
        var seconds: Double
        var plays: Int
    }

    var totalSeconds: Double = 0
    var totalPlays: Int = 0
    var firstPlayedAt: Double?
    var updatedAt: Double = 0
    var works: [String: WorkStat] = [:]
    var tracks: [String: TrackStat] = [:]
    var circles: [String: NamedStat] = [:]
    var vas: [String: NamedStat] = [:]
    var days: [String: Double] = [:]

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        totalSeconds = (try? c.decode(Double.self, forKey: .totalSeconds)) ?? 0
        totalPlays = (try? c.decode(Int.self, forKey: .totalPlays)) ?? 0
        firstPlayedAt = try? c.decodeIfPresent(Double.self, forKey: .firstPlayedAt)
        updatedAt = (try? c.decode(Double.self, forKey: .updatedAt)) ?? 0
        works = (try? c.decode([String: WorkStat].self, forKey: .works)) ?? [:]
        tracks = (try? c.decode([String: TrackStat].self, forKey: .tracks)) ?? [:]
        circles = (try? c.decode([String: NamedStat].self, forKey: .circles)) ?? [:]
        vas = (try? c.decode([String: NamedStat].self, forKey: .vas)) ?? [:]
        days = (try? c.decode([String: Double].self, forKey: .days)) ?? [:]
    }
}

/// Persists history, player state, statistics and account info on disk,
/// mirroring the original extension's `globalState` / `SecretStorage` stores.
@MainActor
final class Store {
    private(set) var history: [HistoryEntry] = []
    private(set) var player = SavedPlayer()
    private(set) var stats = StatsData()

    private var historyDirty = false
    private var playerDirty = false
    private var statsDirty = false
    private var historySave: DispatchWorkItem?
    private var playerSave: DispatchWorkItem?
    private var statsSave: DispatchWorkItem?

    private static let limits: [String: Int] = [
        "works": 2000, "tracks": 5000, "circles": 2000, "vas": 2000,
    ]

    init() {
        history = Self.load([HistoryEntry].self, from: AppPaths.history) ?? []
        player = Self.load(SavedPlayer.self, from: AppPaths.state) ?? SavedPlayer()
        stats = Self.load(StatsData.self, from: AppPaths.stats) ?? StatsData()
    }

    private static func load<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private func write<T: Encodable>(_ value: T, to url: URL) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(value) else { return }
        try? data.write(to: url, options: .atomic)
    }

    // MARK: - Auth

    var token: String? { Keychain.load() }

    func saveToken(_ token: String?, user: UserInfo?, apiBaseUrl: String) {
        if let token, !token.isEmpty {
            Keychain.save(token)
        } else {
            Keychain.delete()
        }
        var state: [String: Any] = ["apiBaseUrl": apiBaseUrl]
        if let user {
            state["user"] = [
                "loggedIn": user.loggedIn, "name": user.name, "group": user.group,
                "recommenderUuid": user.recommenderUuid, "isGuest": user.isGuest,
            ]
        }
        if let data = try? JSONSerialization.data(withJSONObject: state) {
            try? data.write(to: AppPaths.support.appendingPathComponent("auth.json"), options: .atomic)
        }
    }

    func loadUser() -> UserInfo? {
        guard let data = try? Data(contentsOf: AppPaths.support.appendingPathComponent("auth.json")),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let user = object["user"] as? [String: Any] else { return nil }
        return UserInfo(
            loggedIn: user["loggedIn"] as? Bool ?? false,
            name: user["name"] as? String ?? "guest",
            group: user["group"] as? String ?? "guest",
            recommenderUuid: user["recommenderUuid"] as? String ?? "",
            isGuest: user["isGuest"] as? Bool ?? true
        )
    }

    // MARK: - History

    func addHistory(_ work: WorkSummary, trackTitle: String) {
        history.removeAll { $0.work.id == work.id }
        history.insert(
            HistoryEntry(work: work, trackTitle: trackTitle, playedAt: Date().timeIntervalSince1970 * 1000),
            at: 0
        )
        if history.count > 200 { history = Array(history.prefix(200)) }
        historyDirty = true
        scheduleHistorySave()
    }

    func clearHistory() {
        history.removeAll()
        historyDirty = true
        scheduleHistorySave()
    }

    private func scheduleHistorySave() {
        historySave?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.historyDirty else { return }
            self.write(self.history, to: AppPaths.history)
            self.historyDirty = false
        }
        historySave = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: item)
    }

    // MARK: - Player

    func savePlayer(_ value: SavedPlayer) {
        player = value
        playerDirty = true
        playerSave?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.playerDirty else { return }
            self.write(self.player, to: AppPaths.state)
            self.playerDirty = false
        }
        playerSave = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: item)
    }

    // MARK: - Stats

    private func prune<T>(_ table: [String: T], limit: Int, seconds: (T) -> Double) -> [String: T] {
        guard table.count > limit + 200 else { return table }
        let sorted = table.sorted { seconds($0.value) < seconds($1.value) }
        var result = table
        for (key, _) in sorted.prefix(table.count - limit) { result.removeValue(forKey: key) }
        return result
    }

    func recordPlay(work: WorkSummary, trackTitle: String) {
        let now = Date().timeIntervalSince1970 * 1000
        stats.totalPlays += 1
        if stats.firstPlayedAt == nil { stats.firstPlayedAt = now }
        stats.updatedAt = now

        let key = String(work.id)
        var entry = stats.works[key] ?? StatsData.WorkStat(
            title: work.title, circle: work.circleName, vas: work.vas, seconds: 0, plays: 0,
            coverRemote: work.coverRemoteUrl
        )
        entry.title = work.title
        entry.circle = work.circleName
        entry.vas = work.vas
        if let cover = work.coverRemoteUrl, !cover.isEmpty { entry.coverRemote = cover }
        entry.plays += 1
        stats.works[key] = entry

        if !work.circleName.isEmpty {
            var circle = stats.circles[work.circleName] ?? .init(name: work.circleName, seconds: 0, plays: 0)
            circle.plays += 1
            stats.circles[work.circleName] = circle
        }
        for va in work.vas {
            var named = stats.vas[va] ?? .init(name: va, seconds: 0, plays: 0)
            named.plays += 1
            stats.vas[va] = named
        }
        let trackKey = "\(work.id):\(trackTitle)"
        var track = stats.tracks[trackKey] ?? .init(title: trackTitle, workId: work.id, seconds: 0, plays: 0)
        track.plays += 1
        stats.tracks[trackKey] = track

        stats.works = prune(stats.works, limit: Self.limits["works"]!, seconds: { $0.seconds })
        stats.tracks = prune(stats.tracks, limit: Self.limits["tracks"]!, seconds: { $0.seconds })
        stats.circles = prune(stats.circles, limit: Self.limits["circles"]!, seconds: { $0.seconds })
        stats.vas = prune(stats.vas, limit: Self.limits["vas"]!, seconds: { $0.seconds })
        scheduleStatsSave()
    }

    func addListening(seconds: Double, workId: Int, trackTitle: String) {
        guard seconds > 0, seconds <= 60 else { return }
        stats.totalSeconds += seconds
        stats.updatedAt = Date().timeIntervalSince1970 * 1000
        let day = Self.dayKey(Date())
        stats.days[day, default: 0] += seconds
        let key = String(workId)
        if var work = stats.works[key] {
            work.seconds += seconds
            stats.works[key] = work
            if !work.circle.isEmpty, var circle = stats.circles[work.circle] {
                circle.seconds += seconds
                stats.circles[work.circle] = circle
            }
            for va in work.vas {
                if var named = stats.vas[va] {
                    named.seconds += seconds
                    stats.vas[va] = named
                }
            }
        }
        let trackKey = "\(workId):\(trackTitle)"
        if var track = stats.tracks[trackKey] {
            track.seconds += seconds
            stats.tracks[trackKey] = track
        }
        scheduleStatsSave()
    }

    private static func dayKey(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    private func scheduleStatsSave() {
        statsDirty = true
        guard statsSave == nil else { return }
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.statsSave = nil
            guard self.statsDirty else { return }
            self.write(self.stats, to: AppPaths.stats)
            self.statsDirty = false
        }
        statsSave = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: item)
    }

    private static func computeStreak(_ days: [String: Double]) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        var cursor = Date()
        let key = dayKey(cursor)
        if (days[key] ?? 0) <= 0 {
            cursor = calendar.date(byAdding: .day, value: -1, to: cursor) ?? cursor
        }
        var streak = 0
        while (days[dayKey(cursor)] ?? 0) > 0 {
            streak += 1
            cursor = calendar.date(byAdding: .day, value: -1, to: cursor) ?? cursor
        }
        return streak
    }

    func listeningStats(favoriteCount: Int) -> ListeningStats {
        var result = ListeningStats()
        result.totalSeconds = stats.totalSeconds
        result.totalPlays = stats.totalPlays
        result.workCount = stats.works.count
        result.trackCount = stats.tracks.count
        result.circleCount = stats.circles.count
        result.vaCount = stats.vas.count
        result.favoriteCount = favoriteCount
        result.firstPlayedAt = stats.firstPlayedAt
        result.updatedAt = stats.updatedAt
        let dayPairs: [(String, Double)] = stats.days
            .filter { $0.value > 0 }
            .sorted { $0.key < $1.key }
        let recentDays: [(String, Double)] = Array(dayPairs.suffix(60))
        result.days = recentDays.map { StatsDayEntry(day: $0.0, seconds: $0.1) }
        result.activeDays = stats.days.values.filter { $0 > 0 }.count
        result.streak = Self.computeStreak(stats.days)

        var works: [StatsWorkEntry] = []
        for (key, value) in stats.works {
            works.append(StatsWorkEntry(
                workId: Int(key) ?? 0, title: value.title, circle: value.circle,
                coverUrl: value.coverRemote ?? "", coverRemoteUrl: value.coverRemote,
                seconds: value.seconds, plays: value.plays
            ))
        }
        works.sort { $0.seconds == $1.seconds ? $0.plays > $1.plays : $0.seconds > $1.seconds }
        result.topWorks = Array(works.prefix(10))

        let circleValues: [StatsData.NamedStat] = Array(stats.circles.values)
        let vasValues: [StatsData.NamedStat] = Array(stats.vas.values)
        func byTime(_ lhs: StatsData.NamedStat, _ rhs: StatsData.NamedStat) -> Bool {
            lhs.seconds == rhs.seconds ? lhs.plays > rhs.plays : lhs.seconds > rhs.seconds
        }
        let sortedCircles: [StatsData.NamedStat] = circleValues.sorted(by: byTime)
        let sortedVas: [StatsData.NamedStat] = vasValues.sorted(by: byTime)
        result.topCircles = sortedCircles.prefix(10).map {
            StatsNamedEntry(name: $0.name, seconds: $0.seconds, plays: $0.plays)
        }
        result.topVas = sortedVas.prefix(10).map {
            StatsNamedEntry(name: $0.name, seconds: $0.seconds, plays: $0.plays)
        }
        return result
    }

    func resetStats() {
        stats = StatsData()
        statsDirty = true
        scheduleStatsSave()
    }

    func flush() {
        if historyDirty { write(history, to: AppPaths.history); historyDirty = false }
        if playerDirty { write(player, to: AppPaths.state); playerDirty = false }
        if statsDirty { write(stats, to: AppPaths.stats); statsDirty = false }
    }
}
