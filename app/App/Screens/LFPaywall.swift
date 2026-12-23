import StoreKit
import SwiftUI

enum LFLinks {
    static let privacy = URL(string: "https://mortukans.github.io/lickety-frogs/privacy.html")!
    static let terms = URL(string: "https://mortukans.github.io/lickety-frogs/terms.html")!
    static let support = URL(string: "https://mortukans.github.io/lickety-frogs/support.html")!
}

/// Screens 23 and 24: the No-Ads Pass. App Review: the price is the biggest number on the screen, bigger than the
/// trial button text; period, trial terms, renewal terms, Restore, Terms, Privacy and a close button visible at once.
struct LFPaywallView: View {
    @EnvironmentObject private var app: LFApp
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var money: MoneyFlow
    @Environment(\.openURL) private var openURL
    @State private var plan: String
    @State private var isBusy = false

    init(plan: String) {
        _plan = State(initialValue: plan == "month" ? "month" : "year")
    }

    private var preview: Bool { return app.launch.isPreview && !app.launch.isOffline }
    private var yearPrice: String? { return money.displayPrice(.passYearly) }
    private var monthPrice: String? { return money.displayPrice(.passMonthly) }
    private var foreverPrice: String? { return money.displayPrice(.removeAds) }
    /// Apple decides (IAP-04). In -preview without StoreKit the trial is shown as in the design.
    private var hasTrial: Bool { return money.isTrialAvailable || (preview && !money.productsLoaded) }

    var body: some View {
        GeometryReader { geometry in
            let short = geometry.size.height < 700
            ZStack(alignment: .topTrailing) {
                LinearGradient(stops: [
                    .init(color: Color(lfHex: 0x6A35D8), location: 0),
                    .init(color: Color(lfHex: 0x46209E), location: 0.34),
                    .init(color: Color(lfHex: 0x27145F), location: 1),
                ], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
                LFRays(color: Color.white.opacity(0.075))
                    .frame(width: 900, height: 900)
                    .mask(RadialGradient(colors: [.black, .clear], center: .center, startRadius: 60, endRadius: 430))
                    .position(x: geometry.size.width / 2, y: 150)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 0) {
                        Image("pass_hero")
                            .resizable()
                            .scaledToFit()
                            .frame(height: short ? 112 : min(178, geometry.size.height * 0.2))
                            .padding(.top, short ? 30 : 46)
                            .accessibilityHidden(true)
                        Text(L("pay.title"))
                            .font(LF.font(short ? 29 : 36))
                            .foregroundStyle(Color.white)
                            .lfStroke(Color(lfHex: 0x2A0F6E), width: 3)
                            .padding(.top, 6)
                            .accessibilityAddTraits(.isHeader)
                        VStack(alignment: .leading, spacing: short ? 4 : 8) {
                            ForEach(1...4, id: \.self) { index in
                                HStack(spacing: 10) {
                                    LFGlyph(kind: .check, size: 26)
                                    Text(L("pay.l\(index)"))
                                        .font(LF.body(short ? 16 : 18, 700))
                                        .foregroundStyle(Color.white)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                        .padding(.vertical, short ? 6 : 10)

                        plans
                            .padding(.top, 12)

                        // No price yet: no half sentence about it, the line below says why.
                        Text(price(for: plan) == nil ? "" : terms)
                            .font(LF.body(13, 600))
                            .foregroundStyle(Color(lfHex: 0xE3D8FF))
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 350)
                            .padding(.top, 10)
                            .padding(.bottom, 6)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("pay.terms")

                        if store.products.isEmpty && !preview {
                            VStack(spacing: 6) {
                                Text(store.isLoadingProducts ? L("net.loading") : L("net.offline"))
                                    .font(LF.body(15, 700))
                                    .foregroundStyle(Color.white)
                                    .multilineTextAlignment(.center)
                                if !store.isLoadingProducts {
                                    Button(L("net.retry")) { Task { await store.loadProducts() } }
                                        .lfButton(.blue, .small)
                                        .accessibilityIdentifier("button.retry")
                                }
                            }
                            .padding(.bottom, 6)
                        }

                        Button {
                            Task { await subscribe() }
                        } label: {
                            Text(plan == "year" && hasTrial ? L("pay.trial") : L("pay.buy"))
                                .font(LF.font(22))
                                .frame(maxWidth: 360, minHeight: short ? 56 : 62)
                        }
                        .lfButton(.yellow, .normal, wide: true)
                        .frame(maxWidth: 360)
                        .disabled(price(for: plan) == nil || isBusy || store.isPurchasing)
                        .opacity(price(for: plan) == nil ? 0.5 : 1)
                        .accessibilityIdentifier("button.subscribe")

                        if !money.hasRemoveAds, let forever = foreverPrice {
                            Button(L("pay.once", ["p": forever])) { Task { await buy(.removeAds) } }
                                .font(LF.body(15, 700))
                                .foregroundStyle(Color.white)
                                .underline()
                                .frame(minHeight: 44)
                                .accessibilityIdentifier("button.removeads")
                        }
                    }
                    .padding(.horizontal, 18)
                    .frame(maxWidth: .infinity)
                }
                // Always on screen, on every phone and text size (R01 B-004, App Review).
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    HStack(spacing: 6) {
                        linkButton(L("pay.restore"), id: "button.restore") { Task { await restore() } }
                        linkButton(L("pay.termsl"), id: "link.terms") { openURL(LFLinks.terms) }
                        linkButton(L("pay.privacy"), id: "link.privacy") { openURL(LFLinks.privacy) }
                    }
                    .frame(maxWidth: .infinity)
                    .background(Color(lfHex: 0x27145F).ignoresSafeArea(edges: .bottom))
                }

                LFCloseButton { close() }
                    .padding(.trailing, 14)
                    .padding(.top, 4)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("screen.paywall")
        .task {
            if store.products.isEmpty { await store.loadProducts() }
        }
    }

    /// The true saving in the player's own prices (the text says 58, which is right for euros). R01 B-031.
    private var savingsBadge: String? {
        guard let year = store.products[.passYearly]?.price, let month = store.products[.passMonthly]?.price, month > 0 else {
            return preview ? L("pay.save") : nil
        }
        let share = 1 - NSDecimalNumber(decimal: year).doubleValue / (NSDecimalNumber(decimal: month).doubleValue * 12)
        let percent = Int((share * 100).rounded(.down))
        return percent > 0 ? L("pay.save").replacingOccurrences(of: "58", with: String(percent)) : nil
    }

    private var plans: some View {
        HStack(spacing: 10) {
            planCard(id: "year", name: L("pay.year"), price: yearPrice,
                     detail: yearPrice.map { hasTrial ? L("pay.year.d", ["p": $0]) : L("pay.year.only", ["p": $0]) } ?? "",
                     badge: savingsBadge)
            planCard(id: "month", name: L("pay.month"), price: monthPrice,
                     detail: monthPrice.map { L("pay.month.d", ["p": $0]) } ?? "", badge: nil)
        }
        .frame(maxWidth: 360)
    }

    private func planCard(id: String, name: String, price: String?, detail: String, badge: String?) -> some View {
        let isOn = plan == id
        return Button {
            app.tapFeedback()
            plan = id
        } label: {
            VStack(spacing: 2) {
                Text(name).font(LF.body(20, 800))
                // The price: the largest number on the screen.
                Text(price ?? "–")
                    .font(LF.font(30))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(detail)
                    .font(LF.body(15, 600))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(isOn ? LF.ink : Color.white)
            .padding(.horizontal, 8)
            .padding(.top, 15)
            .padding(.bottom, 11)
            .frame(maxWidth: .infinity, minHeight: 128)
            .background(
                RoundedRectangle(cornerRadius: 22)
                    .fill(isOn ? LF.card : Color.white.opacity(0.12))
                    .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(isOn ? LF.gold : Color.white.opacity(0.35), lineWidth: isOn ? 4 : 2))
                    .shadow(color: Color.black.opacity(isOn ? 0.25 : 0), radius: 0, y: 6)
            )
            .overlay(alignment: .top) {
                if let badge = badge {
                    Text(badge)
                        .font(LF.font(14))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 10).fill(LF.red))
                        .offset(y: -12)
                }
            }
        }
        .buttonStyle(LFPressStyle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOn ? [.isSelected, .isButton] : .isButton)
        .accessibilityIdentifier("plan.\(id)")
    }

    private func linkButton(_ title: String, id: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(LF.body(15, 700))
            .foregroundStyle(Color.white)
            .underline()
            .padding(.horizontal, 13)
            .frame(minHeight: 44)
            .accessibilityIdentifier(id)
    }

    private var terms: String {
        if plan == "year" {
            let price = yearPrice ?? "–"
            return hasTrial ? L("pay.terms.year", ["p": price]) : L("pay.terms.yearonly", ["p": price])
        }
        return L("pay.terms.month", ["p": monthPrice ?? "–"])
    }

    private func price(for plan: String) -> String? {
        return plan == "year" ? yearPrice : monthPrice
    }

    private func close() {
        app.tapFeedback()
        app.closePaywall()
    }

    private func subscribe() async {
        await buy(plan == "year" ? .passYearly : .passMonthly)
    }

    private func buy(_ kind: ProductKind) async {
        guard !isBusy else { return }
        app.tapFeedback()
        if preview && store.products[kind] == nil {
            app.say(L("pay.demo"))
            return
        }
        isBusy = true
        defer { isBusy = false }
        switch await money.buy(kind) {
        case .success:
            app.say(L("buy.thanks"))
            app.closePaywall()
        case .pending: app.say(L("buy.pending"))
        case .cancelled: break
        case .failed: app.say(L("buy.failed"))
        }
    }

    private func restore() async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        switch await money.restore() {
        case .found:
            app.say(L("buy.restored"))
            app.closePaywall()
        case .nothing: app.say(L("buy.notfound"))
        case .cancelled: break
        }
    }
}

/// Soft light rays (win screen, paywall).
struct LFRays: View {
    var color: Color = Color(lfHex: 0xFFF0AA, alpha: 0.17)
    var count = 18

    var body: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = max(size.width, size.height)
            let slice = Double.pi * 2 / Double(count)
            for index in 0..<count {
                let start = Double(index) * slice
                var path = Path()
                path.move(to: center)
                path.addArc(center: center, radius: radius, startAngle: .radians(start), endAngle: .radians(start + slice * 0.45), clockwise: false)
                path.closeSubpath()
                context.fill(path, with: .color(color))
            }
        }
    }
}
