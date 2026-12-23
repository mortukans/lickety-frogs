import SwiftUI

/// The cream card with 34 pt corners and the title ribbon half outside it (SCREENS.md, fixed layout rules).
struct LFCard<Content: View>: View {
    let title: String
    var tone: LFTone = .green
    var close: (() -> Void)?
    let content: Content

    init(title: String, tone: LFTone = .green, close: (() -> Void)? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.tone = tone
        self.close = close
        self.content = content()
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 34, style: .continuous)
        VStack(spacing: 0) {
            content
        }
        .multilineTextAlignment(.center)
        .foregroundStyle(LF.ink)
        .padding(.top, 50)
        .padding(.horizontal, 20)
        .padding(.bottom, 20)
        .frame(maxWidth: 352)
        .background(
            shape
                .fill(LinearGradient(colors: [LF.card, LF.cardBottom], startPoint: .top, endPoint: .bottom))
                .overlay(shape.strokeBorder(Color.white, lineWidth: 4))
                .overlay(shape.inset(by: 4).strokeBorder(LF.cardLine, lineWidth: 2))
                .background(shape.fill(LF.cardEdge).offset(y: 8))
                .shadow(color: Color.black.opacity(0.4), radius: 25, y: 24)
        )
        .overlay(alignment: .top) {
            LFRibbon(text: title, tone: tone)
                .offset(y: -26)
        }
        .overlay(alignment: .topTrailing) {
            if let close = close {
                LFCloseButton(action: close)
                    .offset(x: 8, y: -18)
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 26)
    }
}

struct LFRibbon: View {
    let text: String
    var tone: LFTone = .green

    var body: some View {
        Text(text)
            .font(LF.font(27))
            .foregroundStyle(Color.white)
            .lfStroke(tone.stroke, width: 2)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, 26)
            .padding(.top, 8)
            .padding(.bottom, 8)
            .frame(minWidth: 250)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(LinearGradient(colors: [tone == .pink ? Color(lfHex: 0xFF7F8A) : tone.top, tone == .pink ? LF.red : tone.bottom],
                                         startPoint: .top, endPoint: .bottom))
                    .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(tone.lip).offset(y: 5))
                    .shadow(color: Color.black.opacity(0.25), radius: 8, y: 10)
            )
            .accessibilityAddTraits(.isHeader)
    }
}

/// Dark scrim with a card in the middle. Used for every popup.
struct LFPopup<Content: View>: View {
    /// nil: the card brings its own sound.
    let sound: SoundName?
    let content: Content

    init(sound: SoundName? = .popup, @ViewBuilder content: () -> Content) {
        self.sound = sound
        self.content = content()
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                LF.scrim.ignoresSafeArea()
                    .accessibilityHidden(true)
                ScrollView(.vertical, showsIndicators: false) {
                    content
                        .modifier(LFPopIn(sound: sound))
                        .padding(.vertical, 16)
                        .frame(maxWidth: .infinity, minHeight: geometry.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .transition(.opacity)
    }
}

/// How every card arrives: from 0.72 of its size, 40 pt up, on a spring of 380 ms, with a sound (GAME-DESIGN 7, R01 B-048).
struct LFPopIn: ViewModifier {
    @EnvironmentObject private var app: LFApp
    let sound: SoundName?
    @State private var isIn = false

    func body(content: Content) -> some View {
        let isThere = isIn || app.isCalm
        content
            .scaleEffect(isThere ? 1 : 0.72)
            .offset(y: isThere ? 0 : 40)
            .onAppear {
                guard !isIn else { return }
                if let sound = sound { app.services.audio.play(sound, volume: 0.55) }
                withAnimation(.spring(response: 0.38, dampingFraction: 0.62)) { isIn = true }
            }
    }
}

/// White row with a title, an optional small line and a switch (settings, pause).
struct LFToggleRow: View {
    let title: String
    var detail: String?
    @Binding var isOn: Bool
    let id: String

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(LF.body(18, 700)).foregroundStyle(LF.ink)
                    if let detail = detail {
                        Text(detail).font(LF.body(14, 600)).foregroundStyle(LF.inkSoft)
                    }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 4)
                ZStack(alignment: isOn ? .trailing : .leading) {
                    Capsule().fill(isOn ? LF.green : Color(lfHex: 0xB9B2C9)).frame(width: 58, height: 34)
                    Circle()
                        .fill(LinearGradient(colors: [Color.white, Color(lfHex: 0xE4E0EE)], startPoint: .top, endPoint: .bottom))
                        .frame(width: 28, height: 28)
                        .shadow(color: Color.black.opacity(0.3), radius: 2, y: 2)
                        .padding(3)
                }
                .frame(width: 58, height: 34)
                .animation(.spring(response: 0.25, dampingFraction: 0.7), value: isOn)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(RoundedRectangle(cornerRadius: 18).fill(Color.white).overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Color(lfHex: 0xEFE2C2), lineWidth: 2)))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(detail.map { "\(title). \($0)" } ?? title)
        .accessibilityValue(isOn ? L("common.on") : L("common.off"))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier(id)
    }
}

/// White list item of the shop and the rescue card: picture, title, small line, then a button.
struct LFItemRow<Trailing: View>: View {
    let image: String
    let title: String
    var detail: String?
    let trailing: Trailing

    init(image: String, title: String, detail: String? = nil, @ViewBuilder trailing: () -> Trailing) {
        self.image = image
        self.title = title
        self.detail = detail
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(image).resizable().scaledToFit().frame(width: 62, height: 62).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(LF.body(18, 800)).foregroundStyle(LF.ink)
                if let detail = detail {
                    Text(detail).font(LF.body(14.5, 600)).foregroundStyle(LF.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 22).fill(Color.white)
                .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(Color(lfHex: 0xF1E5C6), lineWidth: 2))
                .background(RoundedRectangle(cornerRadius: 22).fill(Color(lfHex: 0xE2D1A6)).offset(y: 4))
        )
    }
}

/// A short dark message in the middle of the screen.
struct LFToast: View {
    let text: String

    var body: some View {
        Text(text)
            .font(LF.body(17, 700))
            .foregroundStyle(Color.white)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 18)
            .padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 18).fill(Color(lfHex: 0x141032, alpha: 0.94)))
            .padding(.horizontal, 28)
            .accessibilityAddTraits(.updatesFrequently)
            .accessibilityIdentifier("toast")
    }
}
