import SwiftUI
import UIKit
import Combine

/// The single source of truth for the whole app. Owns daily goals, currency,
/// streaks, unlocked hen skins and all the gameplay/fitness logic. Persists to
/// UserDefaults and rolls over automatically at the start of a new day.
@MainActor
final class AppModel: ObservableObject {

    // Daily metrics
    @Published var goals: [DailyGoal] = Catalog.defaultGoals()

    // Progression / meta
    @Published var totalSteps: Int = 0
    @Published var eggs: Int = 0                    // in-game currency
    @Published var streak: Int = 0
    @Published var bestStreak: Int = 0
    @Published var hasFinishedSprint: Bool = false
    @Published var totalSprints: Int = 0

    // Collectibles
    @Published var unlocked: Set<String> = ["hen_run"]
    @Published var selectedHen: String = "hen_run"
    @Published var newlyUnlocked: HenReward? = nil

    // Profile avatar photo (camera or library) — file lives in Documents,
    // only the path is persisted.
    @Published var customAvatarPath: String? = nil

    // Live device steps (not persisted, merged into the steps goal)
    @Published var deviceSteps: Int = 0
    private var manualSteps: Int = 0

    // Settings
    @Published var remindersOn: Bool = true

    let allRewards = Catalog.allRewards()
    private var currentDayKey: String = ""
    private var lastActiveDayKey: String = ""

    private let store = UserDefaults.standard
    private let saveKey = "ths.save.v1"

    init() {
        load()
        rolloverIfNeeded()
        recomputeSteps()
        checkUnlocks(announce: false)
        if ProcessInfo.processInfo.arguments.contains("-seedDemo") { seedDemo() }
    }

    /// QA helper: fills the model with lively sample data for screenshots.
    private func seedDemo() {
        manualSteps = 6420
        totalSteps = 41230
        eggs = 320
        streak = 4
        bestStreak = 7
        totalSprints = 12
        hasFinishedSprint = true
        mutate(.steps) { $0.current = 6420 }
        mutate(.activeMinutes) { $0.current = 24 }
        mutate(.water) { $0.current = 5 }
        mutate(.calories) { $0.current = 310 }
        mutate(.stretch) { $0.current = 1 }
        recomputeSteps()
        checkUnlocks(announce: false)
    }

    // MARK: - Derived values

    var stepsGoal: DailyGoal { goals.first { $0.kind == .steps } ?? goals[0] }

    var overallProgress: Double {
        guard !goals.isEmpty else { return 0 }
        return goals.map(\.progress).reduce(0, +) / Double(goals.count)
    }

    var completedGoalsCount: Int { goals.filter(\.isDone).count }
    var allGoalsDone: Bool { goals.allSatisfy(\.isDone) }

    var level: Int { max(1, totalSteps / 5000 + 1) }
    var levelFloor: Int { (level - 1) * 5000 }
    var levelProgress: Double {
        Double(totalSteps - levelFloor) / 5000.0
    }

    var todayCalories: Int { Int(goalValue(.calories)) }
    var todayActiveMinutes: Int { Int(goalValue(.activeMinutes)) }

    func goalValue(_ kind: DailyGoal.Kind) -> Double {
        goals.first { $0.kind == kind }?.current ?? 0
    }

    func isUnlocked(_ id: String) -> Bool { unlocked.contains(id) }

    // MARK: - Actions

    /// Called by the Sprint screen when a run session ends.
    func finishSprint(seconds: Int, steps: Int) {
        addSteps(steps)
        addMinutes(Double(max(1, seconds / 60)))
        addCalories(Double(steps) * 0.045)
        eggs += max(5, steps / 20)
        totalSprints += 1
        hasFinishedSprint = true
        registerActivity()
        checkUnlocks(announce: true)
        save()
    }

    func quickWalk() {   // "+ прогулка" quick action on Today
        addSteps(500)
        addCalories(500 * 0.045)
        addMinutes(4)
        eggs += 10
        registerActivity()
        checkUnlocks(announce: true)
        save()
    }

    func addWater() {
        mutate(.water) { $0.current = min($0.current + 1, $0.target) }
        registerActivity()
        checkUnlocks(announce: true)
        save()
    }

    func toggleStretch() {
        mutate(.stretch) { $0.current = $0.current >= 1 ? 0 : 1 }
        registerActivity()
        checkUnlocks(announce: true)
        save()
    }

    func selectHen(_ id: String) {
        guard unlocked.contains(id) else { return }
        selectedHen = id
        save()
    }

    func dismissUnlock() { newlyUnlocked = nil }

    // MARK: - Avatar photo

    private static let avatarKey = "ths.customAvatarPath"

    func setCustomAvatar(_ image: UIImage) {
        guard let data = image.jpegData(compressionQuality: 0.85) else { return }
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("profile_avatar.jpg")
        do {
            try data.write(to: url, options: .atomic)
            customAvatarPath = url.path
            store.set(url.path, forKey: Self.avatarKey)
        } catch {
            #if DEBUG
            print("[app.model] failed to save avatar: \(error)")
            #endif
        }
    }

    func clearCustomAvatar() {
        if let path = customAvatarPath { try? FileManager.default.removeItem(atPath: path) }
        customAvatarPath = nil
        store.removeObject(forKey: Self.avatarKey)
    }

    func resetProgress() {
        goals = Catalog.defaultGoals()
        totalSteps = 0
        eggs = 0
        streak = 0
        bestStreak = 0
        hasFinishedSprint = false
        totalSprints = 0
        unlocked = ["hen_run"]
        selectedHen = "hen_run"
        manualSteps = 0
        deviceSteps = 0
        lastDeviceContribution = 0
        lastActiveDayKey = ""
        save()
    }

    // Device pedometer feed
    func updateDeviceSteps(_ steps: Int) {
        deviceSteps = max(deviceSteps, steps)
        recomputeSteps()
        totalStepsSyncIfNeeded()
        checkUnlocks(announce: false)
    }

    // MARK: - Internal mutation helpers

    private func addSteps(_ n: Int) {
        manualSteps += n
        totalSteps += n
        recomputeSteps()
    }

    private func addMinutes(_ m: Double) {
        mutate(.activeMinutes) { $0.current = min($0.current + m, $0.target) }
    }

    private func addCalories(_ c: Double) {
        mutate(.calories) { $0.current = min($0.current + c, $0.target) }
    }

    private func recomputeSteps() {
        let total = Double(manualSteps + deviceSteps)
        mutate(.steps) { $0.current = min(total, $0.target) }
    }

    private var lastDeviceContribution = 0
    private func totalStepsSyncIfNeeded() {
        // count device steps toward all-time total only for the new delta
        let delta = deviceSteps - lastDeviceContribution
        if delta > 0 {
            totalSteps += delta
            lastDeviceContribution = deviceSteps
        }
    }

    private func mutate(_ kind: DailyGoal.Kind, _ change: (inout DailyGoal) -> Void) {
        guard let idx = goals.firstIndex(where: { $0.kind == kind }) else { return }
        change(&goals[idx])
    }

    private func registerActivity() {
        let today = Self.dayKey(Date())
        guard today != lastActiveDayKey else { return }
        let yesterday = Self.dayKey(Calendar.current.date(byAdding: .day, value: -1, to: Date())!)
        if lastActiveDayKey == yesterday {
            streak += 1
        } else {
            streak = 1
        }
        bestStreak = max(bestStreak, streak)
        lastActiveDayKey = today
    }

    private func checkUnlocks(announce: Bool) {
        var toUnlock: [String] = []
        if hasFinishedSprint { toUnlock.append("hen_happy") }
        if totalSteps >= 20000 { toUnlock.append("hen_turbo") }
        if allGoalsDone { toUnlock.append("hen_victory") }
        if streak >= 3 { toUnlock.append("hen_tired") }

        for id in toUnlock where !unlocked.contains(id) {
            unlocked.insert(id)
            if announce, let reward = allRewards.first(where: { $0.id == id }) {
                newlyUnlocked = reward
            }
        }
    }

    // MARK: - Day rollover

    private func rolloverIfNeeded() {
        let today = Self.dayKey(Date())
        if currentDayKey != today {
            // If the user skipped more than a day, reset the streak.
            let yesterday = Self.dayKey(Calendar.current.date(byAdding: .day, value: -1, to: Date())!)
            if !currentDayKey.isEmpty && lastActiveDayKey != yesterday && lastActiveDayKey != today {
                streak = 0
            }
            currentDayKey = today
            manualSteps = 0
            deviceSteps = 0
            lastDeviceContribution = 0
            goals = goals.map { g in
                var g = g; g.current = 0; return g
            }
            save()
        }
    }

    static func dayKey(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    // MARK: - Persistence

    private struct Snapshot: Codable {
        var goals: [DailyGoal]
        var totalSteps: Int
        var eggs: Int
        var streak: Int
        var bestStreak: Int
        var hasFinishedSprint: Bool
        var totalSprints: Int
        var unlocked: [String]
        var selectedHen: String
        var manualSteps: Int
        var remindersOn: Bool
        var currentDayKey: String
        var lastActiveDayKey: String
    }

    private func save() {
        let snap = Snapshot(
            goals: goals, totalSteps: totalSteps, eggs: eggs, streak: streak,
            bestStreak: bestStreak, hasFinishedSprint: hasFinishedSprint,
            totalSprints: totalSprints, unlocked: Array(unlocked),
            selectedHen: selectedHen, manualSteps: manualSteps,
            remindersOn: remindersOn, currentDayKey: currentDayKey,
            lastActiveDayKey: lastActiveDayKey
        )
        if let data = try? JSONEncoder().encode(snap) {
            store.set(data, forKey: saveKey)
        }
    }

    func persist() { save() }

    private func load() {
        guard let data = store.data(forKey: saveKey),
              let snap = try? JSONDecoder().decode(Snapshot.self, from: data)
        else { return }
        goals = snap.goals
        totalSteps = snap.totalSteps
        eggs = snap.eggs
        streak = snap.streak
        bestStreak = snap.bestStreak
        hasFinishedSprint = snap.hasFinishedSprint
        totalSprints = snap.totalSprints
        unlocked = Set(snap.unlocked)
        unlocked.insert("hen_run")
        selectedHen = snap.selectedHen
        manualSteps = snap.manualSteps
        remindersOn = snap.remindersOn
        currentDayKey = snap.currentDayKey
        lastActiveDayKey = snap.lastActiveDayKey

        if let path = store.string(forKey: Self.avatarKey), FileManager.default.fileExists(atPath: path) {
            customAvatarPath = path
        }
    }
}
