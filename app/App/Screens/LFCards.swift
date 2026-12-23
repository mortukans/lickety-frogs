import StoreKit
import SwiftUI

// MARK: - Settings (screen 25)

struct LFSettingsCard: View {
    @EnvironmentObject private var app: LFApp
    @EnvironmentObject private var save: SaveStore
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var consent: ConsentManager
    @EnvironmentObject private var money: MoneyFlow
    @Environment(\.openURL) private var openURL
    @State private var showsSubscriptions = false

    var body: some View {
        LFPopup {
            LFCard(title: L("set.title"), tone: .blue, close: { app.sheet = nil }) {
                VStack(spacing: 9) {
                    LFToggleRow(title: L("set.sound"), isOn: setting(\.soundOn), id: "toggle.sound")
                    LFToggleRow(title: L("set.music"), isOn: setting(\.musicOn), id: "toggle.music")
                    LFToggleRow(title: L("set.haptics"), isOn: setting(\.hapticsOn), id: "toggle.haptics")
                    LFToggleRow(title: L("set.reminder"), isOn: reminder, id: "toggle.reminder")
                    LFToggleRow(title: L("set.stamps"), detail: L("set.stamps.d"), isOn: pref(\.boldCandy), id: "toggle.bold")
                    LFToggleRow(title: L("set.motion"), detail: L("set.motion.d"), isOn: pref(\.calmMotion), id: "toggle.calm")
                }
                HStack(spacing: 12) {
                    Button(L("set.support")) { openURL(LFLinks.support) }
                        .lfButton(.blue, .small, wide: true)
                        .accessibilityIdentifier("button.support")
                    Button(L("set.privacy")) {
                        if consent.needsPrivacyRow {
                            Task { await consent.showPrivacyOptions() }
                        } else {
                            openURL(LFLinks.privacy)
                        }
                    }
                    .lfButton(.blue, .small, wide: true)
                    .accessibilityIdentifier("button.privacy")
                }
                .padding(.top, 14)
                HStack(spacing: 12) {
                    Button(L("set.terms")) { openURL(LFLinks.terms) }
                        .lfButton(.grey, .small, wide: true)
                        .accessibilityIdentifier("button.terms")
                    Button(L("pay.restore")) { Task { await restore() } }
                        .lfButton(.grey, .small, wide: true)
                        .accessibilityIdentifier("button.restore")
                }
                .padding(.top, 6)
                if store.isPass {
                    Button(L("set.manage")) { showsSubscriptions = true }
                        .lfButton(.purple, .small, wide: true)
                        .padding(.top, 6)
                        .accessibilityIdentifier("button.manage")
                }
                Button(L("set.policy")) { openURL(LFLinks.privacy) }
                    .font(LF.body(14, 700))
                    .foregroundStyle(LF.inkSoft)
                    .underline()
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("link.privacy")
                Text(L("set.version", ["v": LFSettingsCard.version]))
                    .font(LF.body(14, 600))
                    .foregroundStyle(LF.inkSoft)
                    .padding(.bottom, -8)
            }
        }
        .manageSubscriptionsSheet(isPresented: $showsSubscriptions)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("screen.settings")
    }

    static var version: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(short) (\(build))"
    }

    private func setting(_ path: WritableKeyPath<GameSettings, Bool>) -> Binding<Bool> {
        return Binding(
            get: { save.data.settings[keyPath: path] },
            set: { isOn in
                save.update { $0.settings[keyPath: path] = isOn }
                app.tapFeedback()
            }
        )
    }

    /// iOS may say no: then the switch stays off and the way to change that is shown (R01 B-032).
    private var reminder: Binding<Bool> {
        return Binding(
            get: { save.data.settings.reminderOn },
            set: { isOn in
                app.tapFeedback()
                guard isOn else {
                    app.services.notifications.turnOff()
                    return
                }
                Task {
                    if await !app.services.notifications.turnOn() { app.say(L("rem.denied")) }
                }
            }
        )
    }

    private func pref(_ path: WritableKeyPath<LFPrefs, Bool>) -> Binding<Bool> {
        return Binding(
            get: { LFPrefs.read(save)[keyPath: path] },
            set: { isOn in
                LFPrefs.change(save) { $0[keyPath: path] = isOn }
                app.tapFeedback()
            }
        )
    }

    private func restore() async {
        switch await money.restore() {
        case .found: app.say(L("buy.restored"))
        case .nothing: app.say(L("buy.notfound"))
        case .cancelled: break
        }
    }
}

// MARK: - Daily Picture (screen 16)

struct LFDailyCard: View {
    @EnvironmentObject private var app: LFApp
    @EnvironmentObject private var economy: Economy
    @State private var picture: [String]?

    var body: some View {
        let done = economy.isDailyDone()
        let streak = economy.currentStreak()
        let filled = streak % 7
        LFPopup {
            LFCard(title: L("daily.title"), tone: .blue, close: { app.sheet = nil }) {
                Text(L("daily.body"))
                    .font(LF.body(18, 600))
                    .padding(.bottom, 12)
                if done, let picture = picture {
                    LFFramedPicture(key: "daily\(PictureGenerator.dayNumber())", grid: picture, width: 170)
                        .padding(.bottom, 12)
                } else {
                    LFHiddenPicture()
                        .padding(9)
                        .background(
                            RoundedRectangle(cornerRadius: 14)
                                .fill(LinearGradient(colors: [Color(lfHex: 0xF7D06A), Color(lfHex: 0xC98A24)], startPoint: .top, endPoint: .bottom))
                                .background(RoundedRectangle(cornerRadius: 14).fill(Color(lfHex: 0x8A5A12)).offset(y: 5))
                        )
                        .padding(.bottom, 14)
                        .accessibilityHidden(true)
                }
                HStack(spacing: 4) {
                    ForEach(0..<7, id: \.self) { index in
                        let got = index < filled || (done && filled == 0 && streak > 0)
                        VStack(spacing: 0) {
                            Image(index == 6 ? "gift" : (got ? "star" : "star_empty"))
                                .resizable().scaledToFit().frame(width: 36, height: 36)
                            Text("\(index + 1)").font(LF.font(13, 700)).foregroundStyle(LF.inkSoft)
                        }
                        .frame(width: 39)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(L("daily.streak", ["n": streak])). \(L("daily.reward"))")
                Text(L("daily.streak", ["n": streak]))
                    .font(LF.body(16, 600))
                    .foregroundStyle(LF.inkSoft)
                    .padding(.top, 4)
                    .accessibilityHidden(true)
                if done {
                    Button(L("daily.done")) { app.sheet = nil }
                        .lfButton(.grey, .normal, wide: true)
                        .padding(.top, 12)
                        .accessibilityIdentifier("button.dailyDone")
                    Text(L("daily.next", ["t": LFDailyCard.untilMidnight()]))
                        .font(LF.body(16, 600))
                        .foregroundStyle(LF.inkSoft)
                } else {
                    Button(L("daily.play")) {
                        app.tapFeedback()
                        app.playDaily()
                    }
                    .lfButton(.green, .normal, wide: true)
                    .padding(.top, 12)
                    .accessibilityIdentifier("button.playDaily")
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("screen.daily")
        .task {
            guard economy.isDailyDone(), picture == nil else { return }
            if let made = app.money.daily.level {
                picture = made.grid
                return
            }
            let pictures = app.pictures
            let day = PictureGenerator.dayNumber()
            let made = await Task.detached(priority: .userInitiated) {
                PictureGenerator.daily(pictures, day: day).grid
            }.value
            picture = made
        }
    }

    static func untilMidnight(now: Date = Date()) -> String {
        let calendar = Calendar.current
        let tomorrow = calendar.startOfDay(for: now).addingTimeInterval(86_400)
        let minutes = max(0, Int(tomorrow.timeIntervalSince(now) / 60))
        return "\(minutes / 60) h \(minutes % 60) min"
    }
}

/// The blue chequered square with a "?" for a picture nobody has seen yet.
struct LFHiddenPicture: View {
    var size: CGFloat = 150

    var body: some View {
        Canvas { context, canvas in
            let step: CGFloat = 15
            context.fill(Path(CGRect(origin: .zero, size: canvas)), with: .color(Color(lfHex: 0x2F6FD8)))
            var y: CGFloat = 0
            var row = 0
            while y < canvas.height {
                var x: CGFloat = row % 2 == 0 ? 0 : step
                while x < canvas.width {
                    context.fill(Path(CGRect(x: x, y: y, width: step, height: step)), with: .color(Color(lfHex: 0x3F82EC)))
                    x += step * 2
                }
                y += step
                row += 1
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(
            Text("?")
                .font(LF.font(84))
                .foregroundStyle(Color.white)
                .lfStroke(Color(lfHex: 0x133A80), width: 4)
        )
    }
}

// MARK: - Candy Rain start (screen 17)

struct LFRainStartCard: View {
    @EnvironmentObject private var app: LFApp
    @EnvironmentObject private var save: SaveStore

    var body: some View {
        LFPopup {
            LFCard(title: L("rain.title"), tone: .purple, close: { app.sheet = nil }) {
                Image("endless").resizable().scaledToFit().frame(width: 140).padding(.top, -6).accessibilityHidden(true)
                Text(L("rain.body"))
                    .font(LF.body(18, 600))
                    .padding(.vertical, 6)
                LFGain(image: "trophy", text: LFText.number(save.data.bestScores[CandyRainModel.modeKey] ?? 0))
                    .padding(.top, 6)
                    .accessibilityIdentifier("rain.best")
                Text(L("rain.best"))
                    .font(LF.body(16, 600))
                    .foregroundStyle(LF.inkSoft)
                    .padding(.top, 2)
                Button(L("rain.start")) {
                    app.tapFeedback()
                    app.playRain()
                }
                .lfButton(.green, .normal, wide: true)
                .padding(.top, 12)
                .accessibilityIdentifier("button.startRain")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("screen.rain")
    }
}

// MARK: - Gift (screen 28)

/// Shows a gift that MoneyFlow already paid. "Double it" pays the coins once more after a rewarded ad.
struct LFGiftCard: View {
    @EnvironmentObject private var app: LFApp
    let gift: LFGift
    @State private var isBusy = false
    @State private var bob = false
    @State private var doubled = false

    private var coins: Int {
        switch gift {
        case .level(let input): return input.coins * (doubled ? 2 : 1)
        case .pass(let pass): return pass.coins
        }
    }

    /// Booster images and counts, in a fixed order.
    private var boosters: [(String, Int)] {
        switch gift {
        case .level(let input):
            return FrogBooster.allCases.compactMap { booster in
                guard let count = input.boosters[booster], count > 0 else { return nil }
                return (booster.imageName, count)
            }
        case .pass(let pass):
            return pass.freeHints > 0 ? [(FrogBooster.hint.imageName, pass.freeHints)] : []
        }
    }

    private var isPass: Bool {
        if case .pass = gift { return true }
        return false
    }

    var body: some View {
        LFPopup(sound: nil) {
            LFCard(title: L(isPass ? "gift.daily" : "gift.title"), tone: .purple) {
                Image("gift")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 150)
                    .offset(y: bob ? -7 : 0)
                    .padding(.top, -8)
                    .accessibilityHidden(true)
                HStack(spacing: 8) {
                    LFGain(image: "coin", text: "+\(coins)", size: 26, isWide: true)
                    ForEach(Array(boosters.enumerated()), id: \.offset) { _, item in
                        LFGain(image: item.0, text: "x\(item.1)", size: 26, isWide: true)
                    }
                }
                .padding(.vertical, 8)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("gift.contents")
                if !isPass && !doubled {
                    Button { Task { await double() } } label: { LFLabel(text: L("gift.double"), lead: .play) }
                        .lfButton(.pink, .normal, wide: true)
                        .padding(.top, 8)
                        .accessibilityIdentifier("button.double")
                }
                Button(L("common.claim")) { close() }
                    .lfButton(.green, .normal, wide: true)
                    .padding(.top, 6)
                    .accessibilityIdentifier("button.claim")
            }
            .disabled(isBusy)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("screen.gift")
        .onAppear {
            app.services.audio.play(.win)
            if !app.isCalm {
                withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { bob = true }
            }
        }
    }

    private func close() {
        app.services.audio.play(.coin)
        if isPass { app.money.passGiftShown() }
        app.sheet = nil
    }

    private func double() async {
        guard !isBusy, case .level(let input) = gift else { return }
        isBusy = true
        defer { isBusy = false }
        let result = await app.money.doubleGift(input)
        if result == .earned {
            doubled = true
            app.services.audio.play(.coin)
        } else if let key = result.messageKey {
            app.say(L(key))
        }
    }
}

// MARK: - After level 300

struct LFFinaleCard: View {
    @EnvironmentObject private var app: LFApp
    @EnvironmentObject private var save: SaveStore

    var body: some View {
        let stars = save.data.stars.filter { $0.key >= 1 && $0.key <= app.levelCount }.values.reduce(0, +)
        LFPopup(sound: nil) {
            LFCard(title: L("end.ribbon"), tone: .purple, close: { app.sheet = nil }) {
                HStack(alignment: .bottom, spacing: -14) {
                    Image("gus_jump").resizable().scaledToFit().frame(width: 170)
                    Image("trophy").resizable().scaledToFit().frame(width: 96)
                }
                .accessibilityHidden(true)
                // The long sentence stands in the card: in the ribbon it ran under the close button.
                Text(L("end.title"))
                    .font(LF.body(24, 800))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6)
                Text(L("end.body"))
                    .font(LF.body(18, 600))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 8)
                LFGain(image: "star", text: L("end.stars", ["n": stars, "m": app.levelCount * 3]), size: 22)
                    .accessibilityIdentifier("end.stars")
                Button(L("home.rain")) { app.tapFeedback(); app.sheet = .rain }
                    .lfButton(.purple, .normal, wide: true)
                    .padding(.top, 14)
                    .accessibilityIdentifier("button.endRain")
                Button(L("daily.title")) { app.tapFeedback(); app.sheet = .daily }
                    .lfButton(.blue, .normal, wide: true)
                    .padding(.top, 6)
                    .accessibilityIdentifier("button.endDaily")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("screen.finale")
        .onAppear { app.services.audio.play(.win) }
    }
}
