import SwiftUI
import AppKit
import ImageIO

private final class SiMoliangBundleFinder {}

/// 加载并缓存「祀」与「小墨魉」透明底高清 Q 版贴纸素材（同时兼容 SwiftPM 与 Xcode App Bundle）
enum SiMoliangSpriteAssets {
    private static let lock = NSLock()
    private static var cache: [String: NSImage] = [:]

    private static var resourceBundle: Bundle {
        #if SWIFT_PACKAGE
        return Bundle.module
        #else
        return Bundle(for: SiMoliangBundleFinder.self)
        #endif
    }

    static var bodyImage: NSImage? {
        loadNSImage(named: "si_body")
    }

    static var moliangImage: NSImage? {
        loadNSImage(named: "si_moliang")
    }

    private static func loadNSImage(named name: String) -> NSImage? {
        lock.lock()
        if let cached = cache[name] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        let bundle = resourceBundle
        let candidateURL =
            bundle.url(forResource: name, withExtension: "png")
            ?? bundle.url(forResource: name, withExtension: "png", subdirectory: "PetSprites")

        let loadedImage: NSImage?
        if let url = candidateURL {
            if let source = CGImageSourceCreateWithURL(url as CFURL, nil),
               let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) {
                loadedImage = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
            } else {
                loadedImage = NSImage(contentsOf: url)
            }
        } else {
            loadedImage = bundle.image(forResource: NSImage.Name(name))
                ?? NSImage(named: NSImage.Name(name))
        }

        if let image = loadedImage {
            lock.lock()
            cache[name] = image
            lock.unlock()
        }
        return loadedImage
    }
}

/// 明日方舟：终末地「祀 (Si / 小葱)」与随行「小墨魉」高清 Q 版双图层动态画布
public struct SiMoliangCanvasView: View {
    public let pose: ClawdPose
    public let height: CGFloat
    public var isWalking: Bool = false
    public let now: TimeInterval
    public let eyeOffset: CGPoint

    private let followMouse: Bool = true

    // 36x36 正方形逻辑画布：左侧为高清 Q 版祀，右侧肩旁为独立悬浮跟随的小墨魉
    public static let viewBoxW: CGFloat = 36
    public static let viewBoxH: CGFloat = 36

    public init(pose: ClawdPose, height: CGFloat, isWalking: Bool = false, now: TimeInterval, eyeOffset: CGPoint = .zero) {
        self.pose = pose
        self.height = height
        self.isWalking = isWalking
        self.now = now
        self.eyeOffset = eyeOffset
    }

    public var body: some View {
        Canvas(rendersAsynchronously: false) { ctx, size in
            renderScene(ctx: ctx, size: size)
        }
        .frame(width: height * Self.viewBoxW / Self.viewBoxH, height: height)
    }

    private func renderScene(ctx: GraphicsContext, size: CGSize) {
        let u = min(size.width / Self.viewBoxW, size.height / Self.viewBoxH)
        let isTiny = size.height <= 22

        // --- Animation Parameters ---
        let breathePeriod: TimeInterval = (pose == .sleeping) ? 4.2 : 3.0
        let breatheT = sin(now * 2 * .pi / breathePeriod)
        let sx = 1.0 + CGFloat(breatheT) * 0.014
        let sy = 1.0 - CGFloat(breatheT) * 0.018

        let walkPhase = isWalking ? now.truncatingRemainder(dividingBy: 0.78) / 0.78 : 0
        let walkSin = isWalking ? CGFloat(sin(walkPhase * 2 * .pi)) : 0

        let isExcited = (pose == .armsUp || pose == .wave || pose == .grooving)
        let excitedBounce: CGFloat = isExcited ? -abs(CGFloat(sin(now * 5.8))) * 1.45 : 0
        let walkBounce: CGFloat = isWalking ? -abs(walkSin) * 1.35 : 0
        let idleFloat: CGFloat = (pose == .sleeping) ? 0.6 : CGFloat(sin(now * 2.0)) * 0.25

        var lookX: CGFloat = 0
        var lookY: CGFloat = 0
        if pose == .lookLeft {
            lookX = -1.0
        } else if pose == .lookRight {
            lookX = 1.0
        } else if (pose == .rest || pose == .wave || pose == .peeking) && followMouse {
            lookX = max(-1, min(1, eyeOffset.x))
            lookY = max(-1, min(1, eyeOffset.y))
        }

        let swayX: CGFloat = isWalking
            ? walkSin * 0.55
            : (pose == .grooving ? CGFloat(sin(now * 5.0)) * 0.7 : lookX * 0.35)

        let bodyTiltDeg: Double = {
            if pose == .sleeping { return -4.0 + sin(now * 1.5) * 1.0 }
            if isExcited { return sin(now * 5.8) * 5.2 }
            if isWalking { return Double(walkSin) * 4.6 }
            return Double(lookX) * 2.2
        }()

        // 小墨魉独立跟随物理参数（相位延迟漂浮 + 行走拖尾滞后）
        let moliangHoverY: CGFloat = (pose == .sleeping)
            ? 2.2 + CGFloat(sin(now * 1.6 - 0.6)) * 0.4
            : CGFloat(sin(now * 2.8 - 0.85)) * (isExcited ? 1.7 : 1.15) - (isExcited ? 1.4 : 0)
        let moliangLagX: CGFloat = isWalking
            ? -walkSin * 0.95 + 0.35
            : CGFloat(cos(now * 1.7 - 0.5)) * 0.45 + lookX * 0.3
        let moliangTiltDeg: Double = (pose == .sleeping)
            ? -6.0
            : cos(now * 2.8 - 0.85) * (isExcited ? 10.0 : 6.0) + (isWalking ? Double(-walkSin) * 7.0 : 0)

        var baseCtx = ctx
        let offsetX = (size.width - Self.viewBoxW * u) / 2
        let offsetY = (size.height - Self.viewBoxH * u) / 2
        baseCtx.translateBy(x: offsetX, y: offsetY)
        baseCtx.scaleBy(x: u, y: u)

        // --- 1. Soft Ground Shadows (桌面与设置预览显示，18pt 菜单栏保持极致干净) ---
        if !isTiny {
            let shadowColor = Color(red: 16/255, green: 28/255, blue: 42/255)
            let siShadowW: CGFloat = max(11.0, 15.0 - abs(walkBounce + excitedBounce) * 1.2)
            baseCtx.fill(
                Path(ellipseIn: CGRect(x: 14.5 - siShadowW / 2 + swayX * 0.5, y: 33.8, width: siShadowW, height: 1.9)),
                with: .color(shadowColor.opacity(0.16))
            )

            let moShadowW: CGFloat = max(3.6, 5.6 - (1.8 - moliangHoverY) * 0.35)
            baseCtx.fill(
                Path(ellipseIn: CGRect(x: 29.8 + moliangLagX - moShadowW / 2, y: 33.9, width: moShadowW, height: 1.3)),
                with: .color(shadowColor.opacity(0.12))
            )
        }

        // --- 2. Subtle Ambient Ink-Wash Motes (非菜单栏尺寸且活跃/挥手时漂浮青金流光) ---
        if !isTiny && (isExcited || isWalking) {
            drawAmbientMotes(ctx: baseCtx, isExcited: isExcited)
        }

        // --- 3. 祀 (Si) Chibi Sprite Layer ---
        let bodyRect = CGRect(x: 2.0, y: 1.5, width: 24.4, height: 33.6)
        let bodyPivot = CGPoint(x: bodyRect.midX, y: bodyRect.maxY - 1.5)

        if let bodyImg = SiMoliangSpriteAssets.bodyImage {
            var siCtx = baseCtx
            siCtx.translateBy(x: bodyPivot.x + swayX, y: bodyPivot.y + walkBounce + excitedBounce + idleFloat + lookY * 0.2)
            siCtx.rotate(by: .degrees(bodyTiltDeg))
            siCtx.scaleBy(x: sx, y: sy)
            siCtx.translateBy(x: -bodyPivot.x, y: -bodyPivot.y)

            let resolved = siCtx.resolve(Image(nsImage: bodyImg))
            siCtx.draw(resolved, in: bodyRect)
        }

        // --- 4. 小墨魉 (Xiao Moliang) Independent Floating Companion Layer ---
        let moW: CGFloat = isTiny ? 8.6 : 8.2
        let moH: CGFloat = moW * (105.0 / 94.0)
        let moCenter = CGPoint(
            x: 29.9 + moliangLagX,
            y: 21.8 + moliangHoverY + lookY * 0.25
        )
        let moRect = CGRect(
            x: moCenter.x - moW / 2,
            y: moCenter.y - moH / 2,
            width: moW,
            height: moH
        )

        if let moImg = SiMoliangSpriteAssets.moliangImage {
            let moSquish = CGFloat(sin(now * 2.8 - 0.85)) * 0.035
            var moCtx = baseCtx
            moCtx.translateBy(x: moCenter.x, y: moCenter.y)
            moCtx.rotate(by: .degrees(moliangTiltDeg))
            moCtx.scaleBy(x: 1.0 + moSquish, y: 1.0 - moSquish)
            moCtx.translateBy(x: -moCenter.x, y: -moCenter.y)

            let resolved = moCtx.resolve(Image(nsImage: moImg))
            moCtx.draw(resolved, in: moRect)
        }

        // --- 5. Sleepy Floating Zzz Indicator ---
        if pose == .sleeping && !isTiny {
            drawSleepZzz(ctx: baseCtx)
        }
    }

    private func drawAmbientMotes(ctx: GraphicsContext, isExcited: Bool) {
        let jade = Color(red: 104/255, green: 244/255, blue: 218/255)
        let gold = Color(red: 252/255, green: 212/255, blue: 86/255)
        let count = isExcited ? 4 : 2

        for i in 0..<count {
            let phase = now * 1.8 + Double(i) * 1.65
            let x = 25.0 + CGFloat(sin(phase * 1.15)) * 4.2 + CGFloat(i % 2) * 2.4
            let y = 9.5 + CGFloat(cos(phase * 0.9)) * 4.5 + CGFloat(i) * 2.2
            let alpha = 0.35 + 0.55 * abs(sin(phase))
            let r: CGFloat = (i % 2 == 0) ? 0.65 : 0.5
            ctx.fill(
                Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                with: .color((i % 2 == 0 ? jade : gold).opacity(alpha))
            )
        }
    }

    private func drawSleepZzz(ctx: GraphicsContext) {
        let zColor = Color(red: 120/255, green: 224/255, blue: 212/255)
        for i in 0..<2 {
            let t = (now * 0.45 + Double(i) * 0.5).truncatingRemainder(dividingBy: 1.0)
            let x = 24.5 + CGFloat(t) * 4.2 + CGFloat(i) * 1.2
            let y = 9.0 - CGFloat(t) * 5.8
            let alpha = sin(t * .pi)
            let text = Text("z").font(.system(size: 3.4 + CGFloat(i) * 1.1, weight: .bold, design: .rounded)).foregroundColor(zColor.opacity(alpha))
            ctx.draw(text, at: CGPoint(x: x, y: y))
        }
    }
}

/// 桌面宠与设置页预览包装视图（TimelineView 驱动 30fps 动画时钟）
public struct SiMoliangView: View, PetSpriteView {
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
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
            SiMoliangCanvasView(
                pose: pose,
                height: height,
                isWalking: isWalking,
                now: timeline.date.timeIntervalSinceReferenceDate,
                eyeOffset: eyeOffset
            )
        }
    }
}
