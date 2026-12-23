import Foundation

private actor ControlledProvider: TranslationProvider {
    private var calls: [CheckedContinuation<TranslationResult, Error>] = []

    var callCount: Int { calls.count }

    func translate(_ request: TranslationRequest) async throws -> TranslationResult {
        try await withCheckedThrowingContinuation { calls.append($0) }
    }

    func complete(_ index: Int, result: Result<TranslationResult, Error>) {
        calls[index].resume(with: result)
    }
}

@main
@MainActor
struct UsageStatisticsChecks {
    static func main() async throws {
        verifyHeatmapLevels()
        let container = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let file = container.appendingPathComponent(".ben/usage-stats.json")
        let domain = "Ben.UsageStatisticsChecks.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: domain)!
        defer {
            try? FileManager.default.removeItem(at: container)
            defaults.removePersistentDomain(forName: domain)
        }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        let start = calendar.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: 23))!
        var clock = start
        var zone = calendar.timeZone
        func advance(_ days: Int) { clock = calendar.date(byAdding: .day, value: days, to: clock)! }
        func makeStore() -> UsageStatistics {
            UsageStatistics(fileURL: file, defaults: defaults, now: { clock }, timeZone: { zone })
        }

        let statistics = makeStore()
        let initial = statistics.summary(at: clock)
        precondition(statistics.storageError == nil && initial.today == 0 && initial.lastSevenDays == 0)
        precondition(initial.weeks.count == 26 && initial.weeks.allSatisfy { $0.count == 7 })
        precondition(initial.weeks.dropLast().last?[6].count == nil && initial.weeks.last?[1].isFuture == true)
        precondition(initial.weeks.last?[0].date == calendar.startOfDay(for: start))
        statistics.recordSuccess()
        clock = start.addingTimeInterval(2 * 3600)
        statistics.recordSuccess()
        precondition(statistics.summary(at: clock).today == 1 && statistics.summary(at: clock).lastSevenDays == 2)
        zone = TimeZone(secondsFromGMT: 0)!
        precondition(statistics.summary(at: clock).today == 1)
        zone = calendar.timeZone

        statistics.setEnabled(false)
        advance(1)
        let reopened = makeStore()
        reopened.recordSuccess()
        precondition(!reopened.isEnabled && reopened.summary(at: clock).today == nil)
        advance(1)
        reopened.setEnabled(true)
        let resumed = reopened.summary(at: clock)
        precondition(resumed.today == 0 && resumed.lastSevenDays == 2 && resumed.weeks.last?[2].count == nil)
        reopened.recordSuccess()
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! [String: Any]
        precondition(Set(json.keys) == ["schemaVersion", "startedOn", "dailyCounts", "pauses"])
        precondition((json["dailyCounts"] as? [String: Int]) == ["2026-12-14": 1, "2026-12-15": 1, "2026-12-17": 1])
        let fileAttributes = try FileManager.default.attributesOfItem(atPath: file.path)
        let directoryAttributes = try FileManager.default.attributesOfItem(atPath: file.deletingLastPathComponent().path)
        precondition(fileAttributes[.posixPermissions] as? Int == 0o600)
        precondition(directoryAttributes[.posixPermissions] as? Int == 0o700)

        advance(365)
        let retained = makeStore()
        let pruned = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! [String: Any]
        precondition((pruned["dailyCounts"] as? [String: Int])?.isEmpty == true)
        retained.setEnabled(false)
        retained.clear()
        precondition(!retained.isEnabled && retained.summary(at: clock).lastSevenDays == nil)
        retained.setEnabled(true)
        precondition(retained.summary(at: clock).today == 0)

        let corrupt = Data("not JSON".utf8)
        try corrupt.write(to: file)
        let damaged = makeStore()
        damaged.recordSuccess()
        let unchanged = try Data(contentsOf: file)
        precondition(damaged.storageError != nil && unchanged == corrupt)
        damaged.clear()
        precondition(damaged.storageError == nil && damaged.summary(at: clock).today == 0)

        try await verifyTranslationHook(damaged, defaults: defaults, date: clock)
        print("Usage statistics: day boundaries, time zone, pause, retention, reload, clear, corruption and translation counting passed")
    }

    private static func verifyHeatmapLevels() {
        func levels(_ counts: [Int?]) -> [Int: Int] {
            let days = counts.map { UsageStatistics.Day(date: .now, count: $0, isFuture: false) }
            return UsageStatistics.Summary(today: nil, lastSevenDays: nil, weeks: [days]).heatmapLevels
        }

        precondition(levels([nil, 0]) == [0: 0])
        precondition(levels([12, 12]) == [0: 0, 12: 1])
        precondition(levels([20, 11, 12, 12, 15, .max, nil]) == [0: 0, 11: 1, 12: 2, 15: 3, 20: 4, .max: 5])
        let highUsage = levels(Array(11...80))
        let ordered = (11...80).compactMap { highUsage[$0] }
        precondition(ordered == ordered.sorted() && Set(ordered) == Set(1...5))
    }

    private static func verifyTranslationHook(_ statistics: UsageStatistics, defaults: UserDefaults, date: Date) async throws {
        let provider = ControlledProvider()
        let model = TranslationViewModel(provider: provider, defaults: defaults, usageStatistics: statistics)
        let result = TranslationResult(originalText: "Hello", translatedText: "你好", sourceLanguage: "en",
                                       targetLanguage: "zh-Hans", providerID: "microsoft")
        model.beginTranslation(text: "Hello")
        try await waitUntil { await provider.callCount == 1 }
        model.beginTranslation(text: "World")
        try await waitUntil { await provider.callCount == 2 }
        await provider.complete(0, result: .success(result))
        await provider.complete(1, result: .success(result))
        try await waitUntil { !model.isBusy }
        precondition(statistics.summary(at: date).today == 1)

        model.beginTranslation(text: "Hello")
        try await waitUntil { await provider.callCount == 3 }
        await provider.complete(2, result: .success(result))
        try await waitUntil { !model.isBusy }
        precondition(statistics.summary(at: date).today == 2)

        model.beginTranslation(text: "Hello")
        try await waitUntil { await provider.callCount == 4 }
        await provider.complete(3, result: .failure(TranslationServiceError.networkUnavailable))
        try await waitUntil { !model.isBusy }
        precondition(statistics.summary(at: date).today == 2)

        model.beginTranslation(text: "Hello")
        try await waitUntil { await provider.callCount == 5 }
        model.cancel()
        await provider.complete(4, result: .success(result))
        model.beginTranslation(text: "Hello")
        try await waitUntil { await provider.callCount == 6 }
        await provider.complete(5, result: .failure(TranslationServiceError.networkUnavailable))
        try await waitUntil { !model.isBusy }
        precondition(statistics.summary(at: date).today == 2)

        defaults.set(TranslationDirection.english.rawValue, forKey: "translationDirection")
        model.beginTranslation(text: "Hello")
        precondition(model.errorMessage == "原文已是目标语言。" && statistics.summary(at: date).today == 2)
        model.selectProvider(.google)
        let calls = await provider.callCount
        precondition(calls == 6 && statistics.summary(at: date).today == 2)
    }

    private static func waitUntil(_ condition: () async -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        while !(await condition()) {
            guard .now < deadline else { throw CocoaError(.coderInvalidValue) }
            try await Task.sleep(for: .milliseconds(2))
        }
    }
}
