// One small window, the size and kind of the buddy's, showing the same robot in one of four ways. Built twice by run.sh:
// with -D LIVE it can draw the 3D model with SceneKit, without it the program never loads SceneKit.
//   bench CASE STATE SECONDS DIR   CASE: empty, flat (today's 2D code), cat, cat3d and archi (the app's own), frames and shared (3D drawn earlier, played as
//                                  pictures kept in two ways), live (3D)
//                                  STATE: still, breathing (only the Core Animation breath of today), moving (30 fps on top)
//   bench bake DIR                 (LIVE) draws the 3D loop into DIR/frame-NN.png
//   bench compare DIR              (LIVE) both robots side by side, DIR/compare.png
import AppKit

/// Only the name that BuddyKnacks.swift mentions; the real one pulls in the whole chat.
enum BuddyEnergy: String { case quiet, balanced, lively }
/// The window of Archi's lightning, which never strikes here.
final class BuddyPanel: NSPanel {}

/// The same two seconds for every case: the right arm waves, the body sways, one blink.
struct Pose: Equatable {
    static let fps = 30, count = 60
    var wave = 0.0, sway = 0.0, blink = 0.0   // wave and sway -1...1; blink 0 or 1
    var up = false
    static let rest = Pose()
    static func at(_ i: Int) -> Pose {
        let t = Double(i % count) / Double(fps)
        return Pose(wave: sin(2 * .pi * 2 * t), sway: sin(.pi * t), blink: (30..<35).contains(i % count) ? 1 : 0, up: true)
    }
}

/// The breath of BuddyArt.Layers, for the cases that do not draw with it.
func startBreath(_ l: CALayer, feet: CGFloat) {
    let a = CAKeyframeAnimation(keyPath: "transform")
    a.values = IdleBounce.keys.map { k in
        var m = CATransform3DMakeTranslation(0, feet + k.up, 0)
        m = CATransform3DScale(m, 1 - k.squash * 0.5, 1 + k.squash, 1)
        return NSValue(caTransform3D: CATransform3DTranslate(m, 0, -feet, 0))
    }
    a.keyTimes = IdleBounce.keys.map { NSNumber(value: $0.t / IdleBounce.period) }
    a.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: IdleBounce.keys.count - 1)
    a.duration = IdleBounce.period; a.repeatCount = .infinity
    a.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
    l.add(a, forKey: "bounce")
}

protocol Actor: AnyObject {
    var view: NSView { get }
    func show(_ p: Pose, _ i: Int)
    func breathe()
    var drawn: Int { get }
}

final class Empty: Actor {
    let view = NSView(); var drawn = 0
    func show(_ p: Pose, _ i: Int) {}
    func breathe() {}
}

/// Today's code, untouched: BuddyArt.Layers with the default character.
final class Flat: Actor {
    let view = NSView(), art: BuddyArt.Layers; var drawn = 0
    init(scale: CGFloat, _ who: BuddyCharacter = .screen) { art = BuddyArt.Layers(BuddyLook(character: who)); view.wantsLayer = true; view.layer!.addSublayer(art.root); art.rescale(scale) }
    static func params(_ p: Pose) -> (FaceParams, [CGVector]) {
        var f = FaceParams.of(.bored)
        if p.up { f.arms = 0.45 + 0.05 * p.wave; f.flail = f.arms }   // the right arm up, the left one down
        let g = CGVector(dx: 6 * p.sway, dy: 0)
        return (f, [g, g])
    }
    func show(_ p: Pose, _ i: Int) { let (f, g) = Self.params(p); art.show(.bored, f, gaze: g, blink: p.blink); drawn += 1 }
    func breathe() { art.stir(true) }
}

/// Pictures of the 3D robot, all decoded at the start and shown one after the other.
/// `shared`: kept in IOSurfaces, which WindowServer reads in place; as CGImages, Core Animation makes a second copy of each.
final class Frames: Actor {
    let view = NSView(), stage = CALayer(); var drawn = 0
    private var pictures: [Any] = []
    init(dir: String, shared: Bool) {
        view.wantsLayer = true; stage.frame = CGRect(origin: .zero, size: BuddyArt.size); view.layer!.addSublayer(stage)
        pictures = (0...Pose.count).map { i in   // the last one is the robot at rest
            let u = URL(fileURLWithPath: String(format: "%@/frame-%02d.png", dir, i)) as CFURL
            let png = CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(u, nil)!, 0, nil)!, w = png.width, h = png.height
            let surface = shared ? IOSurface(properties: [.width: w, .height: h, .bytesPerElement: 4, .pixelFormat: kCVPixelFormatType_32BGRA]) : nil
            surface?.lock(options: [], seed: nil)
            // Decoded into the screen's own layout, as BuddyArt.picture does.
            let c = CGContext(data: surface?.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: surface?.bytesPerRow ?? 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                              bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
            c.clear(CGRect(x: 0, y: 0, width: w, height: h)); c.draw(png, in: CGRect(x: 0, y: 0, width: w, height: h))
            surface?.unlock(options: [], seed: nil)
            return surface ?? c.makeImage()!
        }
    }
    func show(_ p: Pose, _ i: Int) {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        stage.contents = pictures[p.up ? i % Pose.count : Pose.count]
        CATransaction.commit(); drawn += 1
    }
    func breathe() { startBreath(stage, feet: 14 - BuddyArt.size.height / 2) }
}

// MARK: The program

let args = CommandLine.arguments
#if LIVE
if args.count == 3, args[1] == "bake" { bake(into: args[2]); exit(0) }
if args.count == 3, args[1] == "compare" { compare(in: args[2]); exit(0) }
#endif
guard args.count == 5, let seconds = Double(args[3]) else { print("usage: bench CASE STATE SECONDS DIR"); exit(2) }
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let screen = NSScreen.main!
// The settings of BuddyPanel (BuddyWindow.swift).
let panel = NSPanel(contentRect: CGRect(origin: .zero, size: BuddyArt.size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
panel.level = .floating; panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
panel.backgroundColor = .clear; panel.isOpaque = false; panel.hasShadow = false; panel.ignoresMouseEvents = true
panel.setFrameOrigin(CGPoint(x: screen.visibleFrame.minX + 40, y: screen.visibleFrame.minY + 40))

let actor: Actor
switch args[1] {
case "empty": actor = Empty()
case "flat": actor = Flat(scale: screen.backingScaleFactor)
case "cat": actor = Flat(scale: screen.backingScaleFactor, .cat)
case "cat3d": actor = Flat(scale: screen.backingScaleFactor, .cat3d)
case "archi": actor = Flat(scale: screen.backingScaleFactor, .archi)
case "frames": actor = Frames(dir: args[4], shared: false)
case "shared": actor = Frames(dir: args[4], shared: true)
#if LIVE
case "live": actor = Live(dir: args[4], scale: screen.backingScaleFactor)
#endif
default: print("unknown case"); exit(2)
}
let holder = NSView(frame: CGRect(origin: .zero, size: BuddyArt.size)); holder.wantsLayer = true
actor.view.frame = holder.bounds; holder.addSubview(actor.view); panel.contentView = holder
actor.show(.rest, 0)
panel.orderFrontRegardless()
if args[2] != "still" { actor.breathe() }
var step = 0
if args[2] == "moving" {
    let t = Timer(timeInterval: 1.0 / Double(Pose.fps), repeats: true) { _ in actor.show(Pose.at(step), step); step += 1 }
    t.tolerance = 1.0 / Double(Pose.fps) / 5   // as BuddyView.run
    RunLoop.main.add(t, forMode: .common)
}
let began = ProcessInfo.processInfo.systemUptime
Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { _ in
    print(String(format: "%.1f", Double(actor.drawn) / (ProcessInfo.processInfo.systemUptime - began)))   // pictures a second
    exit(0)
}
app.run()
