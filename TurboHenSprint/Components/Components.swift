import SwiftUI

// MARK: - Circular progress ring

struct ProgressRing: View {
    var progress: Double
    var gradient: LinearGradient
    var lineWidth: CGFloat = 16
    var body: some View {
        ZStack {
            Circle()
                .stroke(Theme.ink.opacity(0.07), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.001, min(progress, 1)))
                .stroke(gradient, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.spring(response: 0.6, dampingFraction: 0.8), value: progress)
        }
    }
}

// MARK: - Primary gradient button

struct PrimaryButton: View {
    var title: String
    var systemImage: String? = nil
    var gradient: LinearGradient = Theme.brand
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let systemImage { Image(systemName: systemImage) }
                Text(title)
            }
            .font(Theme.headline(18))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 17)
            .background(
                Capsule().fill(gradient)
                    .shadow(color: Theme.purple.opacity(0.35), radius: 12, y: 6)
            )
        }
        .buttonStyle(PressableStyle())
    }
}

/// Subtle press-scale animation for buttons and tappable cards.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

// MARK: - Egg shape & egg-shaped icon badge (the core chicken motif)

/// A smooth egg outline — narrow at the top, round at the bottom.
struct EggShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        var p = Path()
        p.move(to: CGPoint(x: w * 0.5, y: 0))
        p.addCurve(to: CGPoint(x: w, y: h * 0.62),
                   control1: CGPoint(x: w * 0.99, y: h * 0.08),
                   control2: CGPoint(x: w, y: h * 0.34))
        p.addCurve(to: CGPoint(x: w * 0.5, y: h),
                   control1: CGPoint(x: w, y: h * 0.86),
                   control2: CGPoint(x: w * 0.80, y: h))
        p.addCurve(to: CGPoint(x: 0, y: h * 0.62),
                   control1: CGPoint(x: w * 0.20, y: h),
                   control2: CGPoint(x: 0, y: h * 0.86))
        p.addCurve(to: CGPoint(x: w * 0.5, y: 0),
                   control1: CGPoint(x: 0, y: h * 0.34),
                   control2: CGPoint(x: w * 0.01, y: h * 0.08))
        p.closeSubpath()
        return p
    }
}

/// A metric icon sitting inside a tinted egg — the unifying chicken motif used
/// across stats and goals. Steps get a hand-drawn chicken footprint.
struct MetricIcon: View {
    enum Glyph: Equatable {
        case symbol(String)
        case footprint
    }
    var glyph: Glyph
    var color: Color
    var height: CGFloat = 46

    var body: some View {
        ZStack {
            EggShape()
                .fill(LinearGradient(colors: [color.opacity(0.28), color.opacity(0.14)],
                                     startPoint: .top, endPoint: .bottom))
            EggShape()
                .stroke(color.opacity(0.35), lineWidth: 1.5)
            switch glyph {
            case .symbol(let name):
                Image(systemName: name)
                    .font(.system(size: height * 0.36, weight: .bold))
                    .foregroundStyle(color)
            case .footprint:
                ChickenFootprint()
                    .foregroundStyle(color)
                    .frame(width: height * 0.5, height: height * 0.5)
            }
        }
        .frame(width: height * 0.82, height: height)
    }
}

// MARK: - Small stat chip

struct StatChip: View {
    var icon: String
    var value: String
    var label: String
    var color: Color
    var footprint: Bool = false

    var body: some View {
        HStack(spacing: 10) {
            MetricIcon(glyph: footprint ? .footprint : .symbol(icon), color: color, height: 40)
            VStack(alignment: .leading, spacing: 1) {
                Text(value).font(Theme.headline(17)).foregroundStyle(Theme.ink)
                Text(label).font(Theme.body(12)).foregroundStyle(Theme.inkSoft)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 12).padding(.horizontal, 14)
        .card(corner: 18)
    }
}

// MARK: - Decorative hen watermark

/// A faded hen sprite used to fill empty space and reinforce the theme.
struct HenWatermark: View {
    var name: String
    var size: CGFloat
    var opacity: Double = 0.12
    var flip: Bool = false
    var body: some View {
        Image(name)
            .resizable()
            .scaledToFit()
            .frame(height: size)
            .scaleEffect(x: flip ? -1 : 1)
            .opacity(opacity)
    }
}

// MARK: - Floating eggs / feathers decoration layer

struct FloatingDeco: View {
    /// (assetName, xFraction, yFraction, size, rotation, opacity)
    var items: [(String, CGFloat, CGFloat, CGFloat, Double, Double)]
    var body: some View {
        GeometryReader { geo in
            ZStack {
                ForEach(Array(items.enumerated()), id: \.offset) { _, it in
                    Image(it.0)
                        .resizable().scaledToFit()
                        .frame(width: it.3)
                        .rotationEffect(.degrees(it.4))
                        .opacity(it.5)
                        .position(x: geo.size.width * it.1, y: geo.size.height * it.2)
                }
            }
        }
    }
}

// MARK: - Section header

struct SectionHeader: View {
    var title: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil
    var body: some View {
        HStack {
            Text(title).font(Theme.headline(20)).foregroundStyle(Theme.ink)
            Spacer()
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .font(Theme.body(14)).foregroundStyle(Theme.purple)
            }
        }
    }
}

// MARK: - Hen sprite helper

struct HenSprite: View {
    var name: String
    var body: some View {
        Image(name)
            .resizable()
            .scaledToFit()
            .shadow(color: Theme.ink.opacity(0.15), radius: 8, y: 6)
    }
}

// MARK: - Unlock celebration banner

struct UnlockBanner: View {
    var reward: HenReward
    var onClose: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Text("New Hen Unlocked! 🐔")
                .font(Theme.headline(15))
                .foregroundStyle(.white.opacity(0.9))
            HenSprite(name: reward.image)
                .frame(height: 120)
            Text(reward.name)
                .font(Theme.title(24)).foregroundStyle(.white)
            Text(reward.tagline)
                .font(Theme.body(14)).foregroundStyle(.white.opacity(0.85))
            Button(action: onClose) {
                Text("Collect!")
                    .font(Theme.headline(16)).foregroundStyle(reward.color)
                    .padding(.vertical, 12).padding(.horizontal, 40)
                    .background(Capsule().fill(.white))
            }
            .buttonStyle(PressableStyle())
        }
        .padding(28)
        .frame(maxWidth: 320)
        .background(
            RoundedRectangle(cornerRadius: 32, style: .continuous)
                .fill(LinearGradient(colors: [reward.color, reward.color.opacity(0.7)],
                                     startPoint: .top, endPoint: .bottom))
                .shadow(color: .black.opacity(0.3), radius: 30, y: 12)
        )
    }
}
