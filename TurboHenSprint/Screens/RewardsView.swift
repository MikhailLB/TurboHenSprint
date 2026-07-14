import SwiftUI

struct RewardsView: View {
    @EnvironmentObject private var model: AppModel
    private let columns = [GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    header
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(model.allRewards) { reward in
                            RewardCard(
                                reward: reward,
                                unlocked: model.isUnlocked(reward.id),
                                selected: model.selectedHen == reward.id
                            ) {
                                if model.isUnlocked(reward.id) { model.selectHen(reward.id) }
                            }
                        }
                    }
                    coopBanner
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
            .navigationTitle("The Coop")
        }
    }

    private var header: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Hen Collection")
                    .font(Theme.headline(20)).foregroundStyle(Theme.ink)
                Text("Unlocked \(model.unlocked.count) of \(model.allRewards.count)")
                    .font(Theme.body(14)).foregroundStyle(Theme.inkSoft)
            }
            Spacer()
            HStack(spacing: 6) {
                Image("egg_coin").resizable().scaledToFit().frame(width: 24, height: 24)
                Text("\(model.eggs)").font(Theme.headline(18)).foregroundStyle(Theme.ink)
            }
            .padding(.vertical, 8).padding(.horizontal, 14)
            .background(Capsule().fill(Theme.gold.opacity(0.15)))
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .card()
    }

    private var coopBanner: some View {
        HStack(spacing: 14) {
            Image("feather_deco").resizable().scaledToFit().frame(width: 28)
            Text("Keep sprinting and hitting daily goals to unlock all the hens in your coop!")
                .font(Theme.body(13)).foregroundStyle(Theme.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous)
            .fill(Theme.purple.opacity(0.08)))
    }
}

private struct RewardCard: View {
    var reward: HenReward
    var unlocked: Bool
    var selected: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 10) {
                ZStack {
                    Circle().fill(reward.color.opacity(unlocked ? 0.18 : 0.08))
                        .frame(width: 120, height: 120)
                    HenSprite(name: reward.image)
                        .frame(height: 96)
                        .grayscale(unlocked ? 0 : 1)
                        .opacity(unlocked ? 1 : 0.35)
                    if !unlocked {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 26, weight: .bold))
                            .foregroundStyle(reward.color)
                    }
                }
                Text(reward.name).font(Theme.headline(16)).foregroundStyle(Theme.ink)
                Text(unlocked ? reward.tagline : reward.howToUnlock)
                    .font(Theme.body(12)).foregroundStyle(Theme.inkSoft)
                    .multilineTextAlignment(.center)
                    .frame(minHeight: 32)

                Text(statusText)
                    .font(Theme.body(12).weight(.bold))
                    .foregroundStyle(selected ? .white : reward.color)
                    .padding(.vertical, 6).padding(.horizontal, 14)
                    .background(Capsule().fill(
                        selected ? AnyShapeStyle(reward.color) : AnyShapeStyle(reward.color.opacity(0.15))
                    ))
            }
            .padding(16)
            .frame(maxWidth: .infinity)
            .card()
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(selected ? reward.color : .clear, lineWidth: 3)
            )
        }
        .buttonStyle(PressableStyle())
    }

    private var statusText: String {
        if selected { return "Selected" }
        if unlocked { return "Use this hen" }
        return "Locked"
    }
}
