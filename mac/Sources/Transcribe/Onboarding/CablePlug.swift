// grid: boards
import SwiftUI
import TranscribeKit

/// Step 7's easter egg (`V5-first-egg-*`): the microphone's plug comes out of the jack on its base, follows the pointer with its cable
/// hanging behind it, falls to the desk where it is let go, and plugs back in. `LoosePlug` has the rules and the moves; here is how it
/// looks and what the pointer holds. Part of the picture: it changes no setting, has no accessible action, and a new open of the step
/// has it home.
extension Rig {
    /// The plug on the desk, and its cable lying flat.
    static let deskPlug = LoosePlug.Pose(boot: CGPoint(x: 776, y: 468), turn: -4)
    static let deskCable = cable(drop(micIn), .init(x: 522, y: 444), .init(x: 628, y: 470), .init(x: 690, y: 470),
                                 .init(x: 736, y: 470), .init(x: 760, y: 468), deskPlug.boot)
    /// The held plug's cable, the plug's middle at 870, 432: how long it is, and how it hangs.
    static let heldCable = cable(drop(micIn), .init(x: 526, y: 478), .init(x: 680, y: 514), .init(x: 760, y: 510),
                                 .init(x: 830, y: 506), .init(x: 870, y: 488), .init(x: 870, y: 454))
    static let bench = LoosePlug.Bench(
        jack: micBase, heldCable: points(along: heldCable), desk: deskPlug, bounds: CGRect(x: 0, y: 0, width: 960, height: 600),
        homeCable: points(along: micCable).reversed(), deskCable: points(along: deskCable),
        times: .init(turn: Move.plugTurn.timed, fall: Move.plugFall.timed, land: Move.plugLand.timed, settle: Move.plugSettle.timed))

    /// 97 points as far apart along a cable. An empty piece has no point, so the first is a hair along.
    private static func points(along cable: Path) -> [CGPoint] {
        (0...96).compactMap { cable.trimmedPath(from: 0, to: max(Double($0) / 96, 0.0001)).currentPoint }
    }
}

private extension Move {
    var timed: LoosePlug.Timed { .init(ms: ms, curve: curve) }
}

/// The microphone's cable, from the display's MIC to the plug.
struct MicCable: View {
    let points: [CGPoint]

    var body: some View {
        Canvas { context, _ in RigCables.draw(context, Path { $0.addLines(points) }) }
            .frame(width: 960, height: 600)
    }
}

/// The jack on the microphone's base and its plug: home, held or on the desk. `lifted`: the pointer is over it, at home.
struct BasePlug: View {
    let plug: LoosePlug
    let now: Double
    let lifted: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .topLeading) {
            BaseJack(empty: plug.place != .home)
            if plug.place == .home {
                PlugHome(seat: plug.seat(now), lift: lifted ? 1 : 0)
                    .animation(Move.plugLift.animation(reduceMotion: reduceMotion), value: lifted)
            } else {
                let pose = plug.pose(now)
                if plug.place == .held {
                    // Its shadow on the desk under it.
                    Ellipse().fill(Ink.heldShade).frame(width: 32, height: 6).offset(x: pose.boot.x - 16, y: max(517, pose.boot.y + 3))
                }
                PlugSide()
                    .rotationEffect(.degrees(pose.turn), anchor: PlugSide.anchor)
                    .offset(x: pose.boot.x - PlugSide.boot.x, y: pose.boot.y - PlugSide.boot.y)
            }
        }
    }
}

/// The jack without its plug; `empty`: its hole shows, dark.
private struct BaseJack: View {
    let empty: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Canvas { context, _ in
            context.translateBy(x: 12, y: 12)
            RigJacks.nut(context, scheme: scheme)
            guard empty else { return }
            context.fill(Path(ellipseIn: CGRect(x: -3.2, y: -3.2, width: 6.4, height: 6.4)), with: .color(Ink.emptyHole))
            context.stroke(Path(ellipseIn: CGRect(x: -4.6, y: -4.6, width: 9.2, height: 9.2)), with: .color(Ink.emptyRim), lineWidth: 0.6)
        }
        .frame(width: 24, height: 24)
        .offset(x: Rig.micBase.x - 12, y: Rig.micBase.y - 12)
    }
}

/// The plug end-on in its jack, `lift` 0…1 of the way out toward the pointer.
private struct PlugHome: View, Animatable {
    let seat: LoosePlug.Seat
    var lift: Double
    /// Lifted, it is so far out and so much larger.
    private static let rise = 1.5, growth = 0.07

    var animatableData: Double {
        get { lift }
        set { lift = newValue }
    }

    var body: some View {
        Canvas { context, _ in
            context.translateBy(x: Rig.micBase.x, y: Rig.micBase.y)
            context.fill(Path(ellipseIn: CGRect(x: -7, y: -3, width: 14, height: 12)), with: .color(Ink.liftShade.opacity(lift)))
            context.translateBy(x: seat.offset.width, y: seat.offset.height - Self.rise * lift)
            let scale = seat.scale * (1 + Self.growth * lift)
            context.scaleBy(x: scale, y: scale)
            RigJacks.plug(context)
        }
        .frame(width: 960, height: 600)
    }
}

/// The plug seen from its side. Drawn once: moved, it is turned about its boot's end and offset.
private struct PlugSide: View {
    private static let size = CGSize(width: 52, height: 28)
    /// The end of its boot in the drawing.
    static let boot = CGPoint(x: 5, y: 14)
    static let anchor = UnitPoint(x: boot.x / size.width, y: boot.y / size.height)

    var body: some View {
        Canvas { context, _ in
            context.translateBy(x: Self.boot.x, y: Self.boot.y)
            Self.side(context)
        }
        .frame(width: Self.size.width, height: Self.size.height)
    }

    /// The plug from its side, its tip to the right, the end of its boot at 0, 0: boot, collar, pin with its ring, tip.
    private static func side(_ context: GraphicsContext) {
        func metal(_ half: CGFloat) -> GraphicsContext.Shading {
            .linearGradient(Gradient(stops: [.init(color: Ink.nut0, location: 0), .init(color: Ink.nut1, location: 0.5), .init(color: Ink.nut2, location: 1)]),
                            startPoint: CGPoint(x: 0, y: -half), endPoint: CGPoint(x: 0, y: half))
        }
        // The boards blur the plug's shadows, which their WebKit leaves out, as on the cables.
        context.fill(Path(ellipseIn: CGRect(x: -3, y: 6, width: 34, height: 6)), with: .color(Ink.jackShade))
        var boot = Path()
        boot.move(to: CGPoint(x: 0, y: -3.4))
        boot.addLine(to: CGPoint(x: 19, y: -5))
        boot.addQuadCurve(to: CGPoint(x: 21, y: -3), control: CGPoint(x: 21, y: -5))
        boot.addLine(to: CGPoint(x: 21, y: 3))
        boot.addQuadCurve(to: CGPoint(x: 19, y: 5), control: CGPoint(x: 21, y: 5))
        boot.addLine(to: CGPoint(x: 0, y: 3.4))
        boot.closeSubpath()
        context.fill(boot, with: .linearGradient(Gradient(stops: [.init(color: Ink.rubber0, location: 0), .init(color: Ink.rubber1, location: 0.4),
                                                                  .init(color: Ink.bootFoot, location: 1)]),
                                                 startPoint: CGPoint(x: 0, y: -5), endPoint: CGPoint(x: 0, y: 5)))
        for x in [6.0, 9, 12, 15] {
            context.stroke(Path { $0.addLines([CGPoint(x: x, y: -4), CGPoint(x: x, y: 4)]) }, with: .color(Ink.rib), lineWidth: 0.7)
        }
        let collar = Path(roundedRect: CGRect(x: 21, y: -4.6, width: 11, height: 9.2), cornerRadius: 1)
        context.fill(collar, with: metal(4.6))
        context.stroke(collar, with: .color(Ink.plugEdge), lineWidth: 0.4)
        context.fill(Path(CGRect(x: 32, y: -2.4, width: 9, height: 4.8)), with: metal(2.4))
        context.fill(Path(CGRect(x: 37, y: -2.4, width: 0.8, height: 4.8)), with: .color(Ink.rubber2))
        var tip = Path()
        tip.move(to: CGPoint(x: 41, y: -2.4))
        tip.addLine(to: CGPoint(x: 43.5, y: -1))
        tip.addQuadCurve(to: CGPoint(x: 43.5, y: 1), control: CGPoint(x: 44.4, y: 0))
        tip.addLine(to: CGPoint(x: 41, y: 2.4))
        tip.closeSubpath()
        context.fill(tip, with: metal(2.4))
    }
}

/// What the pointer meets: an open hand over the plug, a closed one while it holds it. In the picture's space, `Rig.space`.
struct PlugHandle: View {
    @Binding var plug: LoosePlug
    @Binding var lifted: Bool
    /// The plug plays a move: `now` runs.
    @Binding var moving: Bool
    let now: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.appearsActive) private var active
    /// Falls back by itself, also when the system takes the drag away.
    @GestureState private var down = false

    var body: some View {
        let area = plug.area(now)
        Color.clear
            .contentShape(.rect)
            .onHover { lifted = $0 }
            // The exit can go unseen when the app is switched away.
            .onChange(of: active) { lifted = false }
            .pointerStyle(plug.pressed ? .grabActive : .grabIdle)
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named(Rig.space))
                .updating($down) { _, down, _ in down = true }
                .onChanged { drag in
                    change { $0.drag(from: drag.startLocation, to: drag.location, now: $1) }
                    if plug.place == .held { lifted = false }
                }
                .onEnded { _ in letGo() })
            // A drag taken away has no end; one down and up in one update never shows as `down`.
            .onChange(of: down) { if !down { letGo() } }
            .frame(width: area.width, height: area.height)
            .offset(x: area.minX, y: area.minY)
    }

    private func letGo() { change { $0.release(now: $1) } }

    private func change(_ act: (inout LoosePlug, Double) -> Void) {
        let since = plug.since
        plug.calm = reduceMotion
        act(&plug, Date.now.timeIntervalSinceReferenceDate * 1000)
        if plug.since != since, !reduceMotion { moving = true }
    }
}

/// The boards' four frames, for snapshots: the plug led there as the pointer would.
enum PlugPose {
    static let hover = "V5-first-egg-hover"
    static let states = [hover, "V5-first-egg-drag", "V5-first-egg-unplugged", "V5-first-egg-replugged"]

    static func plug(_ state: String) -> LoosePlug? {
        guard let frame = states.firstIndex(of: state) else { return nil }
        var plug = LoosePlug(Rig.bench)
        let hand = CGPoint(x: 831, y: 401), out = CGPoint(x: 879, y: 444)
        if frame > 0 { plug.drag(from: hand, to: out, now: 0) }
        if frame == 2 { plug.release(now: 1000) }
        if frame == 3 {
            plug.drag(from: hand, to: hand, now: 1000)
            plug.release(now: 2000)
        }
        return plug
    }
}

private typealias Ink = Instrument.Onboarding.Rig
