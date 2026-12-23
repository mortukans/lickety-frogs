import SwiftUI

/// Screen 06: Gus on his pad, side tiles, gift bar and the next level button.
struct LFHomeView: View {
    @EnvironmentObject private var app: LFApp
    @EnvironmentObject private var economy: Economy
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var save: SaveStore
    @EnvironmentObject private var money: MoneyFlow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var pose = "idle"
    @State private var hop = false
    @State private var breathe = false
    @State private var nudge = false

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let height = geometry.size.height
            let short = height < 640
            ZStack(alignment: .top) {
                // Gus on the big pad.
                hero(width: width, screen: height + geometry.safeAreaInsets.top + geometry.safeAreaInsets.bottom)
                    .frame(width: width, height: height * 0.36)
                    .position(x: width / 2, y: height * (short ? 0.47 : 0.5))

                VStack(spacing: 0) {
                    topBar
                    Image("logo")
                        .resizable()
                        .scaledToFit()
                        .frame(width: min(330, width * (short ? 0.6 : 0.78)))
                        .shadow(color: Color(lfHex: 0x041E3C, alpha: 0.35), radius: 10, y: 8)
                        .padding(.top, short ? 0 : 8)
                        .accessibilityLabel(L("app.name"))
                    Spacer()
                    cta
                        .padding(.bottom, LFLayout.tabBarHeight + (short ? 10 : 22))
                }

                sideTiles
                    .padding(.horizontal, 12)
                    .padding(.top, height * (short ? 0.27 : 0.31))
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("screen.home")
        .onAppear(perform: appeared)
        .onChange(of: money.pendingPassGift) { _, gift in
            if let gift = gift, app.sheet == nil { app.sheet = .gift(.pass(gift)) }
        }
        // After the gift of level 300 is closed.
        .onChange(of: app.sheet) { _, sheet in if sheet == nil { app.showFinaleIfDue() } }
    }

    private var topBar: some View {
        HStack {
            LFCoinPill(coins: economy.coins) { app.tapFeedback(); app.open(.shop) }
            Spacer()
            LFRoundButton(glyph: .gear, label: L("set.title"), id: "button.settings") {
                app.tapFeedback()
                app.sheet = .settings
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 4)
    }

    private func hero(width: CGFloat, screen: CGFloat) -> some View {
        // style.css: #hero is 33 % of the screen, Gus 108 % of that; the pad is 82 % wide and hangs 47 % lower.
        let frog = min(width * 0.80, screen * 0.356)
        let pad = min(350, width * 0.82)
        return ZStack(alignment: .bottom) {
            Image("pad")
                .resizable()
                .scaledToFit()
                .frame(width: pad, height: pad)
                .offset(y: pad * 0.45)
                .accessibilityHidden(true)
            Button {
                tapGus()
            } label: {
                LFFrogWithHat(frog: "gus_\(pose)", hat: LFPrefs.hat(save, isPass: money.isPass), size: frog)
                    .scaleEffect(x: breathe ? 1.022 : 1, y: breathe ? 0.972 : 1, anchor: .bottom)
                    .offset(y: hop ? -frog * 0.3 : 0)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("a11y.gus"))
            .accessibilityIdentifier("button.gus")
        }
    }

    private var sideTiles: some View {
        HStack(alignment: .top) {
            VStack(spacing: 14) {
                tile(image: "daily", text: L("home.daily"), dot: !economy.isDailyDone(), id: "button.daily") {
                    app.sheet = .daily
                }
            }
            Spacer()
            VStack(spacing: 14) {
                if !money.isAdFree {
                    tile(image: "noads", text: L("home.noads"), dot: false, id: "button.noads") {
                        app.openPaywall(from: .home)
                    }
                }
                tile(image: "endless", text: L("home.rain").components(separatedBy: " ").last ?? L("home.rain"), dot: false, id: "button.rain") {
                    app.sheet = .rain
                }
                .accessibilityLabel(L("home.rain"))
            }
        }
    }

    private func tile(image: String, text: String, dot: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button {
            app.tapFeedback()
            action()
        } label: {
            VStack(spacing: 2) {
                Image(image).resizable().scaledToFit().frame(height: 50)
                Text(text)
                    .font(LF.font(14, 800))
                    .foregroundStyle(Color(lfHex: 0x1F3558))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .padding(.bottom, 5)
            .frame(width: 74, height: 78, alignment: .bottom)
            .background(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(LinearGradient(colors: [Color.white.opacity(0.96), Color(lfHex: 0xE2F4FF, alpha: 0.92)], startPoint: .top, endPoint: .bottom))
                    .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.white, lineWidth: 2))
                    .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color(lfHex: 0x8FB6CF)).offset(y: 5))
                    .shadow(color: Color(lfHex: 0x041832, alpha: 0.28), radius: 8, y: 10)
            )
            .overlay(alignment: .topTrailing) {
                if dot {
                    Text("1")
                        .font(LF.font(14))
                        .foregroundStyle(Color.white)
                        .frame(minWidth: 22, minHeight: 22)
                        .background(Circle().fill(LinearGradient(colors: [Color(lfHex: 0xFF6F7A), Color(lfHex: 0xE01E3C)], startPoint: .top, endPoint: .bottom)))
                        .overlay(Circle().strokeBorder(Color.white, lineWidth: 2.5))
                        .offset(x: 5, y: -6)
                        .accessibilityHidden(true)
                }
            }
        }
        .buttonStyle(LFPressStyle())
        .accessibilityIdentifier(id)
    }

    private var cta: some View {
        let number = app.currentLevel
        let level = app.level(number)
        let progress = money.giftProgress
        let every = progress.every
        let done = progress.done
        let next = progress.nextGiftLevel
        let allDone = save.data.highestLevelFinished >= app.levelCount
        let tone: LFTone = allDone ? .green : level?.hard == .superHard ? .pink : (level?.hard == .hard ? .purple : .green)
        return VStack(spacing: 12) {
            if !allDone {
                HStack(spacing: 8) {
                    Text(L("home.giftat", ["n": next]))
                        .font(LF.font(15, 700))
                        .foregroundStyle(Color.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    LFBar(value: Double(done) / Double(max(1, every)))
                        .frame(width: 112)
                    Image("gift").resizable().scaledToFit().frame(height: 44).padding(.vertical, -8)
                }
                .padding(.leading, 14)
                .padding(.trailing, 6)
                .frame(height: 40)
                .background(Capsule().fill(LF.hud).overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 2)))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(L("home.giftat", ["n": next]))
                .accessibilityIdentifier("giftbar")
            }
            Button {
                app.tapFeedback()
                if allDone { app.open(.map) } else { app.playNext() }
            } label: {
                VStack(spacing: 0) {
                    Text(allDone ? L("home.pick") : L("common.level", ["n": number]))
                    if !allDone, let tag = level?.hard {
                        Text(L(tag == .superHard ? "home.super" : "home.hard"))
                            .font(LF.font(17))
                    }
                }
                .frame(minWidth: 192, minHeight: LF.isShortPhone ? 68 : 84)
            }
            .lfButton(tone, .big)
            .scaleEffect(x: nudge ? 1.04 : 1, y: nudge ? 0.97 : 1)
            .accessibilityIdentifier("button.play")
        }
    }

    // MARK: Behaviour

    private func appeared() {
        if !reduceMotion && !LFPrefs.read(save).calmMotion {
            withAnimation(.easeInOut(duration: 1.3).repeatForever(autoreverses: true)) { breathe = true }
            withAnimation(.easeInOut(duration: 1.2).delay(1.0).repeatForever(autoreverses: true)) { nudge = true }
        }
        // The pass holder's gift, once a day, paid by MoneyFlow. (The kit's daily coin gift is not used in this game.)
        money.claimPassGiftIfDue()
        if app.sheet == nil, let gift = money.pendingPassGift {
            app.sheet = .gift(.pass(gift))
        }
        app.showFinaleIfDue()
    }

    private func tapGus() {
        app.services.audio.play(.lfRibbit)
        app.services.haptics.thump()
        pose = ["wave", "jump", "open"].randomElement() ?? "jump"
        withAnimation(.spring(response: 0.25, dampingFraction: 0.5)) { hop = true }
        Task {
            try? await Task.sleep(nanoseconds: 280_000_000)
            withAnimation(.spring(response: 0.3, dampingFraction: 0.55)) { hop = false }
            try? await Task.sleep(nanoseconds: 620_000_000)
            pose = "idle"
        }
    }
}

extension SoundName {
    /// Same file the play field uses for Gus. Declared here too in case the play agent renames theirs.
    static let lfRibbit = SoundName("ribbit")
}
