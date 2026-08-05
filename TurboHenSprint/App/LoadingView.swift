import SwiftUI

struct LoadingView: View {
    /// Real pipeline progress (0...1) — driven by `LaneRouter.decide`'s
    /// milestones, NOT a fixed-duration animation. A timer-based fill can
    /// only ever coincidentally match how long the network/attribution work
    /// actually takes; this can't finish before or noticeably after it,
    /// because it only reaches 1 when the router says the destination is
    /// actually ready.
    var progress: Double
    var onFinished: () -> Void

    @State private var appeared = false
    @State private var hasFinished = false

    var body: some View {
        GeometryReader { geo in
            let isWide = geo.size.width > geo.size.height

            ZStack(alignment: .bottom) {
                // Full-bleed artwork — covers the entire screen including safe areas
                Image(isWide ? "loading_horizontal" : "loading_vertical")
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .ignoresSafeArea()

                // Gradient that blends seamlessly into the bottom —
                // starts above centre and goes all the way past the safe area
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0),
                        .init(color: .black.opacity(0.35), location: 0.45),
                        .init(color: .black.opacity(0.72), location: 0.78),
                        .init(color: .black.opacity(0.88), location: 1.0),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()

                // Floating feathers
                featherOverlay(geo: geo)

                // Loading UI — sits inside safe area so it's never behind the home bar
                VStack(spacing: 12) {
                    HStack(spacing: 8) {
                        Text("Loading")
                            .font(Theme.title(26))
                            .foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.6), radius: 6, y: 3)
                        LoadingDots()
                    }

                    LoadingBar(progress: CGFloat(progress))
                        .frame(height: 14)
                        .frame(maxWidth: min(geo.size.width - 72, 400))

                    Text("\(Int(progress.clamped01 * 100))%")
                        .font(Theme.body(14))
                        .foregroundStyle(.white.opacity(0.75))
                }
                .opacity(appeared ? 1 : 0)
                .padding(.bottom, 44)       // stays above home indicator on all devices
                .padding(.horizontal, 36)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .ignoresSafeArea()
        .onAppear {
            withAnimation(.easeOut(duration: 0.4)) { appeared = true }
            // App Tracking Transparency is asked here, on the loading
            // screen, so it fires once on every fresh app launch BEFORE
            // routing commits to either lane. Wrapped in an unstructured
            // `Task` (not `.task`) so it survives this view being torn
            // down the instant `progress` hits 1 — the system prompt is
            // presented on the window, not on this view, and must not be
            // cut short by our transition into `LaneHostView`. Internally
            // `requestAfterFirstFrame` is idempotent (guarded by a static
            // `requested` flag), so re-entering the loading screen after a
            // Retry never produces a second prompt.
            Task { _ = await LaneATT.requestAfterFirstFrame() }
        }
        // Fires exactly once, exactly when the router reports the
        // destination is ready — never on a timer, so it can't fire before
        // or long after that moment.
        .onChange(of: progress) { _, value in
            guard value >= 1, !hasFinished else { return }
            hasFinished = true
            Task { @MainActor in
                // Brief hold so the filled bar is actually visible on screen
                // for a beat, rather than the screen changing the instant it fills.
                try? await Task.sleep(nanoseconds: 400_000_000)
                onFinished()
            }
        }
    }

    @ViewBuilder
    private func featherOverlay(geo: GeometryProxy) -> some View {
        let positions: [(CGFloat, CGFloat, Double, CGFloat, Double)] = [
            (0.08, 0.16, -25, 50, 0.55),
            (0.90, 0.11, 15,  40, 0.45),
            (0.12, 0.68, -10, 36, 0.35),
            (0.88, 0.62,  30, 44, 0.50),
        ]
        ZStack {
            ForEach(Array(positions.enumerated()), id: \.offset) { _, pos in
                Image("feather_deco")
                    .resizable()
                    .scaledToFit()
                    .frame(width: pos.3)
                    .rotationEffect(.degrees(pos.2))
                    .opacity(pos.4)
                    .position(x: geo.size.width  * pos.0,
                              y: geo.size.height * pos.1)
            }
        }
        .ignoresSafeArea()
    }
}

private extension Double {
    var clamped01: Double { min(max(self, 0), 1) }
}

// MARK: - Progress bar
private struct LoadingBar: View {
    var progress: CGFloat
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.white.opacity(0.22))
                    .overlay(Capsule().stroke(.white.opacity(0.35), lineWidth: 1))
                Capsule()
                    .fill(LinearGradient(
                        colors: [Theme.gold, Theme.pink, Theme.cyan],
                        startPoint: .leading, endPoint: .trailing
                    ))
                    .frame(width: max(14, geo.size.width * progress))
                    .shadow(color: Theme.cyan.opacity(0.8), radius: 10)
                    // Milestones arrive as discrete jumps (routing decided,
                    // attribution resolved, config replied) — a longer
                    // easeOut smooths each jump into a visible glide instead
                    // of a snap, which is what "fills smoothly" means when
                    // progress itself isn't a continuous time-based ramp.
                    .animation(.easeOut(duration: 0.35), value: progress)
            }
        }
    }
}

// MARK: - Animated dots
struct LoadingDots: View {
    @State private var phase = 0
    private let timer = Timer.publish(every: 0.35, on: .main, in: .common).autoconnect()

    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<3, id: \.self) { i in
                Circle()
                    .fill(.white)
                    .frame(width: 8, height: 8)
                    .scaleEffect(phase == i ? 1.4 : 0.7)
                    .opacity(phase == i ? 1 : 0.45)
                    .animation(.easeInOut(duration: 0.3), value: phase)
            }
        }
        .onReceive(timer) { _ in phase = (phase + 1) % 3 }
    }
}
