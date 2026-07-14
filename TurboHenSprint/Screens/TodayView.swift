import SwiftUI

struct TodayView: View {
    @EnvironmentObject private var model: AppModel
    @State private var bob = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    heroCard
                    statsRow
                    quickActions
                    todaysGoals
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 28)
            }
            .background(chickenBackground.ignoresSafeArea())
            .navigationTitle("Today")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { eggsBadge } }
        }
    }

    // MARK: Background with subtle footprint pattern + floating deco
    private var chickenBackground: some View {
        ZStack {
            Theme.screenBackground
            FootprintPattern().opacity(0.06)
            FloatingDeco(items: [
                ("egg_coin", 0.90, 0.30, 34, 18, 0.10),
                ("feather_deco", 0.10, 0.46, 40, -30, 0.10),
                ("egg_coin", 0.14, 0.72, 26, -12, 0.09),
                ("feather_deco", 0.92, 0.78, 34, 40, 0.10),
            ])
        }
    }

    // MARK: Hero card
    private var heroCard: some View {
        VStack(spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(greeting).font(Theme.body(15)).foregroundStyle(.white.opacity(0.9))
                    Text("Turbo Hen Sprint").font(Theme.title(24)).foregroundStyle(.white)
                }
                Spacer()
                levelBadge
            }

            ZStack {
                // Decorative feathers
                Image("feather_deco")
                    .resizable().scaledToFit().frame(width: 36)
                    .rotationEffect(.degrees(-40)).opacity(0.5)
                    .offset(x: -88, y: -40)
                Image("feather_deco")
                    .resizable().scaledToFit().frame(width: 28)
                    .rotationEffect(.degrees(30)).opacity(0.45)
                    .offset(x: 90, y: -20)

                ProgressRing(progress: model.overallProgress, gradient: Theme.sunrise, lineWidth: 14)
                    .frame(width: 210, height: 210)
                HenSprite(name: model.selectedHen)
                    .frame(height: 150)
                    .offset(y: bob ? -8 : 4)
                    .animation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true), value: bob)
            }
            .padding(.top, 4)

            Text("\(Int(model.overallProgress * 100))% of daily goals")
                .font(Theme.headline(17)).foregroundStyle(.white)
            Text("\(model.completedGoalsCount) of \(model.goals.count) goals done")
                .font(Theme.body(13)).foregroundStyle(.white.opacity(0.85))
        }
        .padding(22)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .fill(Theme.brand)
                .shadow(color: Theme.purple.opacity(0.35), radius: 20, y: 12)
        )
        .onAppear { bob = true }
    }

    private var greeting: String {
        let h = Calendar.current.component(.hour, from: Date())
        switch h {
        case 5..<12: return "Good morning! 🌅"
        case 12..<17: return "Good afternoon! ☀️"
        case 17..<23: return "Good evening! 🌙"
        default: return "Night owl mode 🦉"
        }
    }

    private var levelBadge: some View {
        VStack(spacing: 0) {
            Text("LVL").font(Theme.body(10)).foregroundStyle(.white.opacity(0.8))
            Text("\(model.level)").font(Theme.title(22)).foregroundStyle(.white)
        }
        .frame(width: 58, height: 58)
        .background(Circle().fill(.white.opacity(0.18)))
        .overlay(Circle().stroke(.white.opacity(0.5), lineWidth: 2))
    }

    private var eggsBadge: some View {
        HStack(spacing: 5) {
            Image("egg_coin").resizable().scaledToFit().frame(width: 22, height: 22)
            Text("\(model.eggs)").font(Theme.headline(15)).foregroundStyle(Theme.ink)
        }
        .padding(.vertical, 6).padding(.horizontal, 12)
        .background(Capsule().fill(.white).shadow(color: Theme.ink.opacity(0.12), radius: 6, y: 3))
    }

    // MARK: Stats
    private var statsRow: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                StatChip(icon: "figure.walk", value: "\(Int(model.stepsGoal.current))",
                         label: "steps", color: Theme.purple, footprint: true)
                StatChip(icon: "flame.fill", value: "\(model.todayCalories)",
                         label: "kcal", color: Theme.pink)
            }
            HStack(spacing: 12) {
                StatChip(icon: "clock.fill", value: "\(model.todayActiveMinutes)",
                         label: "minutes", color: Theme.cyan)
                StatChip(icon: "flame", value: "\(model.streak) days",
                         label: "streak", color: Theme.gold)
            }
        }
    }

    // MARK: Quick actions
    private var quickActions: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Quick Actions")
            HStack(spacing: 12) {
                QuickActionButton(icon: "figure.walk.motion", title: "Walk", tint: Theme.purple) {
                    model.quickWalk()
                }
                QuickActionButton(icon: "drop.fill", title: "Water", tint: Theme.cyan) {
                    model.addWater()
                }
                QuickActionButton(icon: "figure.cooldown", title: "Stretch", tint: Theme.green) {
                    model.toggleStretch()
                }
            }
        }
    }

    // MARK: Goals preview
    private var todaysGoals: some View {
        VStack(spacing: 12) {
            SectionHeader(title: "Daily Goals")
            ForEach(model.goals) { goal in
                CompactGoalRow(goal: goal)
            }
        }
    }
}

private struct QuickActionButton: View {
    var icon: String
    var title: String
    var tint: Color
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 22, weight: .bold))
                Text(title).font(Theme.body(13))
            }
            .foregroundStyle(tint)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(tint.opacity(0.12)))
        }
        .buttonStyle(PressableStyle())
    }
}

private struct CompactGoalRow: View {
    var goal: DailyGoal
    var body: some View {
        HStack(spacing: 14) {
            MetricIcon(glyph: goal.kind == .steps ? .footprint : .symbol(goal.icon),
                       color: goal.color, height: 46)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(goal.title).font(Theme.headline(16)).foregroundStyle(Theme.ink)
                    Spacer()
                    Text("\(goal.currentText)/\(goal.targetText) \(goal.unit)")
                        .font(Theme.body(13)).foregroundStyle(Theme.inkSoft)
                }
                ProgressBar(progress: goal.progress, color: goal.color)
            }
            if goal.isDone {
                Image(systemName: "checkmark.seal.fill").foregroundStyle(goal.color)
            }
        }
        .padding(14)
        .card(corner: 20)
    }
}

struct ProgressBar: View {
    var progress: Double
    var color: Color
    var height: CGFloat = 8
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(color.opacity(0.15))
                Capsule().fill(color)
                    .frame(width: max(height, geo.size.width * progress))
                    .animation(.spring(response: 0.5, dampingFraction: 0.8), value: progress)
            }
        }
        .frame(height: height)
    }
}

/// Decorative footprint pattern drawn with SwiftUI shapes.
struct FootprintPattern: View {
    var body: some View {
        GeometryReader { geo in
            let spacing: CGFloat = 90
            let cols = Int(geo.size.width / spacing) + 2
            let rows = Int(geo.size.height / spacing) + 2
            ZStack {
                ForEach(0..<rows, id: \.self) { r in
                    ForEach(0..<cols, id: \.self) { c in
                        ChickenFootprint()
                            .frame(width: 28, height: 28)
                            .rotationEffect(.degrees(Double((r * 3 + c * 7) % 60) - 30))
                            .foregroundStyle(Theme.coral)
                            .position(
                                x: CGFloat(c) * spacing + (r % 2 == 0 ? 0 : spacing / 2),
                                y: CGFloat(r) * spacing
                            )
                    }
                }
            }
        }
    }
}

/// A simple three-toed chicken footprint drawn with SwiftUI paths.
struct ChickenFootprint: View {
    var body: some View {
        Canvas { ctx, size in
            let cx = size.width / 2
            let cy = size.height * 0.55
            let toeLen: CGFloat = size.height * 0.38
            let toeW: CGFloat = size.width * 0.13

            func toe(_ angle: Double) {
                var p = Path()
                let rad = angle * .pi / 180
                let tx = cx + CGFloat(sin(rad)) * toeLen
                let ty = cy - CGFloat(cos(rad)) * toeLen
                p.move(to: CGPoint(x: cx, y: cy))
                p.addLine(to: CGPoint(x: tx, y: ty))
                ctx.stroke(p, with: .foreground,
                           style: StrokeStyle(lineWidth: toeW, lineCap: .round))
            }
            toe(-30); toe(0); toe(30)

            // heel
            var heel = Path()
            heel.move(to: CGPoint(x: cx, y: cy))
            heel.addLine(to: CGPoint(x: cx, y: cy + toeLen * 0.45))
            ctx.stroke(heel, with: .foreground,
                       style: StrokeStyle(lineWidth: toeW, lineCap: .round))
        }
    }
}
