import SpriteKit

/// Hue = pitch class, C to B.
let hues: [UIColor] = [0xff4d5e, 0xff7a45, 0xffa53a, 0xffd23f, 0xc6e84a, 0x6fe05a, 0x34dca0, 0x2fd6e0, 0x3fa9ff, 0x6a7dff, 0xa968ff, 0xf45fd0]
    .map { UIColor(red: CGFloat($0 >> 16) / 255, green: CGFloat($0 >> 8 & 255) / 255, blue: CGFloat($0 & 255) / 255, alpha: 1) }

/// The web version measures speed in pixels per 60th of a second. Its numbers are kept, and converted here.
private let perSecond: CGFloat = 60

final class Brick: SKNode {
    let w: CGFloat, h: CGFloat, octave: Int
    var pc = Int.random(in: 0..<12) { didSet { tint() } }
    var flash: CGFloat = 0.6, fade: CGFloat = 0, falling: CGFloat = 0
    var born = 0.0, hitAt = -1e9, touchAt = -1e9
    var before = CGVector.zero                       // velocity going into the physics step
    var trail: [CGPoint] = []
    let box: SKSpriteNode, white: SKSpriteNode, glow = SKSpriteNode(texture: Art.glow), tail = SKSpriteNode(texture: Art.tail)

    init(w: CGFloat, h: CGFloat, octave: Int) {
        self.w = w; self.h = h; self.octave = octave
        box = Art.brick(w, h); white = Art.brick(w, h)
        super.init()
        glow.blendMode = .add; glow.zPosition = 2; tail.zPosition = 3; box.zPosition = 4; white.zPosition = 5
        for s in [box, glow, tail] { s.colorBlendFactor = 1 }
        addChild(glow); addChild(box); addChild(white)
        tint()
    }
    required init?(coder: NSCoder) { fatalError() }
    private func tint() { for s in [box, glow, tail] { s.color = hues[pc] } }
    var velocity: CGVector { get { physicsBody!.velocity } set { physicsBody!.velocity = newValue } }
}

final class Seg: SKNode {
    var glow: CGFloat = 0
    let light: SKSpriteNode
    let length: CGFloat
    init(_ length: CGFloat) {
        self.length = length
        light = SKSpriteNode(texture: Art.capsule)
        light.centerRect = CGRect(x: 0.499, y: 0, width: 0.002, height: 1)
        light.colorBlendFactor = 1; light.alpha = 0; light.zPosition = 1
        super.init(); addChild(light)
    }
    required init?(coder: NSCoder) { fatalError() }
}

final class Line {
    var pts: [CGPoint], segs: [Seg] = [], dying: CGFloat = 0
    let shape = SKShapeNode()
    init(_ p: CGPoint) {
        pts = [p]
        shape.strokeColor = .clear; shape.lineWidth = 0; shape.fillColor = .white; shape.isAntialiased = true; shape.alpha = 0.5
    }
}

enum Art {
    static func draw(_ w: CGFloat, _ h: CGFloat, _ f: (CGContext) -> Void) -> SKTexture {
        let fmt = UIGraphicsImageRendererFormat(); fmt.scale = 1; fmt.opaque = false
        return SKTexture(image: UIGraphicsImageRenderer(size: CGSize(width: w, height: h), format: fmt).image { f($0.cgContext) })
    }
    private static func gradient(_ stops: [(CGFloat, CGFloat)]) -> CGGradient {
        CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: stops.map { UIColor(white: 1, alpha: $0.1).cgColor } as CFArray, locations: stops.map { $0.0 })!
    }
    static let glow = draw(128, 128) {
        let c = CGPoint(x: 64, y: 64)
        $0.drawRadialGradient(gradient([(0, 0.53), (0.35, 0.2), (1, 0)]), startCenter: c, startRadius: 0, endCenter: c, endRadius: 64, options: [])
    }
    /// Narrow and clear at the left, brick-wide and half solid at the right.
    static let tail = draw(128, 64) {
        $0.move(to: CGPoint(x: 0, y: 24)); $0.addLine(to: CGPoint(x: 128, y: 1)); $0.addLine(to: CGPoint(x: 128, y: 63)); $0.addLine(to: CGPoint(x: 0, y: 40)); $0.closePath(); $0.clip()
        $0.drawLinearGradient(gradient([(0, 0), (1, 0.5)]), start: .zero, end: CGPoint(x: 128, y: 0), options: [])
    }
    static let capsule = draw(64, 32) {
        $0.setFillColor(UIColor.white.cgColor); $0.addPath(UIBezierPath(roundedRect: CGRect(x: 0, y: 0, width: 64, height: 32), cornerRadius: 16).cgPath); $0.fillPath()
    }
    /// One ring image per size range, so the stroke stays about as thin as it grows.
    static let rings: [(r: CGFloat, tex: SKTexture)] = [12, 24, 48, 96].map { r in
        (r, draw(r * 4 + 12, r * 4 + 12) {
            $0.setStrokeColor(UIColor.white.cgColor); $0.setLineWidth(3)
            $0.strokeEllipse(in: CGRect(x: 6, y: 6, width: r * 4, height: r * 4))
        })
    }
    static let dot = draw(64, 64) { $0.setFillColor(UIColor.white.cgColor); $0.fillEllipse(in: CGRect(x: 1, y: 1, width: 62, height: 62)) }
    private static var bricks: [Int: SKTexture] = [:]
    /// Bricks come in many sizes; textures are cached to the nearest few pixels to keep corners round and few images in memory.
    static func brick(_ w: CGFloat, _ h: CGFloat) -> SKSpriteNode {
        let key = Int((w / 4).rounded())
        let tex = bricks[key] ?? {
            let tw = CGFloat(key) * 4, th = tw * 15 / 32
            let t = draw(tw * 3 + 4, th * 3 + 4) {
                $0.setFillColor(UIColor.white.cgColor)
                $0.addPath(UIBezierPath(roundedRect: CGRect(x: 2, y: 2, width: tw * 3, height: th * 3), cornerRadius: 9).cgPath); $0.fillPath()
            }
            bricks[key] = t; return t
        }()
        return SKSpriteNode(texture: tex, size: CGSize(width: w + 4 / 3, height: h + 4 / 3))
    }
}

final class GameScene: SKScene, SKPhysicsContactDelegate {
    let game: Game, synth: Synth
    private let calm = UIAccessibility.isReduceMotionEnabled
    private(set) var bricks: [Brick] = []
    private(set) var lines: [Line] = []
    private var clock = 0.0, prev = 0.0, drip = 0.0     // milliseconds
    private let maxBricks = 130

    // Gravity as the player sees it: x to the right, y down.
    var aim = CGPoint(x: 0, y: 1)
    private(set) var g = CGPoint(x: 0, y: 1)
    private var turned = -1e9
    /// Turns gravity from the remote or keyboard, and shows the dial for a moment.
    func turn(_ to: CGPoint) { aim = to; turned = clock }
    private var W: CGFloat { size.width }
    private var H: CGFloat { size.height }

    init(game: Game, synth: Synth) {
        self.game = game; self.synth = synth
        super.init(size: CGSize(width: 1280, height: 720))
        scaleMode = .aspectFit
        backgroundColor = .black
        cursor = CGPoint(x: W / 2, y: H * 0.62)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func didMove(to view: SKView) {
        physicsWorld.contactDelegate = self
        let t: CGFloat = 200
        for r in [CGRect(x: -t, y: -t, width: W + 2 * t, height: t), CGRect(x: -t, y: H, width: W + 2 * t, height: t),
                  CGRect(x: -t, y: -t, width: t, height: H + 2 * t), CGRect(x: W, y: -t, width: t, height: H + 2 * t)] {
            let n = SKNode(); n.position = CGPoint(x: r.midX, y: r.midY)
            n.physicsBody = still(SKPhysicsBody(rectangleOf: r.size)); addChild(n)
        }
        pointer.colorBlendFactor = 1; pointer.color = .white; pointer.zPosition = 20; pointer.alpha = 0; addChild(pointer)
        dial.position = CGPoint(x: 64, y: H - 60); dial.zPosition = 19; dial.alpha = 0
        let rim = SKShapeNode(circleOfRadius: 18); rim.strokeColor = UIColor(white: 1, alpha: 0.35); rim.lineWidth = 1.5; dial.addChild(rim)
        dialDot.size = CGSize(width: 11, height: 11); dialDot.zPosition = 1; dial.addChild(dialDot); addChild(dial)
    }
    private func still(_ b: SKPhysicsBody) -> SKPhysicsBody {
        b.isDynamic = false; b.friction = 0.05; b.restitution = 0; b.categoryBitMask = 1; b.contactTestBitMask = 2; return b
    }

    // MARK: Notes

    /// Twelve-tone row: no note repeats until all twelve have sounded.
    private var row: [Int] = [], last = -1
    private func nextNote() -> Int {
        if row.isEmpty { row = Array(0..<12).shuffled(); if row[11] == last { row.reverse() } }
        last = row.removeLast(); return last
    }
    /// The busier it gets, the harder a hit must be to change a brick's note, so avalanches stay musical.
    private var crowd = 0.0, crowdAt = 0.0
    private func mayRing(_ force: Double) -> Bool {
        crowd *= exp((crowdAt - clock) / 500); crowdAt = clock
        if force < 0.07 + max(0, crowd - 2.5) * 0.09 { return false }
        crowd += 1; return true
    }

    // MARK: Bricks

    func addBrick(_ at: CGPoint, _ v: CGVector = .zero, angle: CGFloat = .random(in: 0..<6.28)) {
        let unit: CGFloat = max(0.85, min(1.35, sqrt(W * H) / 720)), r = CGFloat.random(in: 0..<1)
        let k = game.cfg.size == "s" ? 0.7 + r * 0.25 : game.cfg.size == "l" ? 1.55 + r * 0.5 : 0.7 + r * r * 1.3
        let b = Brick(w: 32 * k * unit, h: 15 * k * unit, octave: k < 1.05 ? 84 : k < 1.55 ? 72 : 60)
        b.position = CGPoint(x: max(b.w / 2, min(W - b.w / 2, at.x)), y: max(b.w / 2, min(H - b.w / 2, at.y)))
        b.zRotation = angle; b.born = clock
        let p = SKPhysicsBody(rectangleOf: CGSize(width: b.w, height: b.h))
        p.restitution = restitution; p.friction = 0.05; p.linearDamping = 0.15; p.angularDamping = 0.15
        p.categoryBitMask = 2; p.contactTestBitMask = 3; p.usesPreciseCollisionDetection = true
        b.physicsBody = p
        addChild(b); addChild(b.tail); b.tail.isHidden = true
        b.velocity = CGVector(dx: v.dx * perSecond, dy: v.dy * perSecond)
        p.angularVelocity = .random(in: -2.4...2.4)
        bricks.append(b)
        var live = bricks.lazy.filter { $0.fade == 0 }.count
        for q in bricks where q.fade == 0 { if live <= maxBricks { break }; q.fade = 1; live -= 1 }
    }
    private var restitution: CGFloat { 0.3 + game.cfg.bounce * 0.65 }
    func configChanged(from old: Config) {
        for b in bricks { b.physicsBody?.restitution = restitution }
        if old.enhanced != game.cfg.enhanced { synth.setMix(enhanced: game.cfg.enhanced) }
        if old.rainRate != game.cfg.rainRate { drip = min(drip, rainGap) }
        if old.weight != game.cfg.weight { wakeAll() }
    }
    /// Resting bricks do not notice that gravity has changed until they are woken.
    private func wakeAll() { for b in bricks { b.physicsBody?.isResting = false } }

    func kick(_ s: CGFloat) {
        for b in bricks {
            let t = CGFloat.random(in: 0..<6.28)
            b.velocity.dx += cos(t) * s * .random(in: 0...1) * perSecond
            b.velocity.dy += sin(t) * s * .random(in: 0...1) * perSecond
        }
    }
    func clearAll() {
        if game.drawing { for l in lines where l.dying == 0 { drop(l) }; return }
        let d = hypot(g.x, g.y) > 0.2 ? g : CGPoint(x: 0, y: 1)
        for b in bricks {                                  // bricks fall out through the floor
            b.physicsBody!.collisionBitMask = 0; b.physicsBody!.contactTestBitMask = 0; b.physicsBody!.categoryBitMask = 0
            b.fade = 1; b.falling = .random(in: 0.4...1.3)
            b.velocity = CGVector(dx: b.velocity.dx * 0.3 + (d.x + .random(in: -1...1)) * perSecond,
                                  dy: b.velocity.dy * 0.3 + (-d.y + .random(in: -1...1)) * perSecond)
        }
    }

    // MARK: Lines

    private func addSeg(_ l: Line, _ p: CGPoint, _ q: CGPoint) {
        let len = hypot(q.x - p.x, q.y - p.y), s = Seg(len)
        s.position = CGPoint(x: (p.x + q.x) / 2, y: (p.y + q.y) / 2); s.zRotation = atan2(q.y - p.y, q.x - p.x)
        s.physicsBody = still(SKPhysicsBody(rectangleOf: CGSize(width: len + 4.8, height: 8)))
        l.segs.append(s); addChild(s)
        l.pts.append(q)
        let path = CGMutablePath(); path.addLines(between: l.pts)
        l.shape.path = path.copy(strokingWithWidth: 5, lineCap: .round, lineJoin: .round, miterLimit: 1).normalized(using: .winding)   // one outline, so joints stay smooth
    }
    private func drop(_ l: Line) { for s in l.segs { s.physicsBody = nil }; l.dying = 1 }
    func undo() { if let l = lines.last(where: { $0.dying == 0 }) { drop(l) } }

    // MARK: The pointer, which stands in for a finger on the glass

    private(set) var cursor = CGPoint.zero
    private var finger: (at: CGPoint, v: CGVector, time: Double, last: Double, line: Line?)?
    private var moved = -1e9
    private let pointer = SKSpriteNode(texture: Art.rings[0].tex), dial = SKNode(), dialDot = SKSpriteNode(texture: Art.dot)
    var pressing: Bool { finger != nil }

    func press() {
        guard finger == nil else { return }
        moved = clock; game.say("")
        finger = (cursor, .zero, clock, clock, nil)
        if game.drawing { let l = Line(cursor); lines.append(l); addChild(l.shape); finger!.line = l } else { addBrick(cursor) }
    }
    func release() {
        if let l = finger?.line, l.segs.isEmpty { addSeg(l, l.pts[0], CGPoint(x: l.pts[0].x + 0.1, y: l.pts[0].y)) }   // a click leaves a peg
        finger = nil; moved = clock
    }
    func move(_ dx: CGFloat, _ dy: CGFloat) {
        let from = cursor
        cursor = CGPoint(x: max(4, min(W - 4, cursor.x + dx)), y: max(4, min(H - 4, cursor.y + dy)))
        moved = clock
        guard var f = finger else { return }
        let dt = CGFloat(max(4, clock - f.time))
        f.v.dx += ((cursor.x - from.x) / dt * 16.7 - f.v.dx) * 0.3; f.v.dy += ((cursor.y - from.y) / dt * 16.7 - f.v.dy) * 0.3
        f.time = clock
        let d = hypot(cursor.x - f.at.x, cursor.y - f.at.y)
        if let l = f.line {
            if d > 9 { if l.dying == 0 { addSeg(l, l.pts.last!, cursor) }; f.at = cursor }
        } else {
            let gap: CGFloat = 40, a = atan2(cursor.y - f.at.y, cursor.x - f.at.x)
            for _ in 0..<min(12, Int(d / gap)) {
                f.at.x += cos(a) * gap; f.at.y += sin(a) * gap; f.last = clock
                addBrick(f.at, CGVector(dx: max(-7, min(7, f.v.dx * 0.25)), dy: max(-7, min(7, f.v.dy * 0.25))), angle: a + .random(in: -0.25...0.25))
            }
        }
        finger = f
    }

    // MARK: Collisions: a new note, and the brick takes its color

    private var contacts: [(a: SKNode, b: SKNode, v: CGFloat, at: CGPoint)] = []
    private(set) var touched = 0, sounded = 0, loudest = 0.0   // for the self test
    func resetLoudest() { loudest = 0 }

    func didBegin(_ c: SKPhysicsContact) {
        guard let a = c.bodyA.node, let b = c.bodyB.node else { return }
        let u = (a as? Brick)?.before ?? .zero, w = (b as? Brick)?.before ?? .zero, n = c.contactNormal
        let v = abs((u.dx - w.dx) * n.dx + (u.dy - w.dy) * n.dy) / perSecond
        // Bricks leaning on each other part and meet again many times a second. That is not a new hit.
        if v < 2.5, let t = parted[Pair(a, b)], clock - t < 150 { return }
        contacts.append((a, b, v, c.contactPoint))
    }
    func didEnd(_ c: SKPhysicsContact) {
        guard let a = c.bodyA.node, let b = c.bodyB.node else { return }
        parted[Pair(a, b)] = clock
        if parted.count > 1500 { parted = parted.filter { clock - $0.value < 150 } }
    }
    private struct Pair: Hashable {
        let a: ObjectIdentifier, b: ObjectIdentifier
        init(_ p: SKNode, _ q: SKNode) { let x = ObjectIdentifier(p), y = ObjectIdentifier(q); (a, b) = x < y ? (x, y) : (y, x) }
    }
    private var parted: [Pair: Double] = [:]

    override func didSimulatePhysics() {
        var touches: [(m: Brick, at: CGPoint, force: Double)] = []
        func faster(_ p: Brick, _ q: Brick) -> Brick { hypot(q.before.dx, q.before.dy) > hypot(p.before.dx, p.before.dy) ? q : p }
        for (a, b, v, at) in contacts {
            let p = a as? Brick, q = b as? Brick
            // Enhanced sound: every contact is heard, as loud as speed and weight make it. Light
            // touches repeat the brick's own note; hits that change its color play the new one.
            if game.cfg.enhanced, game.started, v > 0.35 {
                let m = p != nil && q != nil ? faster(p!, q!) : (p ?? q)!
                if clock - m.touchAt >= 55 {
                    m.touchAt = clock
                    let area = min(p.map { $0.w * $0.h } ?? .infinity, q.map { $0.w * $0.h } ?? .infinity)
                    touches.append((m, at, Double(min(1, v / 16 * sqrt(area / 700)))))
                }
            }
            if v < 0.9 { continue }
            let free = [p, q].compactMap { $0 }.filter { clock - $0.hitAt > 90 }
            guard let first = free.first else { continue }
            let m = free.count > 1 ? faster(first, free[1]) : first
            let force = min(1, v / 14)
            m.flash = max(m.flash, force * 0.4)
            for k in [p, q] { if let k { k.trail.removeAll() } }     // the streak starts again after a bounce
            guard mayRing(Double(force)) else { continue }
            m.hitAt = clock; m.pc = nextNote(); m.flash = max(m.flash, 0.35 + force * 0.65)
            let other = m === a ? b : a
            if let o = other as? Brick { o.flash = max(o.flash, force * 0.4) }
            if let s = other as? Seg { s.glow = max(s.glow, 0.4 + force * 0.6); s.light.color = hues[m.pc] }
            if !calm, force > 0.12, rings.count < 60 { ring(at, force, m.pc) }
            if game.started, !game.cfg.enhanced { sound(m, at, Double(force)) }
        }
        contacts.removeAll(keepingCapacity: true)
        for t in touches.sorted(by: { $0.force > $1.force }) { sound(t.m, t.at, t.force) }    // biggest first, in case voices run out
        paint()
    }
    private func sound(_ m: Brick, _ at: CGPoint, _ force: Double) {
        guard game.cfg.voice > 0 else { return }
        touched += 1; loudest = max(loudest, force)
        if synth.play(note: m.pc + m.octave, voice: game.cfg.voice, force: force, x: at.x / W, y: 1 - at.y / H) { sounded += 1 }
    }

    // MARK: Each frame

    private var rainGap: Double { 1500 * pow(0.04, game.cfg.rainRate) }     // a brick every 1.5 s up to 17 a second
    private var dt = 0.0

    override func update(_ now: TimeInterval) {
        dt = max(0, min(50, (now - prev) * 1000)); prev = now; clock += dt
        if !game.started { aim = CGPoint(x: sin(clock / 2600) * 0.45, y: 0.75) }
        let ease = CGFloat(1 - exp(-dt / 70)), was = g
        g.x += (aim.x - g.x) * ease; g.y += (aim.y - g.y) * ease
        if hypot(g.x - was.x, g.y - was.y) > 0.0005 { wakeAll() }
        let pull = CGFloat(game.started ? game.cfg.weight : 0.5) * 1000 / 150     // 1000 px/s² in SpriteKit's metres
        physicsWorld.gravity = CGVector(dx: g.x * pull, dy: -g.y * pull)

        drip -= dt
        if drip < 0, !game.started || (game.cfg.rain && finger == nil) {
            drip = game.started ? rainGap : 260
            let m = max(0.001, hypot(g.x, g.y)), nx = -g.x / m, ny = g.y / m, side = CGFloat.random(in: -0.5...0.5)   // enter from the uphill side
            if bricks.count < 60 || game.started { addBrick(CGPoint(x: W / 2 + nx * W / 2 + ny * side * W * 0.9, y: H / 2 + ny * H / 2 - nx * side * H * 0.9)) }
        }
        if let f = finger, f.line == nil, clock - f.last > 150 {                  // holding still pours a stream
            finger!.last = clock; finger!.at = cursor
            addBrick(CGPoint(x: cursor.x + .random(in: -8...8), y: cursor.y + .random(in: -8...8)), CGVector(dx: .random(in: -2...2), dy: .random(in: -2...2)))
        }

        let m = hypot(g.x, g.y), dx = m > 0.2 ? g.x / m : 0, dy = m > 0.2 ? -g.y / m : -1
        let steps = dt * 120 / 1000, top = 19 * perSecond
        for b in bricks {
            var v = b.velocity
            if b.falling > 0 {                             // let go slowly, then gather speed
                b.falling = min(14, b.falling * CGFloat(pow(1.011, steps)))
                let k = CGFloat(1 - pow(0.88, steps)), s = b.falling * perSecond
                v.dx += (dx * s - v.dx) * k; v.dy += (dy * s - v.dy) * k
                b.velocity = v
            }
            let s = hypot(v.dx, v.dy)
            if s > top { v.dx *= top / s; v.dy *= top / s; b.velocity = v }       // speed limit stops bricks passing through lines
            b.before = v
        }
    }

    private var rings: [(node: SKSpriteNode, t: CGFloat, f: CGFloat)] = []
    private func ring(_ at: CGPoint, _ f: CGFloat, _ pc: Int) {
        let n = SKSpriteNode(texture: Art.rings[0].tex)
        n.position = at; n.color = hues[pc]; n.colorBlendFactor = 1; n.blendMode = .add; n.zPosition = 2.5; n.alpha = 0
        addChild(n); rings.append((n, 0, f))
    }
    private func size(_ n: SKSpriteNode, radius: CGFloat) {
        let a = Art.rings.first { $0.r * 1.42 >= radius } ?? Art.rings.last!
        n.texture = a.tex; let s = (a.r * 4 + 12) * radius / (a.r * 2); n.size = CGSize(width: s, height: s)
    }

    private func paint() {
        let ms = CGFloat(dt)
        for l in lines {
            if l.dying > 0 { l.dying -= ms / 800; if l.dying <= 0 { l.dying = -1 } }
            let al = l.dying == 0 ? 1 : max(0, l.dying)
            l.shape.alpha = al * 0.5
            for s in l.segs where s.glow > 0 {
                s.light.alpha = al * s.glow
                let t = 5 + s.glow * 4
                s.light.yScale = t / 32; s.light.xScale = (s.length + t) / 64
                s.glow = s.glow < 0.01 ? 0 : s.glow * exp(-ms / 380)
                if s.glow == 0 { s.light.alpha = 0 }
            }
            if l.dying < 0 { l.shape.removeFromParent(); l.segs.forEach { $0.removeFromParent() } }
        }
        lines.removeAll { $0.dying < 0 }

        for i in rings.indices {
            rings[i].t += ms / (500 + rings[i].f * 500)
            let r = rings[i], k = 1 - pow(1 - min(1, r.t), 3)
            size(r.node, radius: 6 + k * (24 + r.f * 90)); r.node.alpha = pow(max(0, 1 - r.t), 2) * 0.7
            if r.t >= 1 { r.node.removeFromParent() }
        }
        rings.removeAll { $0.t >= 1 }

        var gone = false
        for b in bricks {
            if b.fade > 0, b.falling == 0 { b.fade -= ms / 700; if b.fade <= 0 { b.fade = -1 } }
            let p = b.position, al = b.fade == 0 ? 1 : max(0, b.fade)
            let off = b.falling > 0 && !CGRect(x: -150, y: -150, width: W + 300, height: H + 300).contains(p)
            if off || b.fade < 0 || abs(p.x - W / 2) > W + 300 || abs(p.y - H / 2) > H + 300 {
                b.fade = -1; gone = true; b.removeFromParent(); b.tail.removeFromParent(); continue
            }
            let d = b.w * (1.3 + b.flash * 2) * 2
            b.glow.size = CGSize(width: d, height: d); b.glow.alpha = (0.3 + b.flash * 0.7) * al
            let s = 0.4 + 0.6 * CGFloat(min(1, (clock - b.born) / 160)) + b.flash * 0.1
            b.box.setScale(s); b.white.setScale(s)
            b.box.alpha = al; b.white.alpha = b.flash > 0.02 ? al * b.flash * 0.75 : 0
            b.flash *= exp(-ms / 190)
            streak(b, al)
        }
        if gone { bricks.removeAll { $0.fade < 0 } }

        // The pointer rests out of sight once the remote has been still for a while
        let show: CGFloat = game.started && !game.menuOpen && (pressing || clock - moved < 2500) ? 0.9 : 0
        pointer.alpha += (show - pointer.alpha) * min(1, ms / (show > 0 ? 60 : 350)); pointer.position = cursor
        if game.drawing { pointer.texture = Art.dot; pointer.size = CGSize(width: 12, height: 12) } else { size(pointer, radius: pressing ? 10 : 13) }
        let dialShow: CGFloat = clock - turned < 1500 ? 0.8 : 0
        dial.alpha += (dialShow - dial.alpha) * min(1, ms / (dialShow > 0 ? 60 : 300))
        dialDot.position = CGPoint(x: g.x * 11, y: -g.y * 11)
    }

    /// A soft streak that narrows and fades behind a moving brick.
    private func streak(_ b: Brick, _ al: CGFloat) {
        let p = b.position, v = b.velocity
        b.trail.append(p); if b.trail.count > 12 { b.trail.removeFirst() }
        let o = b.trail[0], dx = p.x - o.x, dy = p.y - o.y, d = hypot(dx, dy)
        b.tail.isHidden = calm || b.trail.count < 3 || d < 6 || hypot(v.dx, v.dy) < 1.5 * perSecond
        if b.tail.isHidden { return }
        let ux = dx / d, uy = dy / d, ca = cos(b.zRotation), sa = sin(b.zRotation)
        b.tail.size = CGSize(width: d, height: (abs(-uy * ca + ux * sa) * b.w + abs(uy * sa + ux * ca) * b.h) * 0.95)
        b.tail.position = CGPoint(x: (p.x + o.x) / 2, y: (p.y + o.y) / 2); b.tail.zRotation = atan2(dy, dx); b.tail.alpha = al
    }

    var escaped: Int { bricks.filter { $0.fade == 0 && !frame.contains($0.position) }.count }
}
