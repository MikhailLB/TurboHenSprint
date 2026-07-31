import SwiftUI
import SafariServices
import CoreMotion

struct ProfileView: View {
    @EnvironmentObject private var model: AppModel
    @State private var showReset = false
    @State private var safariURL: URL? = nil
    @State private var showAvatarOptions = false
    @State private var showCamera = false
    @State private var showLibraryPicker = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    profileCard
                    statsGrid
                    dayBalance
                    settings
                    legalLinks
                    about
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
            .navigationTitle("Profile")
            .sheet(item: $safariURL) { url in
                SafariView(url: url)
                    .ignoresSafeArea()
            }
            .sheet(isPresented: $showCamera) {
                AvatarCameraPicker { image in
                    model.setCustomAvatar(image)
                    showCamera = false
                }
                .ignoresSafeArea()
            }
            .sheet(isPresented: $showLibraryPicker) {
                AvatarLibraryPicker { image in
                    model.setCustomAvatar(image)
                    showLibraryPicker = false
                }
                .ignoresSafeArea()
            }
            .confirmationDialog("Profile Photo", isPresented: $showAvatarOptions, titleVisibility: .visible) {
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button("Take Photo") { showCamera = true }
                }
                Button("Choose from Library") { showLibraryPicker = true }
                if model.customAvatarPath != nil {
                    Button("Remove Photo", role: .destructive) { model.clearCustomAvatar() }
                }
                Button("Cancel", role: .cancel) {}
            }
        }
    }

    // MARK: Profile header
    private var profileCard: some View {
        VStack(spacing: 14) {
            ZStack {
                // Feather decorations around hen
                Image("feather_deco").resizable().scaledToFit().frame(width: 32)
                    .rotationEffect(.degrees(-35)).opacity(0.5)
                    .offset(x: -72, y: -30)
                Image("feather_deco").resizable().scaledToFit().frame(width: 24)
                    .rotationEffect(.degrees(25)).opacity(0.4)
                    .offset(x: 70, y: -10)

                Circle().fill(.white.opacity(0.2)).frame(width: 130, height: 130)

                if let path = model.customAvatarPath, let uiImage = UIImage(contentsOfFile: path) {
                    Image(uiImage: uiImage)
                        .resizable().scaledToFill()
                        .frame(width: 104, height: 104)
                        .clipShape(Circle())
                        .overlay(Circle().stroke(.white, lineWidth: 3))
                } else {
                    HenSprite(name: model.selectedHen).frame(height: 104)
                }

                editAvatarBadge
            }
            .onTapGesture { showAvatarOptions = true }
            Text("Turbo Runner").font(Theme.title(24)).foregroundStyle(.white)
            Text("Level \(model.level)").font(Theme.headline(16)).foregroundStyle(.white.opacity(0.9))

            VStack(spacing: 6) {
                ProgressBar(progress: model.levelProgress, color: .white, height: 10)
                HStack {
                    Text("\(model.totalSteps) total steps")
                    Spacer()
                    Text("to lv.\(model.level + 1)")
                }
                .font(Theme.body(12)).foregroundStyle(.white.opacity(0.85))
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .fill(Theme.candy)
                .shadow(color: Theme.pink.opacity(0.35), radius: 20, y: 12)
        )
    }

    private var editAvatarBadge: some View {
        ZStack {
            Circle().fill(Theme.gold).frame(width: 32, height: 32)
                .overlay(Circle().stroke(.white, lineWidth: 2))
            Image(systemName: "camera.fill")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white)
        }
        .offset(x: 42, y: 42)
    }

    // MARK: Stats grid
    private var statsGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            StatTile(icon: "flame.fill", value: "\(model.streak)", label: "day streak", color: Theme.gold)
            StatTile(icon: "crown.fill", value: "\(model.bestStreak)", label: "best streak", color: Theme.pink)
            StatTile(icon: "hare.fill", value: "\(model.totalSprints)", label: "sprints", color: Theme.purple)
            StatTile(imageIcon: "egg_coin", value: "\(model.eggs)", label: "eggs collected", color: Theme.green)
        }
    }

    // MARK: Day balance chart
    private var dayBalance: some View {
        VStack(alignment: .leading, spacing: 16) {
            SectionHeader(title: "Today's Balance")
            HStack(alignment: .bottom, spacing: 14) {
                ForEach(model.goals) { goal in
                    VStack(spacing: 8) {
                        ZStack(alignment: .bottom) {
                            RoundedRectangle(cornerRadius: 8).fill(goal.color.opacity(0.15))
                                .frame(width: 26, height: 120)
                            RoundedRectangle(cornerRadius: 8).fill(goal.color)
                                .frame(width: 26, height: max(6, 120 * goal.progress))
                                .animation(.spring(response: 0.6, dampingFraction: 0.8), value: goal.progress)
                        }
                        Image(systemName: goal.icon).font(.system(size: 13, weight: .bold))
                            .foregroundStyle(goal.color)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .card()
    }

    // MARK: Settings
    private var settings: some View {
        VStack(spacing: 0) {
            Toggle(isOn: $model.remindersOn) {
                settingLabel(icon: "bell.fill", title: "Movement Reminders", color: Theme.purple)
            }
            .padding(.vertical, 6)
            .onChange(of: model.remindersOn) { _, _ in model.persist() }

            Divider().padding(.vertical, 6)

            HStack {
                settingLabel(icon: "figure.walk.motion", title: "Device Pedometer", color: Theme.cyan)
                Spacer()
                Text(CMPedometer.isStepCountingAvailable() ? "Available" : "Unavailable")
                    .font(Theme.body(13)).foregroundStyle(Theme.inkSoft)
            }
            .padding(.vertical, 8)

            Divider().padding(.vertical, 6)

            Button { showReset = true } label: {
                HStack {
                    settingLabel(icon: "arrow.counterclockwise", title: "Reset Progress", color: Theme.coral)
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(Theme.inkSoft)
                        .font(.system(size: 13, weight: .bold))
                }
                .padding(.vertical, 8)
            }
        }
        .padding(18)
        .card()
        .confirmationDialog("Reset all progress?", isPresented: $showReset, titleVisibility: .visible) {
            Button("Reset", role: .destructive) { model.resetProgress() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("All goals, streak, eggs and unlocked hens will be cleared.")
        }
    }

    private func settingLabel(icon: String, title: String, color: Color) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous).fill(color.opacity(0.15))
                    .frame(width: 34, height: 34)
                Image(systemName: icon).foregroundStyle(color).font(.system(size: 15, weight: .bold))
            }
            Text(title).font(Theme.body(15)).foregroundStyle(Theme.ink)
        }
    }

    // MARK: Legal links
    private var legalLinks: some View {
        VStack(spacing: 0) {
            legalRow(icon: "lock.shield.fill", title: "Privacy Policy", color: Theme.indigo,
                     url: URL(string: "https://turbohensprint.com/privacy-policy.html")!)
            Divider().padding(.vertical, 6)
            legalRow(icon: "questionmark.circle.fill", title: "Support", color: Theme.cyan,
                     url: URL(string: "https://turbohensprint.com/support.html")!)
        }
        .padding(18)
        .card()
    }

    private func legalRow(icon: String, title: String, color: Color, url: URL) -> some View {
        Button { safariURL = url } label: {
            HStack {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous).fill(color.opacity(0.15))
                        .frame(width: 34, height: 34)
                    Image(systemName: icon).foregroundStyle(color).font(.system(size: 15, weight: .bold))
                }
                Text(title).font(Theme.body(15)).foregroundStyle(Theme.ink)
                Spacer()
                Image(systemName: "arrow.up.right").foregroundStyle(Theme.inkSoft)
                    .font(.system(size: 13, weight: .bold))
            }
            .padding(.vertical, 8)
        }
        .buttonStyle(PressableStyle())
    }

    // MARK: About
    private var about: some View {
        VStack(spacing: 4) {
            HStack(spacing: 6) {
                Image("feather_deco").resizable().scaledToFit().frame(width: 16, height: 16)
                Text("Turbo Hen Sprint").font(Theme.headline(15)).foregroundStyle(Theme.inkSoft)
                Image("feather_deco").resizable().scaledToFit().frame(width: 16, height: 16)
                    .scaleEffect(x: -1)
            }
            Text("Version 1.0 · Health & Fitness").font(Theme.body(12)).foregroundStyle(Theme.inkSoft.opacity(0.7))
        }
        .padding(.top, 4)
    }
}

// MARK: - Safari presenter

extension URL: @retroactive Identifiable {
    public var id: String { absoluteString }
}

struct SafariView: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
    }
    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}

private struct StatTile: View {
    var icon: String? = nil
    var imageIcon: String? = nil
    var value: String
    var label: String
    var color: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack {
                EggShape()
                    .fill(LinearGradient(colors: [color.opacity(0.28), color.opacity(0.14)],
                                         startPoint: .top, endPoint: .bottom))
                    .overlay(EggShape().stroke(color.opacity(0.35), lineWidth: 1.5))
                    .frame(width: 40, height: 48)
                if let imageIcon {
                    Image(imageIcon).resizable().scaledToFit().frame(width: 26, height: 26)
                } else if let icon {
                    Image(systemName: icon).foregroundStyle(color).font(.system(size: 18, weight: .bold))
                }
            }
            Text(value).font(Theme.title(26)).foregroundStyle(Theme.ink)
            Text(label).font(Theme.body(13)).foregroundStyle(Theme.inkSoft)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .card()
    }
}
