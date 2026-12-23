// grid: boards
import AppKit
import SwiftUI
import TranscribeKit

/// Step 7's picture (`V5-first*`, drawn by the boards' pic_first.py and v5_p7.py): the level meter, the display, the summary printer
/// and the microphone on a lit desk, cabled together. A lamp says a part is set up (decision 28): the meter's LEVEL call audio, the
/// display's MIC the microphone, the Ready lamp in the glass the speech model, the printer's SUMMARY the summary model, whose page
/// then stands out of the slot (PrinterPicture.swift). As the step opens it powers up once along its cables (`PowerUp`); with Reduce
/// Motion, and in snapshots, it shows its end at once. One image with one label, never a control. Once it is up, the pointer can pull
/// the microphone's plug out of its base and put it back (CablePlug.swift).
struct ReadyPicture: View {
    let lamps: ReadyState.Lamps
    /// Beside the Ready lamp: `ReadyState.status`.
    let status: String
    let label: String
    /// Snapshots only: the plug as a board has it.
    var posed: LoosePlug?
    var posedLift = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.frozenAt) private var frozenAt
    /// When the step opened, while its power-up plays; nil: the still.
    @State private var opened: Date?
    /// The summary model came while the step shows, too late for the power-up's own light: when, and `printing` while its lamp and
    /// page play.
    @State private var summaryCame: Date?
    @State private var printing = false
    /// `lamps.summary` as `onChange` last saw it: until it has set the strike, the lamp stays dark, never lit for a frame before it.
    @State private var summarySeen: Bool?
    @State private var loose = LoosePlug(Rig.bench)
    @State private var lifted = false
    /// The plug plays a move; without one it stands at its end.
    @State private var moving = false

    var body: some View {
        let plug = posed ?? loose
        let summaryLit = lamps.summary && summarySeen != false
        TimelineView(.animation(paused: opened == nil && !moving && !printing)) { timeline in
            // Snapshots stand `frozenAt` ms after the step opens, or show the still.
            let ms = frozenAt ?? opened.map { timeline.date.timeIntervalSince($0) * 1000 } ?? .infinity
            let now = moving ? timeline.date.timeIntervalSinceReferenceDate * 1000 : .infinity
            let mic = plug.lamp(now)
            // Since the SUMMARY lamp struck: in the power-up, or as the model came, whichever is later.
            let summary = min(ms - PowerUp.summaryOn, printing ? summaryCame.map { timeline.date.timeIntervalSince($0) * 1000 } ?? .infinity : .infinity)
            ZStack(alignment: .topLeading) {
                RigStill()
                PrinterPage(out: summaryLit ? PowerUp.page(summary) : 0)
                Engravings()
                Needle(angle: lamps.level ? PowerUp.needle(ms) : 0)
                GlassFace(ms: ms, ready: lamps.ready, status: status)
                LitLamp(light: lamps.level ? PowerUp.lamp(ms, from: PowerUp.levelOn) : .dark).offset(x: Rig.levelLamp.x, y: Rig.levelLamp.y)
                LitLamp(light: !lamps.microphone ? .dark : ms < PowerUp.ends ? PowerUp.lamp(ms, from: PowerUp.micOn) : mic)
                    .offset(x: Rig.micLamp.x, y: Rig.micLamp.y)
                LitLamp(light: summaryLit ? PowerUp.lamp(summary, from: 0) : .dark).offset(x: Rig.summaryLamp.x, y: Rig.summaryLamp.y)
                RigMicrophone()
                if lamps.microphone { GrilleGlow(opacity: PowerUp.glow(ms) * mic.lit) }
                RigCables()
                MicCable(points: plug.cable(now))
                Signals(ms: ms, microphone: lamps.microphone, callAudio: lamps.level, summary: summaryLit && summaryCame == nil)
                RigJacks()
                BasePlug(plug: plug, now: now, lifted: posedLift || lifted)
            }
            .frame(width: 960, height: 600, alignment: .topLeading)
            .allowsHitTesting(false)
            .overlay(alignment: .topLeading) {
                // Nothing to pull while the power-up plays, or without a microphone.
                if opened == nil, lamps.microphone, Snapshot.followsPointer { PlugHandle(plug: $loose, lifted: $lifted, moving: $moving, now: now) }
            }
            .coordinateSpace(.named(Rig.space))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ReadyWords.label(plug: plug.place) ?? label)
        .accessibilityAddTraits(.isImage)
        .onAppear {
            summarySeen = lamps.summary
            if !reduceMotion, Snapshot.voice == nil { opened = .now }
        }
        // Once: after its last move the timeline stands.
        .task(id: opened) {
            guard opened != nil, (try? await Task.sleep(for: .milliseconds(Int(PowerUp.ends)))) != nil else { return }
            opened = nil
        }
        // The same for the plug's last move.
        .task(id: loose.since) {
            guard moving, (try? await Task.sleep(for: .milliseconds(Int(Rig.bench.times.longest + Move.settleSlack.delay)))) != nil else { return }
            moving = false
        }
        .task(id: summaryCame) {
            guard printing, (try? await Task.sleep(for: .milliseconds(Int(PowerUp.printed)))) != nil else { return }
            printing = false
        }
        .onChange(of: lamps.summary) {
            summarySeen = lamps.summary
            let inTime = opened.map { Date.now.timeIntervalSince($0) * 1000 < Move.summarySignal.delay } ?? false
            printing = lamps.summary && !inTime && !reduceMotion && Snapshot.voice == nil
            summaryCame = printing ? .now : nil
        }
        .onChange(of: lamps.microphone) { (loose, lifted, moving) = (LoosePlug(Rig.bench), false, false) }
    }
}

/// The rig's parts and cables, in the window's points, as the boards place them. Named, so the microphone's plug can leave its jack
/// (CablePlug.swift).
enum Rig {
    /// The picture's coordinate space.
    static let space = "rig"
    static let meter = CGRect(x: 36, y: 232, width: 168, height: 164)
    /// The meter's VU face, and the point its needle turns about, in the face.
    static let face = CGRect(x: 48, y: 244, width: 144, height: 88)
    static let pivot = CGPoint(x: 72, y: 104)
    static let display = CGRect(x: 222, y: 114, width: 380, height: 282)
    static let glass = CGRect(x: 244, y: 134, width: 336, height: 200)
    /// The summary printer: the slot on its top, the window its page shows in over the slot (the page's bottom edge stays in the slot),
    /// and the glass over its paper.
    static let printer = CGRect(x: 624, y: 232, width: 136, height: 164)
    static let slot = CGRect(x: 640, y: 243, width: 104, height: 6)
    static let page = CGRect(x: 646, y: 174, width: 92, height: 72)
    static let rollGlass = CGRect(x: 638, y: 262, width: 108, height: 62)
    /// The microphone image: the app icon's microphone, 300 pt, its own cord left out.
    static let microphone = CGRect(x: 700, y: 139, width: 300, height: 300)
    /// The grille, where it glows first.
    static let grille = CGRect(x: 816, y: 181, width: 68, height: 77)
    /// The lamps' top left corners (8 × 8).
    static let levelLamp = CGPoint(x: 180, y: 343)
    static let micLamp = CGPoint(x: 562, y: 370)
    static let readyLamp = CGPoint(x: 274, y: 244)
    static let summaryLamp = CGPoint(x: 736, y: 343)
    /// The jacks' centres: the meter's IN and OUT, the display's LINE IN, OUT and MIC, the printer's IN, and the one on the
    /// microphone's base.
    static let meterIn = CGPoint(x: 132, y: 383)
    static let meterOut = CGPoint(x: 176, y: 383)
    static let lineIn = CGPoint(x: 422, y: 378)
    static let displayOut = CGPoint(x: 472, y: 378)
    static let micIn = CGPoint(x: 522, y: 378)
    static let printerIn = CGPoint(x: 692, y: 383)
    static let micBase = CGPoint(x: 822, y: 389)

    /// Where a plug's cable leaves its boot, under the jack.
    static func drop(_ jack: CGPoint) -> CGPoint { CGPoint(x: jack.x, y: jack.y + LoosePlug.middle) }

    /// From the meter's IN off the left edge, to the Mac.
    static let toMac = cable(drop(meterIn), .init(x: 132, y: 435), .init(x: 102, y: 448), .init(x: 62, y: 450),
                             .init(x: 32, y: 451), .init(x: 20, y: 448), .init(x: -12, y: 452))
    /// From the meter's OUT to the display's LINE IN; the signal runs the other way.
    static let link = cable(drop(meterOut), .init(x: 176, y: 445), .init(x: 216, y: 458), .init(x: 299, y: 458),
                            .init(x: 362, y: 458), .init(x: 422, y: 440), drop(lineIn))
    /// From the display's OUT to the printer's IN.
    static let toPrinter = cable(drop(displayOut), .init(x: 472, y: 430), .init(x: 516, y: 436), .init(x: 582, y: 436),
                                 .init(x: 642, y: 436), .init(x: 692, y: 431), drop(printerIn))
    /// From the microphone's base to the display's MIC.
    static let micCable = cable(drop(micBase), .init(x: 822, y: 453), .init(x: 778, y: 474), .init(x: 700, y: 474),
                                .init(x: 602, y: 474), .init(x: 522, y: 458), drop(micIn))

    /// Two curves: start to middle, middle to end, each with its two control points.
    static func cable(_ start: CGPoint, _ c1: CGPoint, _ c2: CGPoint, _ middle: CGPoint, _ c3: CGPoint, _ c4: CGPoint, _ end: CGPoint) -> Path {
        var path = Path()
        path.move(to: start)
        path.addCurve(to: middle, control1: c1, control2: c2)
        path.addCurve(to: end, control1: c3, control2: c4)
        return path
    }
}

/// The power-up (`V5-first`'s BLUEPRINT), in ms after the step opens. The light starts in the microphone's grille, runs along its
/// cable into the display's MIC, wakes the display, goes on out of LINE IN into the meter and out of OUT into the printer, whose page
/// comes up, and out along the Mac's cable; then the speech model's Ready lamp, then Get Started. A part that is not set up never
/// lights, nor does the light run into it. Its times are `Move` tokens (Instrument.swift, drafts); here what they move and how far.
enum PowerUp {
    /// The lamps at the cables' ends light as the light arrives.
    static let micOn = Move.micSignal.delay + Move.micSignal.ms
    static let levelOn = Move.linkSignal.delay + Move.linkSignal.ms
    static let summaryOn = Move.summarySignal.delay + Move.summarySignal.ms
    /// The printer's part is over so long after its lamp struck.
    static let printed = Move.pageFeed.delay + Move.pageFeed.ms + Move.settleSlack.delay
    /// Get Started comes up so far, and a little after it the timeline stands.
    static let keyRise = 8.0
    static let ends = Move.getStartedIn.delay + Move.getStartedIn.ms + 100

    /// The glow strikes to `glowPeak`, then settles to `glowRest`.
    static let glowPeak = 0.9, glowRest = 0.5
    /// The needle kicks to `needleKick` degrees, then falls back to `needleHold`.
    static let needleKick = 82.0, needleHold = 66.0

    static func glow(_ ms: Double) -> Double {
        let strike = Move.glowStrike, settle = Move.glowSettle
        guard ms > settle.delay else { return glowPeak * strike.curve.progress(at: ms, duration: strike.ms, delay: strike.delay) }
        return glowPeak - (glowPeak - glowRest) * settle.curve.progress(at: ms, duration: settle.ms, delay: settle.delay)
    }

    static func lamp(_ ms: Double, from on: Double) -> LampLight { ms < on ? .dark : .at(ms - on, on: true) }

    /// How far the printer's page is out, 0…1, so long after the SUMMARY lamp struck.
    static func page(_ ms: Double) -> Double { Move.pageFeed.curve.progress(at: ms, duration: Move.pageFeed.ms, delay: Move.pageFeed.delay) }

    /// A text in, by its move.
    static func textIn(_ ms: Double, _ move: Move) -> Double { move.curve.progress(at: ms, duration: move.ms, delay: move.delay) }

    /// The VU needle kicks with the first signal, peaks, and falls back to rest: degrees, clockwise.
    static func needle(_ ms: Double) -> Double {
        let (kick, fall, home) = (Move.needleKick, Move.needleFall, Move.needleHome)
        let at = ms - levelOn
        if at < kick.ms { return needleKick * kick.curve.progress(at: at, duration: kick.ms) }
        if at < kick.ms + fall.ms { return needleKick - (needleKick - needleHold) * fall.curve.progress(at: at - kick.ms, duration: fall.ms) }
        return needleHold * (1 - home.curve.progress(at: at - kick.ms - fall.ms, duration: home.ms))
    }

    /// How far a glass dot has woken, 0…1; `far` 0 at the centre, 1 at the ends.
    static func dot(_ ms: Double, far: Double) -> Double {
        let (first, last) = (Move.glassDots, Move.glassDotsLast)
        return first.curve.progress(at: ms - (last.delay - first.delay) * pow(far, 0.7), duration: first.ms, delay: first.delay)
    }

    /// Where the light is along a cable, 0…1 of its length: nil before and after.
    static func signal(_ ms: Double, _ move: Move) -> Double? {
        let at = (ms - move.delay) / move.ms
        return at >= 0 && at <= 1 ? at : nil
    }
}

// MARK: The still parts

/// The desk, the meter, the display and the printer, drawn once: what the power-up never changes.
private struct RigStill: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Canvas { context, _ in
            context.fill(Path(CGRect(x: 0, y: 0, width: 960, height: 600)), with: Paints.desk, in: CGRect(x: 0, y: 0, width: 960, height: 600))
            for (x, width, y) in [(26.0, 188.0, 388.0), (208, 408, 388), (616, 152, 388), (786, 128, 390)] {
                let box = CGRect(x: x, y: y, width: width, height: 22)
                context.fill(Path(ellipseIn: box), with: Paints.floorShade, in: box)
            }
            meter(context)
            display(context)
            printer(context)
        }
        .frame(width: 960, height: 600)
    }

    private func meter(_ context: GraphicsContext) {
        Box(Rig.meter, 20).draw(context, Paints.unit, Paints.unitShades, scheme: scheme)
        vuFace(context)
        offLamp(context, at: Rig.levelLamp)
        seam(context, x: 48, y: 359, width: 144)
        knob(context, at: CGPoint(x: 63, y: 383))
        feet(context, [56, 162])
    }

    private func display(_ context: GraphicsContext) {
        Box(Rig.display, 20).draw(context, Paints.unit, Paints.unitShades, scheme: scheme)
        for (x, y, turn) in [(235.0, 127.0, 28.0), (589, 127, -52), (235, 383, 74), (589, 383, 12)] { screw(context, at: CGPoint(x: x, y: y), turn: turn) }
        glass(context, Rig.glass)
        // The glass's Ready lamp, dimmed: lit over it when the speech model is ready.
        context.drawLayer { dim in
            dim.opacity = 0.55
            Box(CGRect(origin: Rig.readyLamp, size: CGSize(width: 8, height: 8)), 4).draw(dim, Paints.glassLampOff, Shades(.box(0, 0, 0, 2, Ink.glassRing)), scheme: scheme)
        }
        seam(context, x: 234, y: 350, width: 356)
        for bar in 0..<6 {
            Box(CGRect(x: 354 + 8 * CGFloat(bar), y: 364, width: 3, height: 16), 1.5).draw(context, Paints.vent, Paints.ventShades, scheme: scheme)
        }
        offLamp(context, at: Rig.micLamp)
        feet(context, [242, 560])
    }

    /// The summary printer: its slot, the paper roll behind glass, the lamp. Its page is `PrinterPage`, drawn over it.
    private func printer(_ context: GraphicsContext) {
        Box(Rig.printer, 20).draw(context, Paints.unit, Paints.unitShades, scheme: scheme)
        Box(Rig.slot, 3).draw(context, Paints.slot, Paints.slotShades, scheme: scheme)
        glass(context, Rig.rollGlass) { inside in
            PaperRoll.draw(inside, in: CGRect(x: Rig.rollGlass.minX + 12, y: Rig.rollGlass.minY + 15, width: 84, height: 30))
            sheen(inside, Rig.rollGlass, Box(Rig.rollGlass, 12).corners)
        }
        offLamp(context, at: Rig.summaryLamp)
        seam(context, x: 636, y: 359, width: 112)
        feet(context, [644, 718])
    }

    /// A glass cut into a unit, what is `behind` it inside.
    private func glass(_ context: GraphicsContext, _ rect: CGRect, behind: (GraphicsContext) -> Void = { _ in }) {
        let glass = Box(rect, 12)
        context.outside(Paints.glassShades[scheme]) { glass.path(grown: $0) }
        context.drawLayer { inside in
            inside.clip(to: glass.path())
            inside.fill(glass.path(), with: Paints.glass, in: rect)
            // The glass's perforation: a dark hole every 8 pt with a faint lit rim.
            for y in stride(from: rect.minY + 4, to: rect.maxY + 2.3, by: 8) {
                for x in stride(from: rect.minX + 4, to: rect.maxX + 2.3, by: 8) {
                    inside.fill(Path(ellipseIn: CGRect(x: x - 2.3, y: y - 2.3, width: 4.6, height: 4.6)),
                                with: .radialGradient(Paints.hole, center: CGPoint(x: x, y: y), startRadius: 0, endRadius: 2.3))
                }
            }
            inside.insets(Paints.glassShades[scheme], in: rect, corners: glass.corners)
            behind(inside)
        }
    }

    /// The VU face: its scale, red from 0 up, and the dome over the needle's pivot. The needle is `Needle`, drawn over it.
    private func vuFace(_ context: GraphicsContext) {
        let face = Box(Rig.face, 10)
        context.outside(Paints.faceShades[scheme]) { face.path(grown: $0) }
        context.drawLayer { dial in
            dial.clip(to: face.path())
            dial.fill(Path(Rig.face), with: .linearGradient(Paints.dial, startPoint: CGPoint(x: 0, y: Rig.face.minY), endPoint: CGPoint(x: 0, y: Rig.face.minY + 92)))
            dial.translateBy(x: Rig.face.minX, y: Rig.face.minY)
            VUScale.draw(dial)
            dial.translateBy(x: -Rig.face.minX, y: -Rig.face.minY)
            dial.insets([.inset(0, 3, 6, 0, Ink.faceShade)], in: Rig.face, corners: Corners(all: 0))
            sheen(dial, Rig.face, face.corners)
        }
    }

    private func offLamp(_ context: GraphicsContext, at place: CGPoint) {
        Box(CGRect(origin: place, size: CGSize(width: 8, height: 8)), 4).draw(context, Paints.lampOff, Paints.lampOffShades, scheme: scheme)
    }

    /// An engraved line across a unit: the cut, and the light under it.
    private func seam(_ context: GraphicsContext, x: CGFloat, y: CGFloat, width: CGFloat) {
        context.fill(Path(CGRect(x: x, y: y, width: width, height: 1)), with: .color(Instrument.Onboarding.cutDark))
        context.fill(Path(CGRect(x: x, y: y + 1, width: width, height: 1)), with: .color(Instrument.Onboarding.cutLight))
    }

    private func feet(_ context: GraphicsContext, _ lefts: [CGFloat]) {
        for x in lefts {
            let foot = CGRect(x: x, y: 400, width: 22, height: 5)
            context.fill(UnevenRoundedRectangle(bottomLeadingRadius: 3, bottomTrailingRadius: 3).path(in: foot),
                         with: .linearGradient(Paints.foot, startPoint: CGPoint(x: 0, y: foot.minY), endPoint: CGPoint(x: 0, y: foot.maxY)))
        }
    }

    private func screw(_ context: GraphicsContext, at centre: CGPoint, turn: Double) {
        var screw = context
        screw.translateBy(x: centre.x, y: centre.y)
        screw.fill(Path(ellipseIn: CGRect(x: -4, y: -3.5, width: 8, height: 8)), with: .color(Ink.screwShade))
        screw.fill(Path(ellipseIn: CGRect(x: -3.6, y: -3.6, width: 7.2, height: 7.2)),
                   with: .radialGradient(Paints.metal, center: CGPoint(x: -3.6 + 0.35 * 7.2, y: -3.6 + 0.3 * 7.2), startRadius: 0, endRadius: 0.8 * 7.2))
        screw.rotate(by: .degrees(turn))
        screw.fill(Path(roundedRect: CGRect(x: -2.8, y: -0.55, width: 5.6, height: 1.1), cornerRadius: 0.5), with: .color(Ink.screwSlot))
    }

    /// The GAIN knob: a toothed black ring, a metal cap and its mark.
    private func knob(_ context: GraphicsContext, at centre: CGPoint) {
        let r: CGFloat = 12
        var knob = context
        knob.translateBy(x: centre.x, y: centre.y)
        knob.drawLayer { shade in
            shade.addFilter(.blur(radius: 1.5))
            shade.fill(Path(ellipseIn: CGRect(x: -(r + 1), y: r * 0.55 - r * 0.8, width: 2 * (r + 1), height: 1.6 * r)), with: .color(Ink.knobShade))
        }
        knob.fill(Path(ellipseIn: CGRect(x: -r, y: -r, width: 2 * r, height: 2 * r)), with: .color(Ink.knob))
        for tooth in 0..<36 {
            let turn = 2 * Double.pi * Double(tooth) / 36
            var line = Path()
            line.move(to: CGPoint(x: r * cos(turn), y: r * sin(turn)))
            line.addLine(to: CGPoint(x: (r - 2.2) * cos(turn), y: (r - 2.2) * sin(turn)))
            knob.stroke(line, with: .color(Ink.knobTooth), lineWidth: 0.8)
        }
        let cap = CGRect(x: -(r - 2.6), y: -(r - 2.6), width: 2 * (r - 2.6), height: 2 * (r - 2.6))
        knob.fill(Path(ellipseIn: cap), with: .radialGradient(Paints.cap, center: CGPoint(x: cap.minX + 0.4 * cap.width, y: cap.minY + 0.3 * cap.height),
                                                               startRadius: 0, endRadius: 0.75 * cap.width))
        knob.stroke(Path(ellipseIn: cap), with: .color(Ink.capEdge), lineWidth: 0.5)
        knob.stroke(Path(ellipseIn: CGRect(x: -(r - 5), y: -(r - 5), width: 2 * (r - 5), height: 2 * (r - 5))), with: .color(Ink.capRing), lineWidth: 0.6)
        knob.rotate(by: .degrees(-38))
        var mark = Path()
        mark.move(to: CGPoint(x: 0, y: -(r - 3.6)))
        mark.addLine(to: CGPoint(x: 0, y: -(r - 8)))
        knob.stroke(mark, with: .color(Ink.knobMark), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
    }
}

/// The light on a glass from the top left (`.fp-sheen`), and on its top edge; clipped to it already.
private func sheen(_ context: GraphicsContext, _ box: CGRect, _ corners: Corners) {
    // CSS's 158deg: the gradient's line through the middle, as long as the box seen along it.
    let turn = 158.0 * Double.pi / 180, along = CGPoint(x: sin(turn), y: -cos(turn))
    let half = (abs(box.width * along.x) + abs(box.height * along.y)) / 2
    context.fill(Path(box), with: .linearGradient(Paints.sheen, startPoint: CGPoint(x: box.midX - along.x * half, y: box.midY - along.y * half),
                                                  endPoint: CGPoint(x: box.midX + along.x * half, y: box.midY + along.y * half)))
    context.fill(Path(box), with: .linearGradient(Paints.sheenTop, startPoint: CGPoint(x: 0, y: box.minY), endPoint: CGPoint(x: 0, y: box.minY + 6)))
    context.insets([.inset(0, 1, 0, 0, Ink.sheenEdge)], in: box, corners: corners)
}

/// The VU meter's printed scale, in the face's points: the arc, red from 0 up, ticks, numbers and VU.
private enum VUScale {
    static let radius: CGFloat = 60
    /// The scale's marks: decibels, and where each stands, 0…1 of the needle's swing.
    static let marks: [(decibels: Int, at: Double)] = [(-20, 0), (-10, 0.24), (-7, 0.36), (-5, 0.46), (-3, 0.58), (-2, 0.65), (-1, 0.72),
                                                       (0, 0.80), (1, 0.87), (2, 0.935), (3, 1.0)]

    static func angle(_ at: Double) -> Angle { .degrees(-(142 - 104 * at)) }
    static func point(_ at: Double, _ r: CGFloat) -> CGPoint {
        let turn = angle(at).radians
        return CGPoint(x: Rig.pivot.x + r * cos(turn), y: Rig.pivot.y + r * sin(turn))
    }

    static func draw(_ context: GraphicsContext) {
        var arc = Path()
        arc.addArc(center: Rig.pivot, radius: radius, startAngle: angle(0), endAngle: angle(0.8), clockwise: false)
        context.stroke(arc, with: .color(Ink.print), lineWidth: 0.9)
        var red = Path()
        red.addArc(center: Rig.pivot, radius: radius, startAngle: angle(0.8), endAngle: angle(1), clockwise: false)
        red.addLine(to: point(1, radius + 4))
        red.addArc(center: Rig.pivot, radius: radius + 4, startAngle: angle(1), endAngle: angle(0.8), clockwise: true)
        red.closeSubpath()
        context.fill(red, with: .color(Ink.printRed))
        for mark in marks {
            let color = mark.decibels > 0 ? Ink.printRed : Ink.print
            context.stroke(line(point(mark.at, radius), point(mark.at, radius + 7)), with: .color(color), lineWidth: 1.1)
            let place = point(mark.at, radius + 13)
            let words = mark.decibels > 0 ? "+\(mark.decibels)" : mark.decibels < 0 ? "\u{2212}\(-mark.decibels)" : "0"
            printed(context, words, at: CGPoint(x: place.x, y: place.y + 2.6), size: 6.6, weight: mark.decibels == 0 ? 700 : 500, color: color)
        }
        for (one, next) in zip(marks, marks.dropFirst()) {
            let at = (one.at + next.at) / 2
            context.stroke(line(point(at, radius), point(at, radius + 3.5)), with: .color(at > 0.8 ? Ink.printRed : Ink.print), lineWidth: 0.6)
        }
        for at in [0, 0.58, 0.8] { context.stroke(line(point(at, radius - 2), point(at, radius - 5)), with: .color(Ink.print), lineWidth: 0.6) }
        printed(context, "VU", at: CGPoint(x: 72, y: 72), size: 11, weight: 700, color: Ink.print, tracking: 0.44)
        var dome = Path()
        dome.addArc(center: CGPoint(x: 72, y: 88), radius: 16, startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false,
                    transform: CGAffineTransform(translationX: 72, y: 88).scaledBy(x: 1, y: 9 / 16).translatedBy(x: -72, y: -88))
        dome.closeSubpath()
        context.fill(dome, with: .color(Ink.dome))
        var rim = Path()
        rim.addArc(center: CGPoint(x: 72, y: 87.5), radius: 15, startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false,
                   transform: CGAffineTransform(translationX: 72, y: 87.5).scaledBy(x: 1, y: 8.4 / 15).translatedBy(x: -72, y: -87.5))
        context.stroke(rim, with: .color(Ink.domeRim), lineWidth: 0.8)
    }

    private static func line(_ from: CGPoint, _ to: CGPoint) -> Path {
        var line = Path()
        line.move(to: from)
        line.addLine(to: to)
        return line
    }

    /// SVG's text: centred on `at`, its baseline there.
    private static func printed(_ context: GraphicsContext, _ words: String, at: CGPoint, size: CGFloat, weight: Int, color: Color, tracking: CGFloat = 0) {
        let style = TypeStyle(size: size, line: size, weight: weight, tracking: tracking)
        let text = context.resolve(Text(words).font(style.font).tracking(tracking).foregroundStyle(color))
        let measured = text.measure(in: CGSize(width: 100, height: 40))
        let baseline = text.firstBaseline(in: measured)
        context.draw(text, in: CGRect(x: at.x - measured.width / 2, y: at.y - baseline, width: measured.width, height: measured.height))
    }
}

/// The units' engraved words (`.fp-engr`), as the layout file knows them.
private struct Engravings: View {
    var body: some View {
        ZStack(alignment: .topLeading) {
            engraved("Level", .big).offset(x: 52, y: 342)
            engraved("Gain", .small).offset(x: 78, y: 380)
            over(Rig.meterIn, "In")
            over(Rig.meterOut, "Out")
            engraved("Transcript", .name).offset(x: 250, y: 368)
            over(Rig.lineIn, "Line in", up: 19)
            over(Rig.displayOut, "Out", up: 19)
            over(Rig.micIn, "Mic", up: 19)
            engraved("Summary", .big).offset(x: 640, y: 342)
            over(Rig.printerIn, "In")
        }
    }

    /// A jack's word, centred over it, its line so far above the jack's middle.
    private func over(_ jack: CGPoint, _ words: String, up: CGFloat = 18) -> some View {
        engraved(words, .small).frame(width: 48).offset(x: jack.x - 24, y: jack.y - up)
    }

    private enum Size { case big, small, name }

    private func engraved(_ words: String, _ size: Size) -> some View {
        let style: TypeStyle = switch size {
        case .big: TypeStyle.Onboarding.engraved
        case .small: TypeStyle.Onboarding.engravedSmall
        case .name: TypeStyle.Onboarding.engravedName
        }
        return Text(words.uppercased())
            .typeset(words, style, Instrument.ink2)
            .fixedSize()
            .shadow(color: Instrument.engraved, radius: 0, y: 1)
    }
}

/// The VU needle, turned `angle` degrees from rest, under the face's glass.
private struct Needle: View {
    let angle: Double

    var body: some View {
        Canvas { context, _ in
            context.translateBy(x: Rig.pivot.x, y: Rig.pivot.y)
            context.rotate(by: .degrees(angle))
            context.translateBy(x: -Rig.pivot.x, y: -Rig.pivot.y)
            var needle = Path()
            needle.move(to: Rig.pivot)
            needle.addLine(to: VUScale.point(-0.06, VUScale.radius + 4))
            context.stroke(needle.offsetBy(dx: 1.5, dy: 2), with: .color(Ink.needleShade), lineWidth: 1.6)
            context.stroke(needle, with: .color(Ink.needle), style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
        }
        .frame(width: Rig.face.width, height: Rig.face.height)
        .clipShape(.rect(cornerRadius: 10))
        .offset(x: Rig.face.minX, y: Rig.face.minY)
    }
}

/// What the display's glass shows: the idle trace of dots, the time, the Ready lamp and the speech model's state, under the glass's
/// sheen. The dots wake from the centre out, then the time comes in; the lamp lights and the state comes in with the speech model.
private struct GlassFace: View {
    let ms: Double
    let ready: Bool
    let status: String

    var body: some View {
        ZStack(alignment: .topLeading) {
            Canvas { context, _ in
                for x in stride(from: 20.0, to: 330, by: 8) {
                    let far = abs(x - 174) / 156
                    let wake = PowerUp.dot(ms, far: far)
                    guard wake > 0 else { continue }
                    let r = 1.6 * (0.4 + 0.6 * wake)
                    let dot = Path(ellipseIn: CGRect(x: x - r, y: 170 - r, width: 2 * r, height: 2 * r))
                    context.drawLayer { lit in
                        lit.opacity = (0.62 - 0.42 * far) * wake
                        lit.drawLayer { glow in
                            glow.addFilter(.blur(radius: 2))
                            glow.fill(dot, with: .color(Ink.dotGlow))
                        }
                        lit.fill(dot, with: .color(Instrument.Onboarding.voice))
                    }
                }
            }
            .frame(width: Rig.glass.width, height: Rig.glass.height)
            .offset(x: Rig.glass.minX, y: Rig.glass.minY)
            Typeset("0:00", TypeStyle.Onboarding.rigClock, Ink.glassInk)
                .fixedSize()
                .shadow(color: Ink.timeGlow, radius: 9)
                .opacity(PowerUp.textIn(ms, .rigClockIn))
                .offset(x: 270, y: 160)
            LitLamp(light: ready ? PowerUp.lamp(ms, from: Move.readyLamp.delay) : .dark, inGlass: true)
                .offset(x: Rig.readyLamp.x, y: Rig.readyLamp.y)
            Typeset(status, .sheetNote, ready ? Ink.glassInk : Ink.glassInkWaiting)
                .fixedSize()
                .opacity(PowerUp.textIn(ms, .readyWords))
                .offset(x: Rig.readyLamp.x + 17, y: 240)
            Canvas { context, _ in
                let box = CGRect(origin: .zero, size: Rig.glass.size)
                sheen(context, box, Corners(all: 12 / 0.7))
            }
            .frame(width: Rig.glass.width, height: Rig.glass.height)
            .clipShape(.rect(cornerRadius: 12))
            .offset(x: Rig.glass.minX, y: Rig.glass.minY)
        }
    }
}

/// A lit lamp over its dark one: the board's green LED with its glow, striking as `LampLight` says. In the glass, a darker ring.
private struct LitLamp: View {
    let light: LampLight
    var inGlass = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Canvas { context, _ in
            let lamp = Box(CGRect(x: 14, y: 14, width: 8, height: 8), 4)
            lamp.draw(context, Paints.lampLit, inGlass ? Paints.glassLampShades : Paints.lampLitShades, scheme: scheme)
        }
        .frame(width: 36, height: 36)
        .opacity(light.lit)
        .brightness(0.25 * light.flash)
        .offset(x: -14, y: -14)
    }
}

/// The app icon's microphone, lit, its cord left out: its base gets a jack instead (`RigJacks`), and its post and base are drawn again
/// over where the cord crossed them.
private struct RigMicrophone: View {
    @Environment(\.colorScheme) private var scheme
    /// The icon's own space, 1024 a side, and its drawing's place in it.
    private static let icon: CGFloat = 1024

    var body: some View {
        ZStack(alignment: .topLeading) {
            IconMicrophone()
            .mask {
                Canvas { context, _ in
                    context.fill(Path(CGRect(origin: .zero, size: Rig.microphone.size)), with: .color(.black))
                    var drawing = Self.drawing(context)
                    drawing.blendMode = .clear
                    let cord = Self.cord
                    for path in [cord, cord.offsetBy(dx: 0, dy: 7)] {
                        drawing.stroke(path, with: .color(.black), style: StrokeStyle(lineWidth: 13, lineCap: .round))
                    }
                    // The board's mask (444 to 472) keeps the barrel's bottom edge, which WebKit draws a little under 444.
                    drawing.fill(Path(CGRect(x: 260, y: 445, width: 40, height: 27)), with: .color(.black))
                    drawing.blendMode = .normal
                    drawing.stroke(Self.yoke, with: .color(.black), style: StrokeStyle(lineWidth: 14, lineJoin: .round))
                }
            }
            Canvas { context, _ in
                let base = Self.drawing(context)
                let body = CGRect(x: 120, y: 602, width: 320, height: 70)
                base.fill(Path(roundedRect: body, cornerRadius: 34),
                          with: .linearGradient(Paints.micBody[scheme], startPoint: CGPoint(x: 0, y: body.minY), endPoint: CGPoint(x: 0, y: body.maxY)))
                let rim = Path(roundedRect: body.insetBy(dx: 0.5, dy: 0.5), cornerRadius: 33.5)
                base.stroke(rim, with: .color(Ink.micBaseEdge), lineWidth: 1)
                base.stroke(rim, with: .color(Ink.micBaseLight), lineWidth: 1)
                for x in [136.0, 424] {
                    base.fill(Path(ellipseIn: CGRect(x: x - 5, y: 629, width: 10, height: 10)),
                              with: .linearGradient(Paints.micScrew[scheme], startPoint: CGPoint(x: 0, y: 629), endPoint: CGPoint(x: 0, y: 639)))
                    var slot = base
                    slot.translateBy(x: x, y: 634)
                    slot.rotate(by: .degrees(38))
                    slot.fill(Path(CGRect(x: -3.5, y: -0.5, width: 7, height: 1)), with: .color(Instrument.micScrewSlot))
                }
                base.fill(Path(CGRect(x: 271, y: 505, width: 18, height: 143)),
                          with: .linearGradient(Paints.micPost[scheme], startPoint: CGPoint(x: 271, y: 0), endPoint: CGPoint(x: 289, y: 0)))
            }
        }
        .frame(width: Rig.microphone.width, height: Rig.microphone.height)
        .offset(x: Rig.microphone.minX, y: Rig.microphone.minY)
    }

    /// The icon's drawing space in the 300 pt picture: translate(176 87) scale(1.2) of the 1024 icon.
    private static func drawing(_ context: GraphicsContext) -> GraphicsContext {
        var drawing = context
        drawing.scaleBy(x: Rig.microphone.width / icon, y: Rig.microphone.height / icon)
        drawing.translateBy(x: 176, y: 87)
        drawing.scaleBy(x: 1.2, y: 1.2)
        return drawing
    }

    /// The icon's cord, from the plug under the body down to the base, and the yoke it crosses, which stays.
    private static let cord: Path = {
        var path = Path()
        path.move(to: CGPoint(x: 280, y: 464))
        path.addCurve(to: CGPoint(x: 200, y: 640), control1: CGPoint(x: 280, y: 560), control2: CGPoint(x: 206, y: 500))
        return path
    }()
    private static let yoke: Path = {
        var path = Path()
        path.move(to: CGPoint(x: 142.5, y: 283))
        path.addLine(to: CGPoint(x: 142.5, y: 360))
        path.addArc(center: CGPoint(x: 280, y: 360), radius: 137.5, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: true)
        path.addLine(to: CGPoint(x: 417.5, y: 283))
        return path
    }()
}

/// The grille's faint warm glow (decision 29): never coral.
private struct GrilleGlow: View {
    let opacity: Double

    var body: some View {
        Canvas { context, size in
            let box = CGRect(origin: .zero, size: size)
            context.fill(UnevenRoundedRectangle(topLeadingRadius: 34, bottomLeadingRadius: 3, bottomTrailingRadius: 3, topTrailingRadius: 34).path(in: box),
                         with: Paints.glow, in: box)
        }
        .frame(width: Rig.grille.width, height: Rig.grille.height)
        .opacity(opacity)
        .blendMode(.screen)
        .offset(x: Rig.grille.minX, y: Rig.grille.minY)
    }
}

/// The cables that stay in their jacks; the microphone's is `MicCable`.
struct RigCables: View {
    var body: some View {
        Canvas { context, _ in
            for cable in [Rig.toMac, Rig.link, Rig.toPrinter] { Self.draw(context, cable) }
        }
        .frame(width: 960, height: 600)
    }

    /// A cable: a soft shadow on the desk, the rubber and its light edge.
    static func draw(_ context: GraphicsContext, _ cable: Path) {
        func stroke(_ path: Path, _ color: Color, _ width: CGFloat) {
            context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
        }
        // The board blurs it 3 pt, which its WebKit leaves out on a cable: the board's picture is the truth.
        stroke(cable.offsetBy(dx: 0, dy: 5), Ink.cableShade, 7)
        stroke(cable, Ink.cable, 6)
        stroke(cable.offsetBy(dx: -1, dy: -1.4), Ink.cableLight, 1.4)
    }
}

/// The light along each cable in the way the signal goes (`Move.signal`): microphone to display, display to meter and printer,
/// meter to the Mac.
private struct Signals: View {
    let ms: Double
    let microphone: Bool
    let callAudio: Bool
    let summary: Bool

    var body: some View {
        Canvas { context, _ in
            let runs: [(on: Bool, Path, Move, backwards: Bool)] = [
                (microphone, Rig.micCable, .micSignal, false), (callAudio, Rig.link, .linkSignal, true),
                (summary, Rig.toPrinter, .summarySignal, false), (callAudio, Rig.toMac, .macSignal, false)]
            for (on, cable, start, backwards) in runs {
                guard on, let at = PowerUp.signal(ms, start) else { continue }
                // A dash 14 % of the cable long, from before its start to past its end.
                let head = backwards ? 1 - at * 1.14 : at * 1.14
                let from = backwards ? head : head - 0.14, to = backwards ? head + 0.14 : head
                context.stroke(cable.trimmedPath(from: max(0, from), to: min(1, to)).offsetBy(dx: -1, dy: -1.4), with: .color(Ink.signal),
                               style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
            }
        }
        .frame(width: 960, height: 600)
    }
}

/// The plugs that stay home in their jacks: the meter's two, the display's three and the printer's. The microphone's base has `BasePlug`.
struct RigJacks: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Canvas { context, _ in
            for jack in [Rig.meterIn, Rig.meterOut, Rig.lineIn, Rig.displayOut, Rig.micIn, Rig.printerIn] {
                var at = context
                at.translateBy(x: jack.x, y: jack.y)
                Self.nut(at, scheme: scheme)
                Self.plug(at)
            }
        }
        .frame(width: 960, height: 600)
    }

    /// A jack's nut and its dark socket, at the jack's centre.
    static func nut(_ context: GraphicsContext, scheme: ColorScheme) {
        context.fill(Path(ellipseIn: CGRect(x: -10, y: -9, width: 20, height: 20)), with: .color(Ink.jackShade))
        var nut = Path()
        nut.addLines([CGPoint(x: 0, y: -9.5), CGPoint(x: 8.2, y: -4.75), CGPoint(x: 8.2, y: 4.75), CGPoint(x: 0, y: 9.5),
                      CGPoint(x: -8.2, y: 4.75), CGPoint(x: -8.2, y: -4.75)])
        nut.closeSubpath()
        context.fill(nut, with: .linearGradient(Paints.nut[scheme], startPoint: CGPoint(x: 0, y: -9.5), endPoint: CGPoint(x: 0, y: 9.5)))
        context.stroke(nut, with: .color(Ink.nutEdge), lineWidth: 0.5)
        context.fill(Path(ellipseIn: CGRect(x: -6.6, y: -6.6, width: 13.2, height: 13.2)), with: .color(Ink.socket))
    }

    /// A plug pushed home: the barrel end-on, its boot bending down to the desk. At the jack's centre.
    static func plug(_ context: GraphicsContext) {
        var boot = Path()
        boot.move(to: CGPoint(x: -5, y: 2))
        boot.addLine(to: CGPoint(x: -4.2, y: 22))
        boot.addQuadCurve(to: CGPoint(x: 4.2, y: 22), control: CGPoint(x: 0, y: 24.5))
        boot.addLine(to: CGPoint(x: 5, y: 2))
        boot.closeSubpath()
        context.fill(boot, with: .linearGradient(Paints.boot, startPoint: CGPoint(x: -5, y: 0), endPoint: CGPoint(x: 5, y: 0)))
        for y in [10.0, 13, 16, 19] {
            var rib = Path()
            rib.move(to: CGPoint(x: -4.6, y: y))
            rib.addLine(to: CGPoint(x: 4.6, y: y))
            context.stroke(rib, with: .color(Ink.rib), lineWidth: 0.7)
        }
        let end = Path(ellipseIn: CGRect(x: -5.6, y: -5.6, width: 11.2, height: 11.2))
        context.fill(end, with: .radialGradient(Paints.rubber, center: CGPoint(x: -5.6 + 0.38 * 11.2, y: -5.6 + 0.32 * 11.2), startRadius: 0, endRadius: 0.8 * 11.2))
        context.stroke(end, with: .color(Ink.knurl), style: StrokeStyle(lineWidth: 0.7, dash: [0.7, 0.9]))
        let pin = Path(ellipseIn: CGRect(x: -2.1, y: -2.1, width: 4.2, height: 4.2))
        context.fill(pin, with: .color(Ink.pin))
        context.stroke(pin, with: .color(Ink.pinEdge), lineWidth: 0.5)
    }
}

// MARK: Drawing

/// A box of the picture with CSS's border-radius: its shadows round it, its fill, its shadows inside.
private struct Box {
    let rect: CGRect
    let radius: CGFloat

    init(_ rect: CGRect, _ radius: CGFloat) { (self.rect, self.radius) = (rect, radius) }

    /// For `insets`, which turns a corner at 0.7 of it.
    var corners: Corners { Corners(all: radius / 0.7) }

    /// Its shape `by` larger all round, as a CSS shadow's spread grows it.
    func path(grown by: CGFloat = 0) -> Path {
        RoundedRectangle(cornerRadius: max(0, radius + by), style: .circular).path(in: rect.insetBy(dx: -by, dy: -by))
    }

    func draw(_ context: GraphicsContext, _ fill: Layers, _ shades: Shades, scheme: ColorScheme) {
        // CSS's shadows never show under the box: a see-through fill (the vents) shows the unit through it.
        context.drawLayer { outside in
            outside.clip(to: path(), options: .inverse)
            outside.outside(shades[scheme]) { path(grown: $0) }
        }
        context.fill(path(), with: fill, in: rect)
        context.drawLayer { inside in
            inside.clip(to: path())
            inside.insets(shades[scheme], in: rect, corners: corners)
        }
    }
}

/// The picture's fills and shadows, from the boards' CSS.
private enum Paints {
    static let desk = Layers(
        light: [.ellipse(CGSize(width: 0.46, height: 0.34), relative: true, UnitPoint(x: 0.5, y: 0.52), [stop(Ink.deskLight, 0), stop(Ink.deskLight.opacity(0), 1)]),
                .ellipse(CGSize(width: 0.9, height: 0.8), relative: true, UnitPoint(x: 0.5, y: 0.44), [stop(Ink.deskEdge.opacity(0), 0.58), stop(Ink.deskEdge, 1)]),
                .paint(.down(stop(Ink.desk0, 0), stop(Ink.desk1, 330 / 600), stop(Ink.desk2, 396 / 600), stop(Ink.desk3, 430 / 600), stop(Ink.desk4, 1)))],
        dark: [.ellipse(CGSize(width: 0.46, height: 0.34), relative: true, UnitPoint(x: 0.5, y: 0.52), [stop(Ink.deskLight, 0), stop(Ink.deskLight.opacity(0), 1)]),
               .ellipse(CGSize(width: 0.9, height: 0.8), relative: true, UnitPoint(x: 0.5, y: 0.44), [stop(Ink.deskEdge.opacity(0), 0.55), stop(Ink.deskEdge, 1)]),
               .paint(.down(stop(Ink.desk0, 0), stop(Ink.desk1, 330 / 600), stop(Ink.desk2, 396 / 600), stop(Ink.desk3, 430 / 600), stop(Ink.desk4, 1)))])
    /// Under each unit, a soft oval on the desk.
    static let floorShade = Layers([.ellipse(CGSize(width: 0.5, height: 0.5), relative: true, UnitPoint(x: 0.5, y: 0.5),
                                             [stop(Ink.floorShade, 0), stop(Ink.floorShade.opacity(0), 1)])])
    /// A unit's brushed face: fine lines every 3 pt over the keys' face.
    static let unit = Layers(light: [.stripes(3, [stop(.clear, 0), stop(.clear, 2 / 3), stop(Ink.brush, 2 / 3), stop(Ink.brush, 1)]),
                                     .paint(Instrument.face.light)],
                             dark: [.stripes(3, [stop(.clear, 0), stop(.clear, 2 / 3), stop(Ink.brush, 2 / 3), stop(Ink.brush, 1)]),
                                    .paint(Instrument.face.dark)])
    static let unitShades = Shades(
        light: [.box(0, 0, 0, 0.5, Instrument.Onboarding.keyRim), .inset(0, 1.5, 0, 0, Ink.unitTop), .inset(0, -2, 3, 0, Ink.unitFoot), .box(0, 5, 0, 0, Instrument.Onboarding.keyWall),
                .box(0, 6, 1, 0, Ink.wallShade), .box(0, 22, 26, -12, Ink.unitDrop)],
        dark: [.box(0, 0, 0, 1, Instrument.Onboarding.keyRim), .inset(0, 1.5, 0, 0, Ink.unitTop), .inset(0, -2, 3, 0, Ink.unitFoot), .box(0, 5, 0, 0, Instrument.Onboarding.keyWall),
               .box(0, 6, 1, 0, Ink.wallShade), .box(0, 22, 26, -12, Ink.unitDrop)])
    static let faceShades = Shades(.box(0, 0, 0, 3, Ink.bezel), .box(0, 1, 0, 3, Instrument.Onboarding.cutLight))
    static let glass = Layers([.ellipse(CGSize(width: 0.8, height: 0.7), relative: true, UnitPoint(x: 0.4, y: 0.35), [stop(Ink.glass0, 0), stop(Ink.glass1, 1)])])
    static let glassShades = Shades(
        light: [.inset(0, 3, 8, 0, Ink.glassShade), .inset(0, 0, 0, 1, Ink.glassEdge), .box(0, 0, 0, 3, Ink.glassBezel), .box(0, 1, 0, 3, Instrument.Onboarding.cutLight)],
        dark: [.inset(0, 3, 8, 0, Ink.glassShade), .inset(0, 0, 0, 1, Ink.glassEdge), .box(0, 0, 0, 3, Ink.glassBezel), .box(0, 1, 0, 3, Instrument.Onboarding.cutLight)])
    static let glow = Layers([.ellipse(CGSize(width: 0.6, height: 0.55), relative: true, UnitPoint(x: 0.5, y: 0.55), [stop(Ink.glow, 0), stop(Ink.glow.opacity(0), 1)])])
    static let hole = Gradient(stops: [stop(Instrument.Onboarding.glassHole, 0), stop(Instrument.Onboarding.glassHole, 1.4 / 2.3), stop(Ink.holeRim, 1.8 / 2.3), stop(Ink.holeRim.opacity(0), 1)])
    static let vent = Layers(Paint(.flat(Ink.vent)))
    static let ventShades = Shades(.inset(0, 1, 1, 0, Ink.ventShade), .box(0, 1, 0, 0, Instrument.Onboarding.cutLight))
    static let slot = Layers(Paint(.flat(Ink.socket)))
    static let slotShades = Shades(.inset(0, 1, 2, 0, Ink.slotShade), .box(0, 1, 0, 0, Instrument.Onboarding.cutLight))
    static let foot = Gradient(colors: [Ink.foot0, Ink.foot1])
    static let dial = Gradient(colors: [Ink.dial0, Ink.dial1])
    static let sheen = Gradient(stops: [stop(Ink.sheen0, 0), stop(Ink.sheen1, 0.34), stop(Ink.sheen1.opacity(0), 0.344)])
    static let sheenTop = Gradient(colors: [Ink.sheenTop, Ink.sheenTop.opacity(0)])
    static let metal = Gradient(stops: [stop(Ink.metal0, 0), stop(Ink.metal1, 0.55), stop(Ink.metal2, 1)])
    static let cap = Gradient(stops: [stop(Ink.cap0, 0), stop(Ink.cap1, 0.7), stop(Ink.cap2, 1)])
    static let nut = ByMode(light: Gradient(stops: [stop(Ink.nut0, 0), stop(Ink.nut1, 0.5), stop(Ink.nut2, 1)]),
                            dark: Gradient(stops: [stop(Ink.nutDark0, 0), stop(Ink.nutDark1, 0.5), stop(Ink.nutDark2, 1)]))
    static let boot = Gradient(stops: [stop(Ink.boot0, 0), stop(Ink.boot1, 0.35), stop(Ink.boot2, 1)])
    static let rubber = Gradient(stops: [stop(Ink.rubber0, 0), stop(Ink.rubber1, 0.6), stop(Ink.rubber2, 1)])
    /// A lamp's LED: a pale hot spot at 35 % 30 %, the lamp's color from 3 pt (CSS's farthest corner, 7.64 pt).
    static let lampLit = Layers([.ellipse(CGSize(width: 7.64, height: 7.64), relative: false, UnitPoint(x: 0.35, y: 0.3),
                                          [stop(Ink.ledShine, 0), stop(Ink.ledShine, 1 / 7.64), stop(Instrument.ready, 3 / 7.64), stop(Instrument.ready, 1)])])
    static let lampOff = Layers([.ellipse(CGSize(width: 7.64, height: 7.64), relative: false, UnitPoint(x: 0.35, y: 0.3),
                                          [stop(Ink.offShine, 0), stop(Ink.offShine, 1 / 7.64), stop(Ink.lampOff, 3 / 7.64), stop(Ink.lampOff, 1)])])
    static let glassLampOff = Layers([.ellipse(CGSize(width: 7.64, height: 7.64), relative: false, UnitPoint(x: 0.35, y: 0.3),
                                               [stop(Ink.glassOffShine, 0), stop(Ink.glassOffShine, 1 / 7.64), stop(Ink.glassLampOff, 3 / 7.64), stop(Ink.glassLampOff, 1)])])
    static let lampLitShades = Shades(
        light: [.box(0, 0, 0, 2, Ink.lampRing), .box(0, 0, 0, 2.5, Ink.lampRingEdge), .box(0, 1, 0, 3, Instrument.engraved), .box(0, 0, 9, 1, Ink.lampGlow)],
        dark: [.box(0, 0, 0, 2, Ink.lampRing), .box(0, 0, 0, 2.5, Ink.lampRingEdge), .box(0, 0, 10, 1, Ink.lampGlow)])
    static let lampOffShades = Shades(
        light: [.box(0, 0, 0, 2, Ink.lampRing), .box(0, 0, 0, 2.5, Ink.lampRingEdge), .box(0, 1, 0, 3, Instrument.engraved), .inset(0, 1, 1, 0, Ink.lampOffShade)],
        dark: [.box(0, 0, 0, 2, Ink.lampRing), .box(0, 0, 0, 2.5, Ink.lampRingEdge), .inset(0, 1, 1, 0, Ink.lampOffShade)])
    static let glassLampShades = Shades(.box(0, 0, 0, 2, Ink.glassRing), .box(0, 0, 9, 1, Ink.glassLampGlow))
    static let micBody = ByMode(light: Gradient(colors: [Ink.micBody0, Ink.micBody1]), dark: Gradient(colors: [Ink.micBodyDark0, Ink.micBodyDark1]))
    static let micScrew = ByMode(light: Gradient(colors: [Ink.micScrew0, Ink.micScrew1]), dark: Gradient(colors: [Ink.micScrewDark0, Ink.micScrewDark1]))
    static let micPost = ByMode(
        light: Gradient(stops: [stop(Ink.post0, 0), stop(Ink.post1, 0.24), stop(Ink.post2, 0.38), stop(Ink.post3, 0.66), stop(Ink.post0, 1)]),
        dark: Gradient(stops: [stop(Ink.postDark0, 0), stop(Ink.postDark1, 0.24), stop(Ink.postDark2, 0.38), stop(Ink.postDark3, 0.66), stop(Ink.postDark0, 1)]))

    private static func stop(_ color: Color, _ at: Double) -> Gradient.Stop { .init(color: color, location: at) }
}

/// The picture's own colors: Instrument.swift's `Onboarding.Rig`.
private typealias Ink = Instrument.Onboarding.Rig
