import CoreGraphics

/// `Play.layout()` of play.js for the part of the screen that SpriteKit draws: from under the HUD down to the top of
/// the booster bar. All values are measured from the TOP LEFT of the scene (y grows downwards, as in the prototype).
/// FrogScene turns them into SpriteKit points with `y = height - value`.
struct PlayLayout {
    var width: CGFloat = 390
    var height: CGFloat = 600
    /// The prototype switches at a screen height of 760 pt.
    var isTall = true
    var frog: CGFloat = 74
    var cell: CGFloat = 20
    var pictureLeft: CGFloat = 0
    /// Bottom edge of the picture.
    var baseY: CGFloat = 0
    var topY: CGFloat = 0
    var padY: CGFloat = 0
    var laneTop: CGFloat = 0
    var laneHeight: CGFloat = 148
    var laneWidth: CGFloat = 92
    var laneX: [CGFloat] = []
    var padGap: CGFloat = 76
    var padX: [CGFloat] = Array(repeating: 0, count: FrogEngine.maxPads)
    var padYs: [CGFloat] = Array(repeating: 0, count: FrogEngine.maxPads)

    /// The booster bar starts right under the scene.
    var boostY: CGFloat { return height }

    init() {}

    init(width: CGFloat, height: CGFloat, screenHeight: CGFloat, columns: Int, rows: Int, lines: Int, pads: Int) {
        self.width = width
        self.height = height
        isTall = screenHeight >= 760
        laneHeight = isTall ? min(148, screenHeight * 0.165) : 100
        laneTop = height - laneHeight - (isTall ? 8 : 2)
        frog = isTall ? min(78, width * 0.192) : 66
        padY = laneTop - (isTall ? 38 : 26)
        let top: CGFloat = isTall ? 26 : 16
        let bottom = padY - frog * 0.80 - (isTall ? 26 : 12)
        let boxWidth = width - 40
        let boxHeight = max(40, bottom - top)
        cell = max(4, min(boxWidth / CGFloat(max(1, columns)), boxHeight / CGFloat(max(rows, 8)), 34))
        pictureLeft = (width - cell * CGFloat(columns)) / 2
        baseY = top + boxHeight
        let pictureHeight = cell * CGFloat(rows)
        if boxHeight - pictureHeight > 50 { baseY -= (boxHeight - pictureHeight) * 0.38 }
        topY = baseY - pictureHeight
        let count = max(1, lines)
        laneWidth = min(92, (width - 20) / CGFloat(count))
        laneX = (0..<count).map { width / 2 + (CGFloat($0) - CGFloat(count - 1) / 2) * laneWidth }
        placePads(pads)
    }

    mutating func placePads(_ count: Int) {
        let n = max(1, count)
        padGap = min(76, (width - 14) / CGFloat(n))
        for i in 0..<FrogEngine.maxPads {
            let offset = CGFloat(i) - CGFloat(n - 1) / 2
            padX[i] = width / 2 + offset * padGap
            padYs[i] = padY + (abs(offset).truncatingRemainder(dividingBy: 2) < 0.6 ? 0 : 5)
        }
    }

    /// Place `index` (0 = front) in the visible part of a line: position, scale and alpha.
    func slot(_ line: Int, _ index: Int) -> (x: CGFloat, y: CGFloat, s: CGFloat, a: CGFloat) {
        let tall = laneHeight > 110
        let steps: [CGFloat] = tall ? [0, 0.51, 0.90, 1.1] : [0, 0.52, 0.90, 1.1]
        let scales: [CGFloat] = [0.93, 0.80, 0.69, 0.62]
        let k = min(index, 3)
        let x = laneX.indices.contains(line) ? laneX[line] : width / 2
        return (x, laneTop + frog * 0.90 + steps[k] * frog * (tall ? 1.0 : 0.74), scales[k], index < 3 ? 1 : 0)
    }

    func cellXY(_ column: Int, _ row: CGFloat) -> CGPoint {
        return CGPoint(x: pictureLeft + (CGFloat(column) + 0.5) * cell, y: baseY - (row + 0.5) * cell)
    }

    /// The drawn lane (and the whole tap target).
    func laneRect(_ line: Int) -> CGRect {
        let w = laneWidth - 8
        let x = (laneX.indices.contains(line) ? laneX[line] : width / 2) - w / 2
        let y = laneTop - 2
        return CGRect(x: x, y: y, width: w, height: max(10, boostY - y - 5))
    }

    /// Tap target of a line: the full lane column from just above the lane to the booster bar.
    func laneHit(_ line: Int) -> CGRect {
        let x = (laneX.indices.contains(line) ? laneX[line] : width / 2) - laneWidth / 2
        return CGRect(x: x, y: laneTop - 10, width: laneWidth, height: boostY - (laneTop - 10))
    }

    func padRect(_ index: Int) -> CGRect {
        return CGRect(x: padX[index] - padGap / 2, y: padY - frog * 1.1, width: padGap, height: frog * 1.1 + 24)
    }
}
