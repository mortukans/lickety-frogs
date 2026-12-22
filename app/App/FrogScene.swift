import SpriteKit

/// What the scene tells the screen around it. The scene knows nothing about coins, ads, sound files or text.
@MainActor
protocol FrogSceneHost: AnyObject {
    func sceneDidHop()
    func sceneDidLand()
    func sceneDidLick(_ kind: LickKind, run: Int)
    func sceneDidFillFrog()
    func sceneDidLoseSnail()
    func sceneWasBlocked(_ reason: HopBlock)
    func sceneDidProgress(_ share: Double)
    func sceneDidWin(goldCandies: Int)
    func sceneIsStuck()
}

/// SKELETON of the play field: complete rules, plain movement. It plays every level from start to end.
/// Missing on purpose (milestone M3 in 01-DEVELOPER-AGENT.md): springs, whip tongue, shards, rings, combo words, blink, hats,
/// sacks, chains, snail, ice picture, twist cards. The prototype shows how each of them moves.
///
/// The rule to keep: the engine runs AHEAD. `state` is always the truth. The nodes only show what already happened.
@MainActor
final class FrogScene: SKScene {
    weak var host: FrogSceneHost?

    private(set) var definition = LevelDefinition(grid: ["w"], queues: ["w1"])
    private(set) var state = FrogEngine.start(LevelDefinition(grid: ["w"], queues: ["w1"]))
    private(set) var isOver = false
    var isChoosingBigLick = false

    private final class FrogNode: SKNode {
        let colorName: String
        let body: SKSpriteNode
        let number = SKLabelNode(fontNamed: nil)
        let tongue = SKShapeNode()
        let tip = SKShapeNode(circleOfRadius: 5)

        init(frog: Frog, size: CGFloat, fontName: String?) {
            colorName = CandyColor.allCases[frog.color].assetName
            body = SKSpriteNode(imageNamed: "frog_\(colorName)_idle")
            super.init()
            body.size = CGSize(width: size, height: size)
            // All frogs share one frame: feet near the bottom, belly number at 73 %, mouth at 53.5 % from the top.
            body.anchorPoint = CGPoint(x: 0.5, y: 0.08)
            addChild(body)
            number.fontName = fontName
            number.fontSize = size * 0.235
            number.verticalAlignmentMode = .center
            number.position = CGPoint(x: 0, y: size * (1 - 0.73 - 0.08))
            number.zPosition = 1
            addChild(number)
            tongue.strokeColor = SKColor(red: 0.95, green: 0.25, blue: 0.48, alpha: 1)
            tongue.lineCap = .round
            tongue.lineWidth = size * 0.10
            tongue.zPosition = 5
            tip.fillColor = tongue.strokeColor
            tip.strokeColor = .clear
            tip.zPosition = 6
            tip.isHidden = true
        }

        required init?(coder aDecoder: NSCoder) { return nil }

        func show(_ expression: String) {
            body.texture = SKTexture(imageNamed: "frog_\(colorName)_\(expression)")
        }

        var mouth: CGPoint {
            return CGPoint(x: position.x, y: position.y + body.size.height * xScale * (1 - 0.535 - 0.08))
        }
    }

    // Nodes that mirror the engine.
    private var candyNodes: [[SKSpriteNode]] = []
    private var lineNodes: [[FrogNode]] = []
    private var padNodes: [SKSpriteNode] = []
    private var frogOnPad: [Int: FrogNode] = [:]

    // Layout.
    private var cell: CGFloat = 20
    private var pictureLeft: CGFloat = 0
    private var pictureBottom: CGFloat = 0
    private var frogSize: CGFloat = 70
    private var padY: CGFloat = 0
    private var laneTop: CGFloat = 0

    // Clock.
    private var lastTime: TimeInterval = 0
    private var clock: TimeInterval = 0
    private var nextTick: TimeInterval = 0
    private var streak = 0
    /// Candies in a row for pitch and combo words. Not called `run`, because SKNode has methods with that name.
    private var candyRun = 0
    private var lastLickAt: TimeInterval = -10
    private var waitingTaps: [Int] = []
    private var isReady = false
    /// PostScript name of Baloo 2 ExtraBold. Set it from FontRegistry before `load`.
    var numberFontName: String?

    // MARK: Loading

    func load(_ definition: LevelDefinition) {
        self.definition = definition
        state = FrogEngine.start(definition)
        isOver = false
        waitingTaps = []
        streak = 0
        candyRun = 0
        isReady = true
        if size.width > 1 { rebuild() }
    }

    override func didMove(to view: SKView) {
        backgroundColor = .clear
        view.ignoresSiblingOrder = true
        if isReady { rebuild() }
    }

    override func didChangeSize(_ oldSize: CGSize) {
        if isReady && size.width > 1 && size != oldSize { rebuild() }
    }

    /// Builds all nodes from `state`. Also used after a booster, after a rescue and when the size changes.
    private func rebuild() {
        removeAllChildren()
        frogOnPad = [:]
        layoutNumbers()

        let candySize = CGSize(width: cell, height: cell)
        candyNodes = definition.cells.enumerated().map { x, column in
            column.dropFirst(state.gone[x]).enumerated().map { row, candy in
                let node = SKSpriteNode(imageNamed: FrogScene.textureName(candy))
                node.size = candySize
                node.position = cellPosition(x, row)
                node.zPosition = 1
                addChild(node)
                return node
            }
        }
        padNodes = (0..<state.padCount).map { index in
            let node = SKSpriteNode(imageNamed: "pad")
            node.size = CGSize(width: frogSize * 1.02, height: frogSize * 1.02)
            node.position = padPosition(index)
            node.alpha = FrogEngine.isUsable(definition, state, pad: index) ? 1 : 0.5
            node.zPosition = 2
            addChild(node)
            return node
        }
        for index in 0..<state.padCount where !state.pads[index].isEmpty {
            let pad = state.pads[index]
            let node = makeFrog(Frog(color: pad.color, belly: pad.belly))
            node.position = padPosition(index)
            frogOnPad[index] = node
        }
        lineNodes = definition.lines.enumerated().map { line, frogs in
            frogs.dropFirst(state.head[line]).map { makeFrog($0) }
        }
        for line in lineNodes.indices { arrange(line: line, animated: false) }
    }

    private func makeFrog(_ frog: Frog) -> FrogNode {
        let node = FrogNode(frog: frog, size: frogSize, fontName: numberFontName)
        node.number.text = "\(frog.belly)"
        node.zPosition = 10
        addChild(node)
        addChild(node.tongue)
        addChild(node.tip)
        return node
    }

    private static func textureName(_ candy: Candy) -> String {
        if candy == .gold { return "candy_gold" }
        if candy == .key { return "candy_key" }
        return "candy_" + (candy.color?.assetName ?? "white")
    }

    // MARK: Layout. The same proportions as Play.layout() in play.js, measured from the bottom.

    private func layoutNumbers() {
        let isTall = size.height > 560
        let lineHeight: CGFloat = isTall ? min(148, size.height * 0.21) : 100
        frogSize = isTall ? min(78, size.width * 0.192) : 66
        laneTop = lineHeight + 8
        padY = laneTop + (isTall ? 30 : 22)
        let bottom = padY + frogSize * 0.80 + (isTall ? 26 : 12)
        let top = size.height - (isTall ? 20 : 12)
        cell = min((size.width - 40) / CGFloat(definition.width),
                   (top - bottom) / CGFloat(max(8, definition.height)), 34)
        pictureLeft = (size.width - cell * CGFloat(definition.width)) / 2
        let spare = (top - bottom) - cell * CGFloat(definition.height)
        pictureBottom = bottom + max(0, spare) * 0.38
    }

    private func cellPosition(_ x: Int, _ row: Int) -> CGPoint {
        return CGPoint(x: pictureLeft + (CGFloat(x) + 0.5) * cell, y: pictureBottom + (CGFloat(row) + 0.5) * cell)
    }

    private func padPosition(_ index: Int) -> CGPoint {
        let gap = min(76, (size.width - 14) / CGFloat(state.padCount))
        return CGPoint(x: size.width / 2 + (CGFloat(index) - CGFloat(state.padCount - 1) / 2) * gap, y: padY)
    }

    private var laneWidth: CGFloat {
        return min(92, (size.width - 20) / CGFloat(max(1, definition.lines.count)))
    }

    private func laneX(_ line: Int) -> CGFloat {
        return size.width / 2 + (CGFloat(line) - CGFloat(definition.lines.count - 1) / 2) * laneWidth
    }

    private func arrange(line: Int, animated: Bool) {
        let steps: [CGFloat] = [0, 0.51, 0.90, 1.1]
        let scales: [CGFloat] = [0.93, 0.80, 0.69, 0.62]
        for (index, node) in lineNodes[line].enumerated() {
            let place = min(index, 3)
            let target = CGPoint(x: laneX(line), y: laneTop - frogSize * 0.90 - steps[place] * frogSize)
            node.zPosition = CGFloat(20 - place)
            node.isHidden = index >= 3
            if animated {
                let move = SKAction.group([SKAction.move(to: target, duration: 0.22),
                                           SKAction.scale(to: scales[place], duration: 0.22)])
                move.timingMode = .easeOut
                node.run(move, withKey: "line")
            } else {
                node.position = target
                node.setScale(scales[place])
            }
        }
    }

    // MARK: Input

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard !isOver, isReady, let touch = touches.first else { return }
        let point = touch.location(in: self)
        if isChoosingBigLick {
            isChoosingBigLick = false
            let gap = min(76, (size.width - 14) / CGFloat(state.padCount)) / 2
            if let index = (0..<state.padCount).first(where: { abs(padPosition($0).x - point.x) < gap }),
               point.y > laneTop, point.y < padY + frogSize * 1.1 {
                _ = useBigLick(pad: index)
            }
            return
        }
        guard point.y < laneTop + 10,
              let line = definition.lines.indices.first(where: { abs(laneX($0) - point.x) < laneWidth / 2 }) else { return }
        tapLine(line)
    }

    /// Never waits for an animation. A tap while all pads are full but somebody still eats is kept, at most 3 of them.
    func tapLine(_ line: Int) {
        let reason = FrogEngine.blocked(definition, state, line)
        if reason == .tooFewPads && !FrogEngine.isSettled(definition, state)
            && waitingTaps.count < 3 && !waitingTaps.contains(line) {
            waitingTaps.append(line)
            return
        }
        guard reason == .none, let hops = FrogEngine.tap(definition, &state, line: line) else {
            host?.sceneWasBlocked(reason)
            return
        }
        host?.sceneDidHop()
        for hop in hops {
            guard !lineNodes[hop.line].isEmpty else { continue }
            let node = lineNodes[hop.line].removeFirst()
            node.removeAllActions()
            node.isHidden = false
            node.zPosition = 30
            frogOnPad[hop.pad] = node
            let path = CGMutablePath()
            let end = padPosition(hop.pad)
            path.move(to: node.position)
            path.addQuadCurve(to: end, control: CGPoint(x: (node.position.x + end.x) / 2, y: end.y + frogSize * 0.85))
            let fly = SKAction.group([SKAction.follow(path, asOffset: false, orientToPath: false, duration: FrogTiming.hop),
                                      SKAction.scale(to: 1, duration: FrogTiming.hop)])
            fly.timingMode = .easeInEaseOut
            node.run(SKAction.sequence([fly, SKAction.run { [weak self] in self?.host?.sceneDidLand() }]))
            arrange(line: hop.line, animated: true)
        }
        nextTick = max(nextTick, clock + FrogTiming.hop + FrogTiming.hopSquash)
    }

    // MARK: Clock

    override func update(_ currentTime: TimeInterval) {
        let step = lastTime == 0 ? 0 : min(0.05, currentTime - lastTime)
        lastTime = currentTime
        clock += step
        guard isReady, !isOver, clock >= nextTick else { return }

        let result = FrogEngine.tick(definition, &state)
        if result.snailLeft { host?.sceneDidLoseSnail(); padNodes.last?.alpha = 1 }
        if result.licks.isEmpty {
            if let line = waitingTaps.first {
                waitingTaps.removeFirst()
                tapLine(line)
                return
            }
            finishIfOver()
            return
        }
        if clock - lastLickAt > FrogTiming.streakPause { streak = 0 }
        streak += 1
        let length = FrogTiming.tick(streak: streak, isTapWaiting: !waitingTaps.isEmpty)
        nextTick = clock + length
        for lick in result.licks { show(lick, tick: length) }
        host?.sceneDidProgress(Double(state.eaten) / Double(max(1, definition.total)))
        if let line = waitingTaps.first, FrogEngine.blocked(definition, state, line) == .none {
            waitingTaps.removeFirst()
            tapLine(line)
        }
    }

    private func finishIfOver() {
        switch FrogEngine.status(definition, state) {
        case .play:
            break
        case .win:
            isOver = true
            let gold = state.gold
            run(SKAction.sequence([SKAction.wait(forDuration: FrogTiming.winToPopup),
                                   SKAction.run { [weak self] in self?.host?.sceneDidWin(goldCandies: gold) }]))
        case .lose:
            isOver = true
            frogOnPad.values.forEach { $0.show("worry") }
            run(SKAction.sequence([SKAction.wait(forDuration: FrogTiming.loseToPopup),
                                   SKAction.run { [weak self] in self?.host?.sceneIsStuck() }]))
        }
    }

    // MARK: Showing a lick

    private func show(_ lick: Lick, tick: Double) {
        guard let candyNode = candyNodes[lick.column].first else { return }
        candyRun = clock - lastLickAt > 0.9 ? 1 : candyRun + 1
        lastLickAt = clock
        host?.sceneDidLick(lick.kind, run: candyRun)

        if lick.pad >= 0, let frog = frogOnPad[lick.pad] {
            frog.show("open")
            stretchTongue(of: frog, to: candyNode.position, duration: tick)
            if lick.kind == .eat || lick.kind == .ice {
                frog.number.text = lick.left > 0 ? "\(lick.left)" : ""
                if lick.left == 0 {
                    frogOnPad[lick.pad] = nil
                    leave(frog)
                }
            }
        }
        if lick.kind == .ice { return }   // M3: change the ice picture from whole to cracked

        candyNodes[lick.column].removeFirst()
        candyNode.zPosition = 7
        candyNode.run(SKAction.sequence([SKAction.wait(forDuration: tick * FrogTiming.tongueReach),
                                         SKAction.scale(to: 0.1, duration: FrogTiming.candyRide),
                                         SKAction.removeFromParent()]))
        let fall = max(0.09, (2 / FrogTiming.fallGravity).squareRoot())
        for (row, node) in candyNodes[lick.column].enumerated() {
            let drop = SKAction.move(to: cellPosition(lick.column, row), duration: fall)
            drop.timingMode = .easeIn
            node.run(SKAction.sequence([SKAction.wait(forDuration: tick * FrogTiming.tongueReach), drop]), withKey: "fall")
        }
    }

    private func stretchTongue(of frog: FrogNode, to target: CGPoint, duration: Double) {
        let from = frog.mouth
        let reach = SKAction.customAction(withDuration: duration * FrogTiming.tongueReach) { [weak frog] _, elapsed in
            guard let frog = frog else { return }
            let part = min(1, elapsed / CGFloat(max(0.001, duration * FrogTiming.tongueReach)))
            let eased = 1 - pow(1 - part, 3)
            let end = CGPoint(x: from.x + (target.x - from.x) * eased, y: from.y + (target.y - from.y) * eased)
            let path = CGMutablePath()
            path.move(to: from)
            path.addQuadCurve(to: end, control: CGPoint(x: from.x + (end.x - from.x) * 0.2, y: (from.y + end.y) / 2))
            frog.tongue.path = path
            frog.tip.position = end
            frog.tip.isHidden = false
        }
        let home = SKAction.sequence([SKAction.wait(forDuration: FrogTiming.tongueRetract), SKAction.run { [weak frog] in
            frog?.tongue.path = nil
            frog?.tip.isHidden = true
            frog?.show("idle")
        }])
        frog.run(SKAction.sequence([reach, home]), withKey: "tongue")
    }

    private func leave(_ frog: FrogNode) {
        host?.sceneDidFillFrog()
        let side: CGFloat = frog.position.x < size.width / 2 ? -1 : 1
        let path = CGMutablePath()
        let start = frog.position
        path.move(to: start)
        path.addQuadCurve(to: CGPoint(x: start.x + side * frogSize * 0.75, y: start.y - frogSize * 0.28),
                          control: CGPoint(x: start.x + side * frogSize * 0.40, y: start.y + frogSize * 0.9))
        frog.run(SKAction.sequence([
            SKAction.wait(forDuration: FrogTiming.burpPause),
            SKAction.run { [weak frog] in
                frog?.show("happy")
                frog?.tongue.removeFromParent()
                frog?.tip.removeFromParent()
            },
            SKAction.group([SKAction.follow(path, asOffset: false, orientToPath: false, duration: FrogTiming.leaveHop),
                            SKAction.rotate(byAngle: -side * 1.5, duration: FrogTiming.leaveHop),
                            SKAction.fadeOut(withDuration: FrogTiming.leaveHop)]),
            SKAction.removeFromParent()
        ]))
    }

    // MARK: Boosters and rescue. Each returns false when it did nothing, so that no booster is used up.

    /// The line that the solver would tap now, or nil. Heavy: takes up to half a second on an old phone.
    func findHint() async -> Int? {
        let d = definition
        let s = state
        return await Task.detached(priority: .userInitiated) {
            FrogEngine.solve(d, s, maxNodes: 12_000)?.first
        }.value
    }

    func useExtraPad() -> Bool {
        guard let next = FrogEngine.addPad(definition, state) else { return false }
        state = next
        isOver = false
        rebuild()
        return true
    }

    func useShuffle(seed: UInt32) -> Bool {
        guard !isOver, FrogEngine.isSettled(definition, state),
              let shuffled = FrogEngine.shuffle(definition, state, seed: seed) else { return false }
        definition = shuffled.0
        state = shuffled.1
        rebuild()
        return true
    }

    func useBigLick(pad: Int) -> Bool {
        guard FrogEngine.isSettled(definition, state),
              let result = FrogEngine.bigLick(definition, state, pad: pad) else { return false }
        definition = result.definition
        state = result.state
        isOver = false
        rebuild()   // M3: show `result.steps` one after another, 34 to 90 ms each, 900 ms in total
        return true
    }

    /// The rescue offer: one more pad, then a free Big Lick for the frog with the biggest belly left.
    func rescue() {
        _ = useExtraPad()
        let waiting = (0..<state.padCount).filter { !state.pads[$0].isEmpty }
        if let biggest = waiting.max(by: { state.pads[$0].belly < state.pads[$1].belly }) {
            _ = useBigLick(pad: biggest)
        }
    }
}
