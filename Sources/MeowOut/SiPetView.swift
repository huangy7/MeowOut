import SwiftUI

// MARK: - 祀 · 点阵数据
//
// 「祀」的像素形象按 32×32 点阵逐格绘制，每行长度一致、以 `.` 表示透明。
// 造型要点：薄荷绿长发 + 深色枝状头饰、浅蓝眼睛、白色纱裙配青绿镶边、
// 黑色长手套、青绿渐变及膝袜与黑靴，身后一条青绿飘带。
// 坐骑「墨魉」是黑色虎鲸：圆润身体、米白腹部、青绿荧光点，靠悬浮移动（没有腿）。
//
// 菜单栏另用一套 16×16 大头版（SiSprite.icon）：头身比夸张、身体极度简化，
// 因为菜单栏高度只有 18pt，完整点阵会糊成一团。

private enum SiSprite {
    static let rest = """
................................
................................
................................
................................
............kk......kk..........
...........kk...h...kk..........
.............hhhhhhh............
............hhhhhhhhh...........
............hhhhhhhhh...........
...........hhhssssshhh..........
...........hhhsessehhh..........
..........HhhhsessehhhH.........
..........HHhhssssshhHH.........
..........HHhdddddddhHH.........
..........Hs.Ddddddd.sH.........
..........HsDddddddddsH.........
..........HkDddddddddkHGg.......
..........HkdddddddddkHgg.......
..........HkdddddddddkH..gG.....
..........DddDDDDDDDddd..gg.....
..........ddddddddddddd....g....
...w.......ggdssgssdgg.....gG...
....w.......wwggwggww.......g...
...www..wwwwwwggwggwwwwww....g..
.....wwwwwwwwwKKwKKwwwwwww...g..
...wwwwwwwwwwwKKwKKwwwwbwww.....
.....wwwwwwwwwwwwwwwwwwwwwww....
......wwwwwwwwwwwwwwwwwwwwww....
.......wwwwbbbbbbbbbbbwwww.w....
........wwwGGGbbbbbGGwwww.......
......zzzzzzwwwwwwwwwzzzzzz.....
.......zzzzzzzzzzzzzzzzzzz......
"""

    static let icon = """
................
................
...kk.hhhhhkk...
...k.hhhhhhhk...
....hhhhhhhhh...
....hhhhhhhhh...
...hhsssssshhh..
...hssessesshh..
....ssessessh...
....ssssssssh...
....hssssssh....
....h.hhhhhh....
......dddd......
......dddd..Gg..
......dddd...g..
......gggg......
"""
}

private enum SiPalette {
    static let map: [Character: Color] = [
        "h": Color(red: 163.0/255, green: 206.0/255, blue: 150.0/255), // 头发
        "H": Color(red: 128.0/255, green: 172.0/255, blue: 118.0/255), // 头发阴影
        "s": Color(red: 246.0/255, green: 228.0/255, blue: 214.0/255), // 皮肤
        "d": Color(red: 247.0/255, green: 249.0/255, blue: 246.0/255), // 裙纱
        "D": Color(red: 212.0/255, green: 223.0/255, blue: 218.0/255), // 裙纱阴影
        "g": Color(red:  94.0/255, green: 172.0/255, blue: 154.0/255), // 青绿镶边
        "G": Color(red: 132.0/255, green: 233.0/255, blue: 208.0/255), // 荧光青
        "k": Color(red:  34.0/255, green:  36.0/255, blue:  40.0/255), // 黑（手套/头饰）
        "K": Color(red:  78.0/255, green:  82.0/255, blue:  90.0/255), // 靴子
        "w": Color(red:  38.0/255, green:  40.0/255, blue:  46.0/255), // 墨魉身体
        "b": Color(red: 234.0/255, green: 230.0/255, blue: 216.0/255), // 墨魉腹部
        "e": Color(red:  58.0/255, green:  84.0/255, blue: 104.0/255), // 眼睛
        "z": Color.black.opacity(0.15),                                // 地面阴影
    ]
}

/// 点阵容器：把多行字符串切成二维字符表。
private struct SiPixelMatrix {
    let rows: [[Character]]
    let width: Int
    let height: Int

    init(_ text: String) {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map { Array($0) }
        rows = lines
        height = lines.count
        width = lines.map(\.count).max() ?? 0
    }
}

// MARK: - 屏幕上的祀（完整点阵）

public struct SiCanvasView: View {
    public let pose: ClawdPose
    public let height: CGFloat
    public var isWalking: Bool = false
    public let now: TimeInterval
    public let eyeOffset: CGPoint

    private static let matrix = SiPixelMatrix(SiSprite.rest)

    public init(pose: ClawdPose, height: CGFloat, isWalking: Bool = false, now: TimeInterval, eyeOffset: CGPoint = .zero) {
        self.pose = pose
        self.height = height
        self.isWalking = isWalking
        self.now = now
        self.eyeOffset = eyeOffset
    }

    public var body: some View {
        Canvas(rendersAsynchronously: false) { context, size in
            let m = Self.matrix
            let unit = min(size.width / CGFloat(m.width), size.height / CGFloat(m.height))
            let originX = (size.width - CGFloat(m.width) * unit) / 2
            let originY = (size.height - CGFloat(m.height) * unit) / 2

            // 墨魉没有腿，靠整体上下浮动表现"在游"，走动时幅度更大
            let period: Double = isWalking ? 0.85 : 2.8
            let amplitude: CGFloat = isWalking ? 1.1 : 0.2
            let bob = CGFloat(sin(now * 2 * .pi / period)) * amplitude

            let mirrored = (pose == .lookLeft)

            var ctx = context
            ctx.translateBy(x: originX, y: originY + bob)

            // 眼睛单独处理：跳过基础绘制，稍后按鼠标位置偏移重绘
            var eyeCells: [(Int, Int)] = []
            for (y, row) in m.rows.enumerated() {
                for (x, ch) in row.enumerated() {
                    if ch == "e" {
                        eyeCells.append((x, y))
                        continue
                    }
                    guard ch != ".", let color = SiPalette.map[ch] else { continue }
                    let px = mirrored ? (m.width - 1 - x) : x
                    let rect = CGRect(x: CGFloat(px) * unit, y: CGFloat(y) * unit, width: unit, height: unit)
                    ctx.fill(Path(rect), with: .color(color))
                }
            }

            guard let eyeColor = SiPalette.map["e"] else { return }
            var dx = Int(eyeOffset.x.rounded())
            var dy = Int(eyeOffset.y.rounded())
            dx = max(-1, min(1, dx))
            dy = max(-1, min(1, dy))
            if mirrored { dx = -dx }
            for (x, y) in eyeCells {
                let px = mirrored ? (m.width - 1 - x) : x
                let rect = CGRect(x: CGFloat(px + dx) * unit, y: CGFloat(y + dy) * unit, width: unit, height: unit)
                ctx.fill(Path(rect), with: .color(eyeColor))
            }
        }
        .frame(width: height * CGFloat(Self.matrix.width) / CGFloat(Self.matrix.height), height: height)
    }
}

// MARK: - 菜单栏图标（16×16 大头版）

public struct SiIconView: View {
    public let height: CGFloat
    public var isWalking: Bool = false
    public let now: TimeInterval

    private static let matrix = SiPixelMatrix(SiSprite.icon)

    public init(height: CGFloat, isWalking: Bool = false, now: TimeInterval = 0) {
        self.height = height
        self.isWalking = isWalking
        self.now = now
    }

    public var body: some View {
        Canvas(rendersAsynchronously: false) { context, size in
            let m = Self.matrix
            let unit = min(size.width / CGFloat(m.width), size.height / CGFloat(m.height))
            let originX = (size.width - CGFloat(m.width) * unit) / 2
            let originY = (size.height - CGFloat(m.height) * unit) / 2

            // 菜单栏只能用很轻的上下浮动，否则图标会显得在跳
            let bob = CGFloat(sin(now * 2 * .pi / 0.9)) * (isWalking ? 0.5 : 0.1)

            var ctx = context
            ctx.translateBy(x: originX, y: originY + bob)

            for (y, row) in m.rows.enumerated() {
                for (x, ch) in row.enumerated() {
                    guard ch != ".", let color = SiPalette.map[ch] else { continue }
                    let rect = CGRect(x: CGFloat(x) * unit, y: CGFloat(y) * unit, width: unit, height: unit)
                    ctx.fill(Path(rect), with: .color(color))
                }
            }
        }
        .frame(width: height * CGFloat(Self.matrix.width) / CGFloat(Self.matrix.height), height: height)
    }
}

// MARK: - 包装视图（与其它宠物一致：由 TimelineView 驱动动画时钟）

public struct SiView: View, PetSpriteView {
    public let pose: ClawdPose
    public let height: CGFloat
    public var isWalking: Bool = false
    public var eyeOffset: CGPoint = .zero

    public init(pose: ClawdPose, height: CGFloat, isWalking: Bool = false) {
        self.pose = pose
        self.height = height
        self.isWalking = isWalking
        self.eyeOffset = .zero
    }

    public init(pose: ClawdPose, height: CGFloat, isWalking: Bool, eyeOffset: CGPoint) {
        self.pose = pose
        self.height = height
        self.isWalking = isWalking
        self.eyeOffset = eyeOffset
    }

    public var body: some View {
        TimelineView(.animation(minimumInterval: 1.0/30.0)) { timeline in
            SiCanvasView(pose: pose, height: height, isWalking: isWalking, now: timeline.date.timeIntervalSinceReferenceDate, eyeOffset: eyeOffset)
        }
    }
}
