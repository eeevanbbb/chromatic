#if DEBUG
import UIKit

/// Launch with `-selftest <name>` to play a scripted scene and log what happened, for checking in the simulator.
enum SelfTest {
    static func run(_ c: GameController) {
        guard let name = UserDefaults.standard.string(forKey: "selftest") else { return }
        let s = c.scene, game = c.game
        var l: Float = 0, r: Float = 0, peak: Float = 0
        c.synth.meter { a, b, p in DispatchQueue.main.async { l = max(l, a); r = max(r, b); peak = max(peak, p) } }
        game.cfg = Config()
        func after(_ t: Double, _ f: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + t, execute: f) }
        func stroke(_ from: CGPoint, _ to: CGPoint, _ secs: Double) {
            s.move(from.x - s.cursor.x, from.y - s.cursor.y); s.press()
            let n = Int(secs * 60)
            for i in 1...n { after(Double(i) / 60) { s.move((to.x - from.x) / CGFloat(n), (to.y - from.y) / CGFloat(n)); if i == n { s.release() } } }
        }
        after(1.5) {
            c.begin()
            switch name {
            case "rain": game.cfg.rain = true; game.cfg.rainRate = 1
            case "plain": game.cfg.enhanced = false; game.cfg.rain = true; game.cfg.rainRate = 1
            case "left", "right":
                let x: CGFloat = name == "left" ? 60 : 1220
                stroke(CGPoint(x: x, y: 600), CGPoint(x: x, y: 640), 3)
            case "draw":
                game.setDrawing(true)
                stroke(CGPoint(x: 250, y: 420), CGPoint(x: 700, y: 260), 0.8)
                after(1) { stroke(CGPoint(x: 1050, y: 300), CGPoint(x: 800, y: 150), 0.8) }
                after(2) { game.setDrawing(false); stroke(CGPoint(x: 250, y: 640), CGPoint(x: 1000, y: 640), 1.5); game.cfg.rain = true; game.cfg.rainRate = 0.7 }
            case "clear":
                stroke(CGPoint(x: 100, y: 600), CGPoint(x: 1100, y: 600), 1.5)
                after(4) { s.clearAll() }
            default: break
            }
        }
        var at = CACurrentMediaTime(), t0 = 0, s0 = 0, frames = 0
        let link = CADisplayLink(target: Tick.shared, selector: #selector(Tick.go)); Tick.shared.f = { frames += 1 }
        link.add(to: .main, forMode: .common)
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            let now = CACurrentMediaTime(), d = now - at; at = now
            NSLog("SELFTEST %@ fps=%.0f bricks=%d lines=%d touched=%.0f/s sounded=%.0f/s voices=%d loaded=%d escaped=%d hardest=%.2f speed=%.0f L=%.3f R=%.3f peak=%.2f", name, Double(frames) / d,
                  s.bricks.count, s.lines.count, Double(s.touched - t0) / d, Double(s.sounded - s0) / d, c.synth.ringing, c.synth.loaded, s.escaped, s.loudest, s.bricks.map { Double(hypot($0.velocity.dx, $0.velocity.dy)) }.max() ?? 0, l, r, peak)
            s.resetLoudest()
            t0 = s.touched; s0 = s.sounded; frames = 0; l = 0; r = 0; peak = 0
        }
    }
    private final class Tick: NSObject { static let shared = Tick(); var f = {}; @objc func go() { f() } }
}
#endif
