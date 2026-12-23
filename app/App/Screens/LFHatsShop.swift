import StoreKit
import SwiftUI

// MARK: - Hats (screen 21)

struct LFHatsView: View {
    @EnvironmentObject private var app: LFApp
    @EnvironmentObject private var economy: Economy
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var save: SaveStore
    @State private var isBusy = false

    var body: some View {
        LFSheetScreen(title: L("hats.title"), screenID: "screen.hats") {
            LFCoinPill(coins: economy.coins) { app.tapFeedback(); app.open(.shop) }
        } content: {
            Text(L("hats.body"))
                .font(LF.body(17, 600))
                .foregroundStyle(LF.inkSoft)
                .padding(.bottom, 12)
                .padding(.top, -4)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(LFHat.all) { hat in
                    cell(hat)
                }
            }
        }
        .disabled(isBusy)
    }

    private func owns(_ hat: LFHat) -> Bool {
        return hat.isPassOnly ? store.isPass : save.data.ownedSkins.contains(hat.id)
    }

    private func cell(_ hat: LFHat) -> some View {
        let isWorn = save.data.selectedSkin == hat.id && owns(hat)
        let isOwned = owns(hat)
        return VStack(spacing: 4) {
            LFFrogWithHat(frog: "gus_idle", hat: hat.id, size: 122)
                .padding(.top, 26)
                .accessibilityHidden(true)
            Text(hat.name)
                .font(LF.body(17, 800))
                .foregroundStyle(LF.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if isWorn {
                Button(L("hats.worn")) { wear("") }
                    .lfButton(.grey, .small, wide: true)
                    .accessibilityIdentifier("hat.\(hat.id).worn")
            } else if isOwned {
                Button(L("hats.wear")) { wear(hat.id) }
                    .lfButton(.green, .small, wide: true)
                    .accessibilityIdentifier("hat.\(hat.id).wear")
            } else if hat.isPassOnly {
                Button(L("hats.pass")) { app.tapFeedback(); app.openPaywall(from: .hats) }
                    .lfButton(.purple, .small, wide: true)
                    .accessibilityIdentifier("hat.\(hat.id).pass")
            } else {
                Button { buy(hat) } label: { LFLabel(text: LFText.number(hat.price), lead: .image("coin")) }
                    .lfButton(.yellow, .small, wide: true)
                    .accessibilityLabel("\(hat.name), \(L("a11y.coins", ["n": hat.price]))")
                    .accessibilityIdentifier("hat.\(hat.id).buy")
            }
            if !isOwned {
                Button { Task { await tryOnce(hat) } } label: { LFLabel(text: L("hats.try"), lead: .play) }
                    .lfButton(.pink, .small, wide: true)
                    .accessibilityIdentifier("hat.\(hat.id).try")
            }
        }
        .padding(10)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(
            RoundedRectangle(cornerRadius: 24).fill(Color.white)
                .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(isWorn ? Color(lfHex: 0x3FC04A) : Color(lfHex: 0xF1E5C6), lineWidth: isWorn ? 4 : 2))
                .background(RoundedRectangle(cornerRadius: 24).fill(isWorn ? LFTone.green.lip : Color(lfHex: 0xE2D1A6)).offset(y: 4))
        )
        .accessibilityElement(children: .contain)
    }

    private func wear(_ id: String) {
        app.tapFeedback()
        save.update { $0.selectedSkin = id }
    }

    private func buy(_ hat: LFHat) {
        app.tapFeedback()
        guard !owns(hat) else { return }
        guard economy.spendCoins(hat.price, item: "hat_\(hat.id)") else {
            app.say(L("common.nocoins"))
            return
        }
        app.track("hat_bought", ["hat": hat.id])
        app.services.audio.play(.unlock)
        save.update { data in
            if !data.ownedSkins.contains(hat.id) { data.ownedSkins.append(hat.id) }
            data.selectedSkin = hat.id
        }
        app.say(L("hats.bought"))
    }

    /// Rewarded: the hat for one level, then the next level starts.
    private func tryOnce(_ hat: LFHat) async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        let result = await app.money.tryHatWithAd()
        if result == .earned {
            LFPrefs.change(save) { $0.tryHat = hat.id }
            app.playNext()
        } else if let key = result.messageKey {
            app.say(L(key))
        }
    }
}

// MARK: - Shop (screen 22)

struct LFShopView: View {
    @EnvironmentObject private var app: LFApp
    @EnvironmentObject private var economy: Economy
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var money: MoneyFlow
    @State private var isBusy = false

    private let packs: [(ProductKind, String, String)] = [
        (.coinsSmall, "coins_s", "p1"), (.coinsMedium, "coins_m", "p2"), (.coinsLarge, "coins_l", "p3"),
    ]

    var body: some View {
        let preview = app.launch.isPreview && !app.launch.isOffline
        let amounts = packs.map { money.coinAmount($0.0) }
        LFSheetScreen(title: L("shop.title"), screenID: "screen.shop") {
            LFCoinPill(coins: economy.coins)
        } content: {
            if !store.isPass {
                Button {
                    app.tapFeedback()
                    app.openPaywall(from: .shop)
                } label: {
                    HStack(spacing: 10) {
                        Image("crown").resizable().scaledToFit().frame(width: LF.isShortPhone ? 66 : 92).padding(.vertical, -6).padding(.leading, -6)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(L("shop.pass")).font(LF.body(24, 800)).lineLimit(1).minimumScaleFactor(0.7)
                            Text(L("shop.pass.d")).font(LF.body(15, 600)).foregroundStyle(Color(lfHex: 0xECE0FF))
                        }
                        .foregroundStyle(Color.white)
                        .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        // Only when Apple says the trial is still open (R01 B-014).
                        if money.isTrialAvailable || preview {
                        Text("\(L("common.free")) 7d")
                            .font(LF.font(17))
                            .foregroundStyle(Color.white)
                            .lfStroke(LFTone.yellow.stroke, width: 1.5)
                            .padding(.horizontal, 12)
                            .frame(height: 40)
                            .background(RoundedRectangle(cornerRadius: 16).fill(LinearGradient(colors: [LFTone.yellow.top, LFTone.yellow.bottom], startPoint: .top, endPoint: .bottom)))
                        }
                    }
                    .padding(16)
                    .background(
                        RoundedRectangle(cornerRadius: 26)
                            .fill(LinearGradient(colors: [Color(lfHex: 0x8B4CF0), Color(lfHex: 0x4A1FB0), Color(lfHex: 0x2F1A86)], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .overlay(RoundedRectangle(cornerRadius: 26).strokeBorder(Color.white.opacity(0.22), lineWidth: 3))
                            .background(RoundedRectangle(cornerRadius: 26).fill(Color(lfHex: 0x26106A)).offset(y: 5))
                    )
                }
                .buttonStyle(LFPressStyle())
                .padding(.bottom, 14)
                .accessibilityIdentifier("button.pass")
            }

            HStack(spacing: 10) {
                ForEach(0..<3, id: \.self) { index in
                    let pack = packs[index]
                    VStack(spacing: 2) {
                        Image(pack.1).resizable().scaledToFit().frame(width: 78, height: 78)
                        Text(LFText.number(amounts[index])).font(LF.body(19, 800)).foregroundStyle(LF.ink)
                        Button(money.displayPrice(pack.0) ?? "–") { Task { await buy(pack.0) } }
                            .lfButton(.green, .small, wide: true)
                            .disabled(money.displayPrice(pack.0) == nil)
                            .accessibilityIdentifier("shop.pack.\(index + 1)")
                    }
                    .padding(.horizontal, 6)
                    .padding(.top, 10)
                    .padding(.bottom, 8)
                    .frame(maxWidth: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: 22).fill(Color.white)
                            .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(Color(lfHex: 0xF1E5C6), lineWidth: 2))
                            .background(RoundedRectangle(cornerRadius: 22).fill(Color(lfHex: 0xE2D1A6)).offset(y: 4))
                    )
                    .overlay(alignment: .top) {
                        if index == 2 {
                            Text(L("shop.best"))
                                .font(LF.font(13))
                                .foregroundStyle(Color.white)
                                .padding(.horizontal, 9)
                                .background(Capsule().fill(LF.red))
                                .offset(y: -9)
                        }
                    }
                    .accessibilityElement(children: .contain)
                }
            }
            .padding(.bottom, 12)

            if store.products.isEmpty && !preview {
                offlineRow
                    .padding(.bottom, 12)
            }

            LFItemRow(image: "coin", title: L("shop.free"), detail: L("shop.free.d", ["n": money.freeCoinsAmount])) {
                Button { Task { await freeCoins() } } label: { LFLabel(text: L("common.watch"), lead: .play) }
                    .lfButton(.pink, .small)
                    .accessibilityIdentifier("shop.free")
            }
            .padding(.bottom, 12)

            LFItemRow(image: "gift", title: L("shop.booster"), detail: L("shop.booster.d")) {
                Button { boosterBox() } label: { LFLabel(text: LFText.number(money.boosterBoxPrice), lead: .image("coin")) }
                    .lfButton(.yellow, .small)
                    .accessibilityIdentifier("shop.boosterbox")
            }
            .padding(.bottom, 12)

            if !money.isAdFree {
                LFItemRow(image: "noads", title: L("shop.remove"), detail: L("shop.remove.d")) {
                    Button(money.displayPrice(.removeAds) ?? "–") { Task { await buy(.removeAds) } }
                        .lfButton(.green, .small)
                        .disabled(money.displayPrice(.removeAds) == nil)
                        .accessibilityIdentifier("shop.removeads")
                }
                .padding(.bottom, 12)
            }
        }
        .disabled(isBusy || store.isPurchasing)
    }

    private var offlineRow: some View {
        VStack(spacing: 8) {
            Text(store.isLoadingProducts ? L("net.loading") : L("net.offline"))
                .font(LF.body(16, 700))
                .foregroundStyle(LF.inkSoft)
                .multilineTextAlignment(.center)
            if !store.isLoadingProducts {
                Button(L("net.retry")) { Task { await store.loadProducts() } }
                    .lfButton(.blue, .small)
                    .accessibilityIdentifier("button.retry")
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("shop.offline")
    }

    private func buy(_ kind: ProductKind) async {
        app.tapFeedback()
        if app.launch.isPreview && store.products[kind] == nil {
            app.say(L("pay.demo"))
            return
        }
        switch await money.buy(kind) {
        case .success:
            app.services.audio.play(.coin)
            app.say(L("buy.thanks"))
        case .pending: app.say(L("buy.pending"))
        case .cancelled: break
        case .failed: app.say(L("buy.failed"))
        }
    }

    private func freeCoins() async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        let result = await money.freeCoins()
        if result == .earned {
            app.services.audio.play(.coin)
        } else if let key = result.messageKey {
            app.say(L(key))
        }
    }

    private func boosterBox() {
        app.tapFeedback()
        guard money.buyBoosterBox() else {
            app.say(L("common.nocoins"))
            return
        }
        app.services.audio.play(.coin)
        app.say(L("shop.boxgot"))
    }
}
