import SwiftUI

private func face(_ size: CGFloat, _ weight: String = "Medium") -> Font { .custom("AvenirNext-\(weight)", size: size) }

/// Everything drawn over the game: the title, hints and the menu.
struct Overlay: View {
    @ObservedObject var game: Game
    @State private var breathe = false
    var body: some View {
        ZStack {
            if !game.started {
                VStack(spacing: 22) {
                    Text("Chromatic").font(face(190)).tracking(-8)
                    Text(game.tilts ? "Swipe to make bricks. Tilt the remote to pour them." : "Swipe to make bricks. Click the edges of the ring to turn gravity.")
                        .font(face(34, "Regular")).opacity(0.77)
                    Text("Press to play").font(face(34)).padding(.top, 40).opacity(breathe ? 0.4 : 1)
                        .onAppear { if !UIAccessibility.isReduceMotionEnabled { withAnimation(.easeInOut(duration: 1.6).repeatForever()) { breathe = true } } }
                }
                .padding(160)
                .background(RadialGradient(colors: [.black.opacity(0.75), .clear], center: .center, startRadius: 0, endRadius: 800))
                .transition(.opacity)
            }
            Text(game.hint).font(face(40, "Regular")).opacity(game.hint.isEmpty ? 0 : 0.75).id(game.hint).transition(.opacity)
                .offset(y: -90)
            if game.menuOpen {
                HStack { Spacer(); Menu(game: game) }.padding(60).transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
        .foregroundStyle(.white)
        .animation(.easeInOut(duration: 0.8), value: game.started)
        .animation(.easeInOut(duration: 0.5), value: game.hint)
        .animation(.easeOut(duration: 0.25), value: game.menuOpen)
    }
}

struct Menu: View {
    @ObservedObject var game: Game
    private enum Spot: Hashable { case draw, info, back }
    @FocusState private var spot: Spot?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if game.helpOpen { help } else { settings }
        }
        .padding(28)
        .frame(width: 720)
        .background(RoundedRectangle(cornerRadius: 44).fill(Color(white: 0.08).opacity(0.95)))
        .focusSection()
        .onExitCommand { if game.helpOpen { game.helpOpen = false; spot = .info } else { game.closeMenu() } }
        .onPlayPauseCommand { game.closeMenu() }
        .onAppear { spot = game.helpOpen ? .back : .draw }
    }

    @ViewBuilder private var settings: some View {
        HStack(spacing: 12) {
            Tool("Draw", "scribble.variable", on: game.drawing) { game.closeMenu(); game.setDrawing(!game.drawing) }.focused($spot, equals: .draw)
            Tool("Undo", "arrow.uturn.backward") { game.scene?.undo() }
            Tool(game.drawing ? "Clear lines" : "Clear", "trash") { game.scene?.clearAll() }
            Tool("Shake", "waveform") { game.scene?.kick(12) }
        }.padding(.bottom, 12)
        Choice("Sound", [(1, "One"), (2, "Two"), (3, "Three"), (0, "Off")], $game.cfg.voice)
        Switch("Enhanced sound", "Every touch, placed in space", $game.cfg.enhanced)
        Choice("Bricks", [("s", "Small"), ("m", "Mixed"), ("l", "Large")], $game.cfg.size)
        Level("Bounce", $game.cfg.bounce, 0...1, 0.08)
        Level("Gravity", $game.cfg.weight, 0.1...1.6, 0.1)
        Switch("Rain", nil, $game.cfg.rain)
        if game.cfg.rain { Level("Rain intensity", $game.cfg.rainRate, 0...1, 0.1) }
        Button { game.cfg = Config() } label: { HStack { Text("Reset to defaults"); Spacer(); Image(systemName: "arrow.counterclockwise") } }
            .buttonStyle(RowStyle()).opacity(game.cfg == Config() ? 0.4 : 1)
        Button { game.helpOpen = true; spot = .back } label: { HStack { Text("Remote and keyboard"); Spacer(); Image(systemName: "info.circle") } }
            .buttonStyle(RowStyle()).focused($spot, equals: .info)
    }

    @ViewBuilder private var help: some View {
        Button { game.helpOpen = false; spot = .info } label: { HStack(spacing: 16) { Image(systemName: "chevron.left"); Text("Remote and keyboard"); Spacer() } }
            .buttonStyle(RowStyle()).focused($spot, equals: .back)
        tips([("Swipe", "Move the pointer"), ("Hold and swipe", "Make bricks, or draw"), ("Hold still", "Pour a stream")]
             + (game.tilts ? [("Tilt", "Turn gravity"), ("Shake", "Scatter the bricks")] : [("Click ring edges", "Turn gravity")])
             + [("Click while drawing", "Leave a peg"), ("Play/Pause", "Open this menu"), ("Hold Play/Pause", "Clear bricks (or lines)"), ("Back while drawing", "Stop drawing")])
        Text("With a Bluetooth keyboard").font(face(26)).opacity(0.6).padding(.horizontal, 22).padding(.top, 14)
        tips([("D   Z", "Draw, undo last line"), ("Delete", "Clear bricks (or lines)"), ("R   E", "Rain, enhanced sound"), ("S", "Shake"), ("Arrows", "Turn gravity")])
    }
    private func tips(_ list: [(String, String)]) -> some View {
        ForEach(list, id: \.0) { k, v in
            HStack { Text(k).font(face(28)); Spacer(); Text(v).font(face(28, "Regular")).opacity(0.77) }.padding(.horizontal, 22).frame(height: 50)
        }
    }
}

// MARK: Rows. tvOS has no slider or switch, so left and right adjust the focused row.

private struct RowStyle: ButtonStyle {
    struct Row: View {
        @Environment(\.isFocused) var focused
        let label: ButtonStyleConfiguration.Label
        var body: some View {
            label.font(face(31)).padding(.horizontal, 22).frame(maxWidth: .infinity, minHeight: 74)
                .foregroundStyle(focused ? .black : .white)
                .background(RoundedRectangle(cornerRadius: 22).fill(focused ? .white : .clear))
        }
    }
    func makeBody(configuration c: Configuration) -> some View { Row(label: c.label).opacity(c.isPressed ? 0.7 : 1) }
}

private struct Tool: View {
    let name: String, icon: String, on: Bool, action: () -> Void
    init(_ name: String, _ icon: String, on: Bool = false, action: @escaping () -> Void) { self.name = name; self.icon = icon; self.on = on; self.action = action }
    struct Style: ButtonStyle {
        let on: Bool
        struct Face: View {
            @Environment(\.isFocused) var focused
            let on: Bool, label: ButtonStyleConfiguration.Label
            var body: some View {
                label.frame(maxWidth: .infinity, minHeight: 116).foregroundStyle(focused ? .black : .white)
                    .background(RoundedRectangle(cornerRadius: 26).fill(focused ? .white : Color(white: on ? 0.36 : 0.16)))
            }
        }
        func makeBody(configuration c: Configuration) -> some View { Face(on: on, label: c.label).opacity(c.isPressed ? 0.7 : 1) }
    }
    var body: some View {
        Button(action: action) { VStack(spacing: 8) { Image(systemName: icon).font(.system(size: 34)).frame(height: 42); Text(name).font(face(24)) } }.buttonStyle(Style(on: on))
    }
}

private struct Choice<V: Hashable>: View {
    let name: String, options: [(V, String)]
    @Binding var value: V
    @Environment(\.isFocused) private var focused
    init(_ name: String, _ options: [(V, String)], _ value: Binding<V>) { self.name = name; self.options = options; _value = value }
    private func go(_ d: Int, wrap: Bool = false) {
        let i = (options.firstIndex { $0.0 == value } ?? 0) + d
        value = options[wrap ? i % options.count : max(0, min(options.count - 1, i))].0
    }
    var body: some View {
        Button { go(1, wrap: true) } label: {
            HStack {
                Text(name); Spacer()
                HStack(spacing: 0) {
                    ForEach(options, id: \.0) { v, label in
                        Text(label).font(face(26)).padding(.horizontal, 18).frame(height: 48)
                            .foregroundStyle(v == value ? .black : .white)
                            .background(Capsule().fill(v == value ? .white : .clear))
                    }
                }.padding(4).background(Capsule().fill(Color(white: 0.2)))
            }
        }
        .buttonStyle(RowStyle()).accessibilityLabel(name).accessibilityValue(options.first { $0.0 == value }?.1 ?? "")
        .onMoveCommand { if $0 == .left { go(-1) } else if $0 == .right { go(1) } }
    }
}

private struct Switch: View {
    let name: String, note: String?
    @Binding var on: Bool
    init(_ name: String, _ note: String?, _ on: Binding<Bool>) { self.name = name; self.note = note; _on = on }
    var body: some View {
        Button { on.toggle() } label: {
            HStack {
                VStack(alignment: .leading, spacing: 0) { Text(name); if let note { Text(note).font(face(23, "Regular")).opacity(0.63) } }
                Spacer()
                Capsule().fill(on ? .white : Color(white: 0.3)).frame(width: 78, height: 46)
                    .overlay(Circle().fill(on ? .black : .white).frame(width: 34, height: 34).offset(x: on ? 16 : -16))
                    .overlay(Capsule().strokeBorder(Color(white: 0.3), lineWidth: 2))
                    .animation(.easeOut(duration: 0.15), value: on)
            }
        }
        .buttonStyle(RowStyle()).accessibilityLabel(name).accessibilityValue(on ? "On" : "Off")
    }
}

private struct Level: View {
    let name: String, range: ClosedRange<Double>, step: Double
    @Binding var value: Double
    init(_ name: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, _ step: Double) { self.name = name; _value = value; self.range = range; self.step = step }
    private func go(_ d: Double) { value = (max(range.lowerBound, min(range.upperBound, value + d * step)) * 1000).rounded() / 1000 }
    var body: some View {
        let k = (value - range.lowerBound) / (range.upperBound - range.lowerBound)
        Button { } label: {
            HStack {
                Text(name); Spacer()
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(white: 0.45)).frame(height: 6)
                    Circle().fill(.white).overlay(Circle().strokeBorder(Color(white: 0.3), lineWidth: 2)).frame(width: 36, height: 36).offset(x: k * (300 - 36))
                }.frame(width: 300)
            }
        }
        .buttonStyle(RowStyle()).accessibilityLabel(name).accessibilityValue(String(format: "%.2f", value))
        .onMoveCommand { if $0 == .left { go(-1) } else if $0 == .right { go(1) } }
    }
}
