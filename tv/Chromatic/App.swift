import SpriteKit
import SwiftUI
import GameController

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    func application(_ app: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        window = UIWindow(frame: UIScreen.main.bounds)
        window!.rootViewController = GameController()
        window!.makeKeyAndVisible()
        return true
    }
}

/// Takes focus while the menu is closed, so the remote's touches and clicks come to the game.
final class GameView: SKView {
    var takesFocus = true
    override var canBecomeFocused: Bool { takesFocus }
}

final class GameController: UIViewController {
    let game = Game(), synth = Synth()
    private(set) lazy var scene = GameScene(game: game, synth: synth)
    private let gameView = GameView()
    private lazy var overlay = UIHostingController(rootView: Overlay(game: game))

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        gameView.frame = view.bounds; gameView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        gameView.ignoresSiblingOrder = true
        gameView.isAccessibilityElement = true; gameView.accessibilityIdentifier = "game"
        view.addSubview(gameView)
        addChild(overlay)
        overlay.view.backgroundColor = .clear
        overlay.view.frame = view.bounds; overlay.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(overlay.view); overlay.didMove(toParent: self)

        game.scene = scene
        game.onConfig = { [weak self] in self?.scene.configChanged(from: $0) }
        game.onMenu = { [weak self] in
            guard let self else { return }
            scene.release(); gameView.takesFocus = !game.menuOpen
            DispatchQueue.main.async { self.setNeedsFocusUpdate(); self.updateFocusIfNeeded() }
        }
        gameView.presentScene(scene)
        synth.start(enhanced: game.cfg.enhanced, first: max(1, game.cfg.voice))

        let nc = NotificationCenter.default
        nc.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in self?.scene.release(); self?.holdTimer?.invalidate() }
        nc.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in self?.synth.pause() }
        nc.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in self?.synth.resume() }
        nc.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { [weak self] n in (n.object as? GCController).map { self?.useMotion($0) } }
        GCController.controllers().forEach(useMotion)
        #if DEBUG
        SelfTest.run(self)
        #endif
    }

    override var preferredFocusEnvironments: [UIFocusEnvironment] { game.menuOpen ? [overlay] : [gameView] }

    func begin() {
        game.started = true; scene.aim = CGPoint(x: 0, y: 1)
        UIApplication.shared.isIdleTimerDisabled = true
        game.say("Hold and swipe to make bricks", for: 6)
    }

    // MARK: Tilt and shake (the first Siri Remote has a motion sensor; later ones do not)

    private var shookAt = 0.0
    private func useMotion(_ c: GCController) {
        guard c.extendedGamepad == nil, let m = c.motion else { return }
        if m.sensorsRequireManualActivation { m.sensorsActive = true }
        m.valueChangedHandler = { [weak self] m in
            guard let self, m.hasGravityAndUserAcceleration, m.gravity.x != 0 || m.gravity.y != 0 || m.gravity.z != 0 else { return }
            if !game.tilts { game.tilts = true }
            guard game.started else { return }
            scene.aim = CGPoint(x: m.gravity.x, y: -m.gravity.y)
            let a = m.userAcceleration, s = 9.8 * sqrt(a.x * a.x + a.y * a.y + a.z * a.z), now = CACurrentMediaTime()
            if s > 17, now - shookAt > 0.16 { shookAt = now; scene.kick(min(16, s * 0.5)) }
        }
    }

    // MARK: Swipes move the pointer

    private var travel: CGFloat = 0
    override func touchesBegan(_ touches: Set<UITouch>, with e: UIEvent?) { travel = 0 }
    override func touchesMoved(_ touches: Set<UITouch>, with e: UIEvent?) {
        guard game.started, !game.menuOpen, let t = touches.first else { return }
        let p = t.location(in: view), q = t.previousLocation(in: view), dx = p.x - q.x, dy = p.y - q.y, d = hypot(dx, dy)
        travel += d
        let gain = 0.45 + min(0.5, d / 90)                 // slow swipes are precise, quick ones cover ground
        scene.move(dx * gain, -dy * gain)
    }

    // MARK: Buttons

    private var held: Set<UIPress.PressType> = [], holdTimer: Timer?
    override func pressesBegan(_ presses: Set<UIPress>, with e: UIPressesEvent?) {
        var rest = presses
        for p in presses where down(p) { held.insert(p.type); rest.remove(p) }
        if !rest.isEmpty { super.pressesBegan(rest, with: e) }
    }
    override func pressesEnded(_ presses: Set<UIPress>, with e: UIPressesEvent?) { up(presses) { super.pressesEnded($0, with: e) } }
    override func pressesCancelled(_ presses: Set<UIPress>, with e: UIPressesEvent?) { up(presses) { super.pressesCancelled($0, with: e) } }

    /// True if the game used the button. Anything else goes to the system: Back leaves the app.
    private func down(_ p: UIPress) -> Bool {
        if game.menuOpen { return false }
        if !game.started { if p.type == .select || p.type == .playPause { begin(); return true }; return false }
        if let k = p.key, shortcut(k) { return true }
        // The edges of the click pad turn gravity, unless the thumb slid there while aiming
        let arrows: [UIPress.PressType: CGPoint] = [.upArrow: .init(x: 0, y: -1), .downArrow: .init(x: 0, y: 1), .leftArrow: .init(x: -1, y: 0), .rightArrow: .init(x: 1, y: 0)]
        if let a = arrows[p.type] {
            if p.key == nil, travel > 60 { scene.press() } else if !game.tilts { scene.aim = a }
            return true
        }
        switch p.type {
        case .select: scene.press(); return true
        case .playPause:                                   // click for the menu, hold to clear
            holdTimer = .scheduledTimer(withTimeInterval: 0.6, repeats: false) { [weak self] _ in self?.holdTimer = nil; self?.scene.clearAll() }
            return true
        case .menu where game.drawing: game.setDrawing(false); return true
        default: return false
        }
    }
    private func up(_ presses: Set<UIPress>, pass: (Set<UIPress>) -> Void) {
        var rest = presses
        for p in presses where held.remove(p.type) != nil {
            rest.remove(p)
            if p.type == .playPause, let t = holdTimer { t.invalidate(); holdTimer = nil; if game.started, !game.menuOpen { game.say(""); game.menuOpen = true } }
            else if p.type != .playPause { scene.release() }
        }
        if !rest.isEmpty { pass(rest) }
    }

    /// The web version's keys, for a Bluetooth keyboard.
    private func shortcut(_ k: UIKey) -> Bool {
        switch k.keyCode {
        case .keyboardD: game.setDrawing(!game.drawing)
        case .keyboardZ: scene.undo()
        case .keyboardS: scene.kick(12)
        case .keyboardC, .keyboardDeleteOrBackspace, .keyboardDeleteForward: scene.clearAll()
        case .keyboardR: game.cfg.rain.toggle(); game.say(game.cfg.rain ? "Rain on" : "Rain off", for: 1.2)
        case .keyboardE: game.cfg.enhanced.toggle(); game.say(game.cfg.enhanced ? "Enhanced sound on" : "Enhanced sound off", for: 1.2)
        case .keyboardSlash: game.helpOpen = true; game.menuOpen = true
        default: return false
        }
        return true
    }
}
