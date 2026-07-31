import SwiftUI

/// Opt-in push permission screen, shown once before the first browser entry
/// (and again after a "Skip" cooldown lapses — see `LaneSignals`). Built
/// entirely from `Theme` primitives; no bundled artwork.
struct LanePermitView: View {
    var onDone: () -> Void

    @State private var busy = false

    var body: some View {
        GeometryReader { geo in
            let landscape = geo.size.width > geo.size.height

            ZStack {
                Theme.brand.ignoresSafeArea()
                decor(geo: geo)

                VStack(spacing: landscape ? 18 : 26) {
                    ZStack {
                        Circle().fill(.white.opacity(0.18)).frame(width: 108, height: 108)
                        Image(systemName: "bell.badge.fill")
                            .font(.system(size: 44, weight: .bold))
                            .foregroundStyle(.white)
                    }

                    VStack(spacing: 10) {
                        Text("ALLOW NOTIFICATIONS ABOUT\nBONUSES AND PROMOS")
                            .font(Theme.title(landscape ? 20 : 24))
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.25), radius: 8, y: 3)

                        Text("Stay tuned for special offers and rewards")
                            .font(Theme.body(15))
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.white.opacity(0.85))
                    }
                    .padding(.horizontal, 28)

                    VStack(spacing: 12) {
                        Button(action: accept) {
                            Text("Allow Notifications")
                                .font(Theme.headline(16))
                                .foregroundStyle(Theme.purple)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 16)
                                .background(.white, in: Capsule())
                        }
                        .disabled(busy)

                        Button(action: skip) {
                            Text("Not Now")
                                .font(Theme.headline(15))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(.white.opacity(0.16), in: Capsule())
                                .overlay(Capsule().stroke(.white.opacity(0.5), lineWidth: 1.5))
                        }
                        .disabled(busy)
                    }
                    .frame(maxWidth: 360)
                    .padding(.horizontal, 32)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            // Landscape: no SafeArea wrap, center horizontally — the notch
            // inset otherwise shifts the perceived center (see lessons §9).
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
        .ignoresSafeArea()
    }

    @ViewBuilder
    private func decor(geo: GeometryProxy) -> some View {
        ZStack {
            Image("feather_deco").resizable().scaledToFit().frame(width: 46)
                .rotationEffect(.degrees(-25)).opacity(0.4)
                .position(x: geo.size.width * 0.1, y: geo.size.height * 0.14)
            Image("feather_deco").resizable().scaledToFit().frame(width: 36)
                .rotationEffect(.degrees(18)).opacity(0.35)
                .position(x: geo.size.width * 0.9, y: geo.size.height * 0.86)
        }
    }

    private func accept() {
        guard !busy else { return }
        busy = true
        Task {
            await LaneSignals.shared.requestAuthorization()
            _ = await LaneSignals.shared.awaitPushToken(extendedWait: true)
            await MainActor.run { onDone() }
        }
    }

    private func skip() {
        guard !busy else { return }
        busy = true
        LaneSignals.shared.recordSkipCooldown()
        onDone()
    }
}
