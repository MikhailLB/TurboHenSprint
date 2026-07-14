import SwiftUI

/// A daily fitness goal shown on the Goals tab and reflected on Today.
struct DailyGoal: Identifiable, Codable, Equatable {
    enum Kind: String, Codable {
        case steps, activeMinutes, water, calories, stretch
    }

    let id: String
    var kind: Kind
    var title: String
    var subtitle: String
    var icon: String          // SF Symbol
    var colorHex: UInt
    var current: Double
    var target: Double
    var unit: String

    var progress: Double {
        target <= 0 ? 0 : min(current / target, 1)
    }
    var isDone: Bool { current >= target }
    var color: Color { Color(hex: colorHex) }

    var currentText: String {
        unit == "мин" || unit == "шаг" || unit == "ккал" || unit == "ст."
            ? "\(Int(current))" : String(format: "%.0f", current)
    }
    var targetText: String { "\(Int(target))" }
}

/// A collectible hen "skin" / achievement unlocked through activity.
struct HenReward: Identifiable, Codable, Equatable {
    let id: String
    var name: String
    var tagline: String
    var image: String         // asset name (sliced sprite)
    var howToUnlock: String
    var colorHex: UInt

    var color: Color { Color(hex: colorHex) }
}

/// Catalog of default content. Kept in one place for easy tuning.
enum Catalog {
    static func defaultGoals() -> [DailyGoal] {
        [
            DailyGoal(id: "steps", kind: .steps, title: "Steps",
                      subtitle: "Rev up your hen!", icon: "figure.walk",
                      colorHex: 0x6C4CE0, current: 0, target: 8000, unit: "steps"),
            DailyGoal(id: "active", kind: .activeMinutes, title: "Active Time",
                      subtitle: "Minutes on the move", icon: "flame.fill",
                      colorHex: 0xFF4D9D, current: 0, target: 30, unit: "min"),
            DailyGoal(id: "water", kind: .water, title: "Hydration",
                      subtitle: "Glasses of water", icon: "drop.fill",
                      colorHex: 0x22D3EE, current: 0, target: 8, unit: "cups"),
            DailyGoal(id: "calories", kind: .calories, title: "Calories",
                      subtitle: "Energy burned", icon: "bolt.heart.fill",
                      colorHex: 0xFFB020, current: 0, target: 400, unit: "kcal"),
            DailyGoal(id: "stretch", kind: .stretch, title: "Warm-Up",
                      subtitle: "Quick hen stretch", icon: "figure.cooldown",
                      colorHex: 0x27C498, current: 0, target: 1, unit: "done"),
        ]
    }

    static func allRewards() -> [HenReward] {
        [
            HenReward(id: "hen_run", name: "Sprinter", tagline: "The classic racer",
                      image: "hen_run", howToUnlock: "Available from the start",
                      colorHex: 0x6C4CE0),
            HenReward(id: "hen_happy", name: "Day Champ", tagline: "Thumbs up, chick!",
                      image: "hen_happy", howToUnlock: "Finish your first sprint",
                      colorHex: 0x27C498),
            HenReward(id: "hen_turbo", name: "Turbo Mode", tagline: "On fire & full speed",
                      image: "hen_turbo", howToUnlock: "Reach 20,000 total steps",
                      colorHex: 0xFF6B57),
            HenReward(id: "hen_victory", name: "Goal Crusher", tagline: "All goals smashed!",
                      image: "hen_victory", howToUnlock: "Complete all daily goals",
                      colorHex: 0xFFB020),
            HenReward(id: "hen_tired", name: "Marathoner", tagline: "Tired but unstoppable",
                      image: "hen_tired", howToUnlock: "Keep a 3-day streak",
                      colorHex: 0x22D3EE),
        ]
    }
}
