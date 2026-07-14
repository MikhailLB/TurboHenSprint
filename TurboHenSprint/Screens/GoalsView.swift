import SwiftUI

struct GoalsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    summaryCard
                    ForEach(model.goals) { goal in GoalCard(goal: goal) }
                    tipCard
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 28)
            }
            .background(
                ZStack {
                    Theme.screenBackground
                    FootprintPattern().opacity(0.05)
                }
                .ignoresSafeArea()
            )
            .navigationTitle("My Goals")
        }
    }

    private var summaryCard: some View {
        HStack(spacing: 18) {
            ZStack {
                ProgressRing(progress: model.overallProgress, gradient: Theme.mint, lineWidth: 12)
                    .frame(width: 84, height: 84)
                HenSprite(name: model.allGoalsDone ? "hen_victory" : "hen_happy")
                    .frame(height: 58)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Great work! 🐔").font(Theme.headline(19)).foregroundStyle(Theme.ink)
                Text("Completed \(model.completedGoalsCount) of \(model.goals.count) goals today. Hit them all to unlock the Goal Crusher hen!")
                    .font(Theme.body(13)).foregroundStyle(Theme.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .card()
        .overlay(alignment: .topTrailing) {
            Text("\(Int(model.overallProgress * 100))%")
                .font(Theme.title(16)).foregroundStyle(Theme.green)
                .padding(.vertical, 4).padding(.horizontal, 10)
                .background(Capsule().fill(Theme.green.opacity(0.15)))
                .padding(12)
        }
    }

    private var tipCard: some View {
        HStack(spacing: 14) {
            Image("egg_coin").resizable().scaledToFit().frame(width: 26, height: 26)
            Text("Tip: Steps and calories grow during a Sprint on the 🐔 tab.")
                .font(Theme.body(13)).foregroundStyle(Theme.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.gold.opacity(0.12)))
    }
}

private struct GoalCard: View {
    @EnvironmentObject private var model: AppModel
    var goal: DailyGoal

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 14) {
                MetricIcon(glyph: goal.kind == .steps ? .footprint : .symbol(goal.icon),
                           color: goal.color, height: 54)
                VStack(alignment: .leading, spacing: 2) {
                    Text(goal.title).font(Theme.headline(18)).foregroundStyle(Theme.ink)
                    Text(goal.subtitle).font(Theme.body(13)).foregroundStyle(Theme.inkSoft)
                }
                Spacer()
                if goal.isDone {
                    Image(systemName: "checkmark.seal.fill")
                        .foregroundStyle(goal.color).font(.system(size: 24))
                }
            }

            VStack(spacing: 6) {
                ProgressBar(progress: goal.progress, color: goal.color, height: 12)
                HStack {
                    Text("\(goal.currentText) \(goal.unit)")
                        .font(Theme.body(13)).foregroundStyle(Theme.ink)
                    Spacer()
                    Text("goal: \(goal.targetText) \(goal.unit)")
                        .font(Theme.body(13)).foregroundStyle(Theme.inkSoft)
                }
            }

            actionButton
        }
        .padding(18)
        .card()
    }

    @ViewBuilder private var actionButton: some View {
        switch goal.kind {
        case .water:
            GoalActionButton(title: "Drink a glass of water", icon: "plus", color: goal.color,
                             done: goal.isDone) { model.addWater() }
        case .stretch:
            GoalActionButton(title: goal.isDone ? "Warm-up done!" : "Mark warm-up",
                             icon: goal.isDone ? "checkmark" : "plus",
                             color: goal.color, done: goal.isDone) { model.toggleStretch() }
        case .steps, .calories, .activeMinutes:
            HStack(spacing: 8) {
                Image(systemName: "hare.fill").foregroundStyle(goal.color)
                Text("Grows during sprints & walks")
                    .font(Theme.body(13)).foregroundStyle(Theme.inkSoft)
                Spacer()
            }
            .padding(.vertical, 12).padding(.horizontal, 14)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(goal.color.opacity(0.10)))
        }
    }
}

private struct GoalActionButton: View {
    var title: String
    var icon: String
    var color: Color
    var done: Bool
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                Text(title)
            }
            .font(Theme.headline(15))
            .foregroundStyle(done ? color : .white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .background(Capsule().fill(done ? AnyShapeStyle(color.opacity(0.15)) : AnyShapeStyle(color)))
        }
        .buttonStyle(PressableStyle())
    }
}
