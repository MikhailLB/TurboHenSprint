import SwiftUI

@MainActor
final class SprintEngine: ObservableObject {
    @Published var running = false
    @Published var seconds = 0
    @Published var steps = 0

    private var timer: Timer?
    private let cadence = 2.6

    var distanceMeters: Int { Int(Double(steps) * 0.72) }

    func toggle() { running ? pause() : start() }

    func start() {
        running = true
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.running else { return }
                self.seconds += 1
                self.steps += Int(self.cadence.rounded()) + Int.random(in: 0...1)
            }
        }
    }

    func pause() {
        running = false
        timer?.invalidate(); timer = nil
    }

    func reset() { pause(); seconds = 0; steps = 0 }
}

struct SprintView: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var engine = SprintEngine()
    @State private var run = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    arena
                    liveStats
                    controls
                    hintCard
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
            .navigationTitle("Turbo Sprint")
        }
    }

    // MARK: Arena
    private var arena: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 30, style: .continuous).fill(Theme.brand)
            RunningLane(active: engine.running)
                .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))

            // Flying feathers when sprinting
            if engine.running {
                flyingFeathers
            }

            VStack {
                HStack {
                    Label(timeString, systemImage: "stopwatch.fill")
                        .font(Theme.headline(16)).foregroundStyle(.white)
                        .padding(.vertical, 6).padding(.horizontal, 12)
                        .background(Capsule().fill(.white.opacity(0.2)))
                    Spacer()
                    if engine.running {
                        Label("TURBO", systemImage: "flame.fill")
                            .font(Theme.headline(14)).foregroundStyle(.white)
                            .padding(.vertical, 6).padding(.horizontal, 12)
                            .background(Capsule().fill(Theme.pink))
                    }
                }
                Spacer()
                HenSprite(name: engine.running ? "hen_turbo" : model.selectedHen)
                    .frame(height: 150)
                    .offset(y: run ? -10 : 6)
                    .rotationEffect(.degrees(engine.running ? -4 : 0))
                    .animation(.easeInOut(duration: 0.28).repeatForever(autoreverses: true), value: run)
                Spacer()
            }
            .padding(18)
        }
        .frame(height: 300)
        .shadow(color: Theme.purple.opacity(0.35), radius: 20, y: 12)
        .onAppear { run = true }
    }

    private var flyingFeathers: some View {
        ZStack {
            ForEach(0..<4, id: \.self) { i in
                Image("feather_deco")
                    .resizable().scaledToFit().frame(width: 22)
                    .opacity(0.6)
                    .offset(x: CGFloat([-60, 80, -40, 70][i]),
                            y: CGFloat([-50, -70, 60, 40][i]))
                    .rotationEffect(.degrees(Double([-20, 35, -10, 50][i])))
            }
        }
    }

    private var timeString: String {
        String(format: "%02d:%02d", engine.seconds / 60, engine.seconds % 60)
    }

    // MARK: Live stats
    private var liveStats: some View {
        HStack(spacing: 12) {
            SprintStat(value: "\(engine.steps)", label: "steps", glyph: .footprint, color: Theme.purple)
            SprintStat(value: "\(engine.distanceMeters)", label: "meters", glyph: .symbol("map.fill"), color: Theme.cyan)
            SprintStat(value: "\(Int(Double(engine.steps) * 0.045))", label: "kcal", glyph: .symbol("flame.fill"), color: Theme.pink)
        }
    }

    // MARK: Controls
    private var controls: some View {
        VStack(spacing: 12) {
            PrimaryButton(
                title: engine.running ? "Pause" : (engine.seconds > 0 ? "Resume" : "Start Sprint"),
                systemImage: engine.running ? "pause.fill" : "play.fill",
                gradient: engine.running ? Theme.candy : Theme.brand
            ) { engine.toggle() }

            if engine.seconds > 0 {
                Button { finish() } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "flag.checkered")
                        Text("Finish & Collect Eggs")
                        Image("egg_coin").resizable().scaledToFit().frame(width: 20, height: 20)
                    }
                    .font(Theme.headline(16)).foregroundStyle(Theme.green)
                    .frame(maxWidth: .infinity).padding(.vertical, 15)
                    .background(Capsule().fill(Theme.green.opacity(0.15)))
                }
                .buttonStyle(PressableStyle())
            }
        }
    }

    private func finish() {
        model.finishSprint(seconds: engine.seconds, steps: engine.steps)
        engine.reset()
    }

    private var hintCard: some View {
        HStack(spacing: 14) {
            Image("egg_coin").resizable().scaledToFit().frame(width: 28, height: 28)
            Text("Every sprint adds steps, calories & active minutes to your daily goals — plus earns golden eggs!")
                .font(Theme.body(13)).foregroundStyle(Theme.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(corner: 20)
    }
}

private struct SprintStat: View {
    var value: String
    var label: String
    var glyph: MetricIcon.Glyph
    var color: Color
    var body: some View {
        VStack(spacing: 6) {
            MetricIcon(glyph: glyph, color: color, height: 40)
            Text(value).font(Theme.title(20)).foregroundStyle(Theme.ink)
                .contentTransition(.numericText())
            Text(label).font(Theme.body(12)).foregroundStyle(Theme.inkSoft)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .card(corner: 20)
    }
}

private struct RunningLane: View {
    var active: Bool
    @State private var shift: CGFloat = 0
    var body: some View {
        GeometryReader { geo in
            ZStack {
                ForEach(0..<12, id: \.self) { i in
                    Capsule()
                        .fill(.white.opacity(0.12))
                        .frame(width: 60, height: 8)
                        .position(
                            x: (CGFloat(i) / 12 * geo.size.width * 1.4 + shift)
                                .truncatingRemainder(dividingBy: geo.size.width + 120) - 60,
                            y: geo.size.height * (0.25 + Double(i % 5) * 0.14)
                        )
                }
            }
            .onAppear { animate(width: geo.size.width) }
            .onChange(of: active) { _, _ in animate(width: geo.size.width) }
        }
    }
    private func animate(width: CGFloat) {
        shift = 0
        guard active else { return }
        withAnimation(.linear(duration: 1.2).repeatForever(autoreverses: false)) {
            shift = width + 120
        }
    }
}
