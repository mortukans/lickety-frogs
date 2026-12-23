import UIKit

/// Short vibrations. Respects the game's own switch; iOS adds the system setting on top.
@MainActor
final class Haptics {
    var isOn = true

    private let light = UIImpactFeedbackGenerator(style: .light)
    private let medium = UIImpactFeedbackGenerator(style: .medium)
    private let soft = UIImpactFeedbackGenerator(style: .soft)
    private let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private var lastSoft: TimeInterval = 0
    private let heavy = UIImpactFeedbackGenerator(style: .heavy)
    private let selection = UISelectionFeedbackGenerator()
    private let notice = UINotificationFeedbackGenerator()

    /// Call when a level starts, so the first tap has no delay.
    func prepare() {
        guard isOn else { return }
        light.prepare()
        medium.prepare()
        notice.prepare()
    }

    /// Buttons, picking something up.
    func tap() {
        guard isOn else { return }
        light.impactOccurred()
        light.prepare()
    }

    /// Very many small things, one candy each. At most every 60 ms.
    func brush() {
        let now = ProcessInfo.processInfo.systemUptime
        guard isOn, now - lastSoft >= 0.06 else { return }
        lastSoft = now
        soft.impactOccurred(intensity: 0.4)
    }

    /// "That does not work": a hard, dry knock.
    func knock() {
        guard isOn else { return }
        rigid.impactOccurred()
    }

    /// Placing, landing, a normal clear.
    func thump() {
        guard isOn else { return }
        medium.impactOccurred()
        medium.prepare()
    }

    /// Big clears and celebrations. `strength` from 0 to 1.
    func boom(strength: CGFloat = 1) {
        guard isOn else { return }
        heavy.impactOccurred(intensity: min(1, max(0, strength)))
    }

    func tick() {
        guard isOn else { return }
        selection.selectionChanged()
    }

    func success() {
        guard isOn else { return }
        notice.notificationOccurred(.success)
    }

    func mistake() {
        guard isOn else { return }
        notice.notificationOccurred(.error)
    }
}
