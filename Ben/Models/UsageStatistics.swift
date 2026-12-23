import Combine
import Foundation

@MainActor
final class UsageStatistics: ObservableObject {
    struct Day {
        let date: Date
        let count: Int?
        let isFuture: Bool
    }

    struct Summary {
        let today: Int?
        let lastSevenDays: Int?
        let weeks: [[Day]]

        static let weekCount = 26
        static let positiveLevels = 1...5

        var heatmapLevels: [Int: Int] {
            let counts = Set(weeks.joined().compactMap(\.count).filter { $0 > 0 }).sorted()
            var levels = [0: 0]
            for (rank, count) in counts.enumerated() {
                let position = Double(rank) / Double(max(1, counts.count - 1))
                levels[count] = 1 + Int((position * Double(Self.positiveLevels.count - 1)).rounded())
            }
            return levels
        }
    }

    private struct Pause: Codable, Equatable {
        var from: String
        var until: String?

        func contains(_ day: String) -> Bool {
            from <= day && (until.map { day < $0 } ?? true)
        }
    }

    private struct History: Codable, Equatable {
        var schemaVersion = 1
        var startedOn: String
        var dailyCounts: [String: Int] = [:]
        var pauses: [Pause] = []

        func count(on day: String) -> Int? {
            if let count = dailyCounts[day] { return count }
            return day >= startedOn && !pauses.contains { $0.contains(day) } ? 0 : nil
        }
    }

    private static let enabledKey = "usageStatisticsEnabled"
    private static let retentionDays = 365
    private let fileURL: URL
    private let defaults: UserDefaults
    private let now: () -> Date
    private let timeZone: () -> TimeZone
    @Published private(set) var isEnabled: Bool
    @Published private(set) var storageError: String?
    @Published private var history: History?
    private var canWrite = true

    init(fileURL: URL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".ben", isDirectory: true).appendingPathComponent("usage-stats.json"),
         defaults: UserDefaults = .standard, now: @escaping () -> Date = { .now },
         timeZone: @escaping () -> TimeZone = { .current }) {
        self.fileURL = fileURL
        self.defaults = defaults
        self.now = now
        self.timeZone = timeZone
        isEnabled = defaults.object(forKey: Self.enabledKey) == nil || defaults.bool(forKey: Self.enabledKey)
        do {
            let decoded = try JSONDecoder().decode(History.self, from: Data(contentsOf: fileURL))
            guard decoded.schemaVersion == 1, decoded.dailyCounts.values.allSatisfy({ $0 > 0 }) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            history = decoded
            let calendar = calendar
            let date = now()
            var retained = decoded
            prune(&retained, at: date, calendar: calendar)
            if retained != decoded { save(retained) }
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            if isEnabled {
                save(History(startedOn: dayKey(now(), calendar: calendar)))
            }
        } catch {
            canWrite = false
            storageError = "无法读取本机统计文件。已保留原文件；可清空后重新开始。"
        }
    }

    func recordSuccess() {
        guard isEnabled, canWrite else { return }
        let calendar = calendar
        let date = now()
        let day = dayKey(date, calendar: calendar)
        var next = history ?? History(startedOn: day)
        next.startedOn = min(next.startedOn, day)
        let count = next.dailyCounts[day, default: 0]
        guard count < Int.max else { return }
        next.dailyCounts[day] = count + 1
        prune(&next, at: date, calendar: calendar)
        save(next)
    }

    func setEnabled(_ enabled: Bool) {
        guard enabled != isEnabled else { return }
        if enabled, !canWrite { return }
        let calendar = calendar
        let date = now()
        let day = dayKey(date, calendar: calendar)
        if canWrite {
            var next = history ?? History(startedOn: day)
            if enabled {
                if let pause = next.pauses.last, pause.until == nil {
                    next.pauses.removeLast()
                    if pause.from < day { next.pauses.append(Pause(from: pause.from, until: day)) }
                }
            } else if next.pauses.last?.until != nil || next.pauses.isEmpty {
                let tomorrow = calendar.date(byAdding: .day, value: 1, to: date) ?? date
                next.pauses.append(Pause(from: dayKey(tomorrow, calendar: calendar), until: nil))
            }
            prune(&next, at: date, calendar: calendar)
            if !save(next), enabled { return }
        }
        defaults.set(enabled, forKey: Self.enabledKey)
        isEnabled = enabled
    }

    func clear() {
        let day = dayKey(now(), calendar: calendar)
        var next = History(startedOn: day)
        if !isEnabled { next.pauses = [Pause(from: day, until: nil)] }
        if save(next) { canWrite = true }
    }

    func summary(at date: Date) -> Summary {
        let calendar = calendar
        let today = calendar.startOfDay(for: date)
        let todayKey = dayKey(today, calendar: calendar)
        let monday = calendar.dateInterval(of: .weekOfYear, for: today)?.start ?? today
        let weeks = (1...Summary.weekCount).map { week in
            (0..<7).compactMap { weekday -> Day? in
                let offset = (week - Summary.weekCount) * 7 + weekday
                guard let day = calendar.date(byAdding: .day, value: offset, to: monday) else { return nil }
                let key = dayKey(day, calendar: calendar)
                let isFuture = key > todayKey
                return Day(date: day, count: isFuture ? nil : history?.count(on: key), isFuture: isFuture)
            }
        }
        let recent = (0..<7).compactMap { offset -> Int? in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else { return nil }
            return history?.count(on: dayKey(day, calendar: calendar))
        }
        let total = recent.reduce(0) { sum, count in
            let (result, overflow) = sum.addingReportingOverflow(count)
            return overflow ? Int.max : result
        }
        return Summary(today: history?.count(on: todayKey), lastSevenDays: recent.isEmpty ? nil : total, weeks: weeks)
    }

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone()
        calendar.firstWeekday = 2
        return calendar
    }

    private func dayKey(_ date: Date, calendar: Calendar) -> String {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", components.year ?? 1, components.month ?? 1, components.day ?? 1)
    }

    private func prune(_ history: inout History, at date: Date, calendar: Calendar) {
        guard let oldest = calendar.date(byAdding: .day, value: -(Self.retentionDays - 1), to: date) else { return }
        let cutoff = dayKey(oldest, calendar: calendar)
        history.startedOn = max(history.startedOn, cutoff)
        history.dailyCounts = history.dailyCounts.filter { $0.key >= cutoff }
        history.pauses = history.pauses.compactMap { pause in
            if let until = pause.until, until <= cutoff { return nil }
            return Pause(from: max(cutoff, pause.from), until: pause.until)
        }
    }

    @discardableResult
    private func save(_ next: History) -> Bool {
        do {
            let manager = FileManager.default
            let directory = fileURL.deletingLastPathComponent()
            try manager.createDirectory(at: directory, withIntermediateDirectories: true,
                                        attributes: [.posixPermissions: 0o700])
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(next).write(to: fileURL, options: .atomic)
            try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
            history = next
            storageError = nil
            return true
        } catch {
            storageError = "无法保存本机统计。请检查 ~/.ben 的读写权限。"
            return false
        }
    }
}
