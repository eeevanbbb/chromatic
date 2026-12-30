import SwiftUI

/// Settings, with the same names, ranges and defaults as the web version.
struct Config: Codable, Equatable {
    var voice = 1            // 0 is off
    var size = "m"
    var bounce = 0.72
    var weight = 0.8
    var rain = false
    var rainRate = 0.4
    var enhanced = true
}

/// State shared by the scene, the remote and the menu.
final class Game: ObservableObject {
    @Published var cfg = Config() {
        didSet {
            guard cfg != oldValue else { return }
            if let d = try? JSONEncoder().encode(cfg) { UserDefaults.standard.set(d, forKey: "config") }
            onConfig?(oldValue)
        }
    }
    @Published var started = false
    @Published var drawing = false
    @Published var menuOpen = false { didSet { if menuOpen != oldValue { onMenu?() } } }
    @Published var helpOpen = false
    @Published var hint = ""
    @Published var tilts = false          // the remote has a motion sensor (first generation only)

    var onConfig: ((Config) -> Void)?
    var onMenu: (() -> Void)?
    weak var scene: GameScene?
    private var hintTimer: Timer?

    init() {
        if let d = UserDefaults.standard.data(forKey: "config"), let c = try? JSONDecoder().decode(Config.self, from: d) { cfg = c }
    }

    func say(_ s: String, for seconds: Double = 0) {
        hintTimer?.invalidate()
        hint = s
        if seconds > 0 { hintTimer = .scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in self?.hint = "" } }
    }

    func setDrawing(_ on: Bool) {
        drawing = on
        say(on ? "Hold and swipe to draw lines for the bricks to hit" : "", for: 3.2)
    }

    func closeMenu() { menuOpen = false; helpOpen = false }
}
