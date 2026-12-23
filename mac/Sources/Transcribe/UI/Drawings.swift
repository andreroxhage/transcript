// grid: boards
import SwiftUI
import TranscribeKit

// The Instrument's drawings (docs/design/instrument/SPEC.md "Drawings"): core's dots in a `Canvas`. Pictures, never controls. What does
// not move is drawn once and only moved: the grille's holes, the strip's places, a disc while it turns.

/// Dots in one ink each, and how much of it.
private typealias Ink = (dots: [InkDot], color: Color, opacity: Double)

extension GraphicsContext {
    /// Dots into a picture of the screen's pixels: SwiftUI's own fill leaves out the faint edge of a dot and dots smaller than a pixel,
    /// which the boards show. Each dot is a mask Core Graphics drew once (`DotMask`), stamped: filling every ellipse per frame cost the
    /// recording 30 % of a core. `scale`: from the dots' points to the canvas's.
    fileprivate func fill(_ inks: [Ink], in size: CGSize, scale: CGFloat = 1) {
        guard let (picture, place) = dotPicture(inks, in: size, scale: scale, environment: environment) else { return }
        draw(Image(decorative: picture, scale: environment.displayScale), in: place)
    }

    /// The bloom round a grille's light (`Grille.Haze`), stretched from its cells.
    fileprivate func fill(_ haze: Grille.Haze, with color: Color) {
        guard let picture = glowPicture(haze, color: color, environment: environment) else { return }
        draw(Image(decorative: picture, scale: 1).interpolation(.high).resizable(),
             in: CGRect(x: 0, y: 0, width: Double(haze.columns) * haze.cell, height: Double(haze.rows) * haze.cell))
    }
}

extension GraphicsContext {
    /// The display's face as the launch film's perforated plate (`Plate`), over the glass in `box`: a cool light from the top
    /// centre that fades down, and the holes with their light lip. Drawn with the opening, once for a size.
    func perforate(_ box: CGRect, corner: CGFloat) {
        fill(Path(box), with: .linearGradient(Gradient(colors: [Instrument.plateLight, Instrument.plateLight.opacity(0)]),
                                               startPoint: CGPoint(x: box.midX, y: box.minY), endPoint: CGPoint(x: box.midX, y: box.minY + box.height * 0.7)))
        fill(Path(box), with: .radialGradient(Gradient(colors: [Instrument.plateLight, Instrument.plateLight.opacity(0)]),
                                               center: CGPoint(x: box.midX, y: box.minY), startRadius: 0, endRadius: box.width * 0.55))
        let plate = Plate(width: box.width, height: box.height, corner: corner)
        var moved = self
        moved.translateBy(x: box.minX, y: box.minY)
        moved.fill([(plate.rim, Instrument.plateLip, 1), (plate.dark, Instrument.plateHole, 1)], in: CGSize(width: box.width, height: box.height))
    }
}

/// A grille's lit holes as the launch film's plate shows them, lit from behind: a coral disc inside each hole with a soft edge, a
/// graded pale core in the brightest (`Grille.light`), each in its own dark bore over its lip (`Grille.veil`) with a little of its
/// light in the bore (`Grille.halo`). The metal between the holes stays as it is. Each dot's own share of its ink is its brightness.
private func holeLight(_ lit: [InkDot], in grille: Grille) -> [Ink] {
    let (edge, core, rim) = Grille.light(lit)
    return [(grille.veil(edge), Instrument.grilleHole, 1), (grille.halo(edge), Instrument.grilleEdge, 1), (rim, Instrument.grilleEdge, 1),
            (Grille.over(edge), Instrument.grilleEdge, 1), (core, Instrument.grilleCore, 1)]
}

/// `Grille.Haze` as a picture of one pixel a cell in `color`; nil when it is dark.
private func glowPicture(_ haze: Grille.Haze, color: Color, environment: EnvironmentValues) -> CGImage? {
    guard haze.values.contains(where: { $0 > 0.004 }),
          let c = color.resolve(in: environment).cgColor.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .defaultIntent, options: nil)?.components,
          c.count == 4,
          let cg = CGContext(data: nil, width: haze.columns, height: haze.rows, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                             bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
          let data = cg.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
    let row = cg.bytesPerRow, (red, green, blue, alpha) = (c[0], c[1], c[2], c[3])
    haze.values.withUnsafeBufferPointer { values in
        for j in 0..<haze.rows {
            for i in 0..<haze.columns {
                // The bitmap starts clear: most of it stays so.
                let value = values[j * haze.columns + i]
                guard value > 0 else { continue }
                let a = alpha * value, pixel = data + j * row + i * 4
                // Premultiplied, in the bitmap's order: blue, green, red, alpha.
                (pixel[0], pixel[1], pixel[2], pixel[3]) = (UInt8(blue * a * 255), UInt8(green * a * 255), UInt8(red * a * 255), UInt8(a * 255))
            }
        }
    }
    return cg.makeImage()
}

/// The dots as a picture of whole pixels, and where it goes in `size`; nil without dots.
private func dotPicture(_ inks: [Ink], in size: CGSize, scale: CGFloat, environment: EnvironmentValues) -> (CGImage, CGRect)? {
    let pixels = environment.displayScale, k = Double(pixels * scale)
    // Only the whole pixels the dots cover (as `DotMask` places them): a quiet wave is a thin picture, and nothing else is copied each frame.
    var (x0, y0) = (Int((size.width * pixels).rounded(.up)), Int((size.height * pixels).rounded(.up)))
    var (x1, y1) = (0, 0)
    for ink in inks {
        for dot in ink.dots {
            let reach = Int((max(dot.rx, dot.ry) * k).rounded(.up)) + 2, (x, y) = (Int((dot.x * k).rounded(.down)), Int((dot.y * k).rounded(.down)))
            (x0, y0, x1, y1) = (min(x0, x - reach), min(y0, y - reach), max(x1, x + reach), max(y1, y + reach))
        }
    }
    (x1, y1) = (min(x1, Int((size.width * pixels).rounded(.up))), min(y1, Int((size.height * pixels).rounded(.up))))
    (x0, y0) = (max(0, x0), max(0, y0))
    let width = x1 - x0, height = y1 - y0
    guard width > 0, height > 0,
          let cg = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                             bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
          let data = cg.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
    let row = cg.bytesPerRow
    for ink in inks where !ink.dots.isEmpty {
        var resolved = ink.color.resolve(in: environment)
        resolved.opacity *= Float(ink.opacity)
        guard let c = resolved.cgColor.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .defaultIntent, options: nil)?.components,
              c.count == 4 else { continue }
        // Premultiplied, in the bitmap's order: blue, green, red.
        let (alpha, blue, green, red) = (Float(c[3]), Float(c[2] * c[3]), Float(c[1] * c[3]), Float(c[0] * c[3]))
        for dot in ink.dots where dot.a > 0 {
            let share = Float(min(1, dot.a)), (x, y) = (dot.x * k, dot.y * k)
            let mask = DotMask.of(rx: dot.rx * k, ry: dot.ry * k, x: x, y: y)
            let left = Int(x.rounded(.down)) - mask.size / 2 - x0, top = Int(y.rounded(.down)) - mask.size / 2 - y0
            let (mx0, mx1) = (max(0, -left), min(mask.size, width - left))
            guard mx0 < mx1 else { continue }
            mask.alpha.withUnsafeBufferPointer { covers in
                for my in stride(from: max(0, -top), to: min(mask.size, height - top), by: 1) {
                    let line = data + (top + my) * row + left * 4, from = my * mask.size
                    for mx in mx0..<mx1 {
                        let cover = covers[from + mx]
                        guard cover > 0 else { continue }
                        let shown = Float(cover) * share, a = alpha * shown / 255, keep = 1 - a, pixel = line + mx * 4
                        pixel[0] = UInt8(min(255, (blue * shown + Float(pixel[0]) * keep).rounded()))
                        pixel[1] = UInt8(min(255, (green * shown + Float(pixel[1]) * keep).rounded()))
                        pixel[2] = UInt8(min(255, (red * shown + Float(pixel[2]) * keep).rounded()))
                        pixel[3] = UInt8(min(255, (a * 255 + Float(pixel[3]) * keep).rounded()))
                    }
                }
            }
        }
    }
    return cg.makeImage().map { ($0, CGRect(x: Double(x0) / pixels, y: Double(y0) / pixels, width: Double(width) / pixels, height: Double(height) / pixels)) }
}

/// Dots that change every frame, in a layer of their own with its own display link: under a SwiftUI timeline the window updated and drew
/// again each frame (measured: 11 % of a core at 24 frames a second for a change of one pixel). 24 frames a second while `start` is set
/// and the window shows (SPEC.md "Motion"); `t` stands at `SampleVoice.second` under Reduce Motion and in snapshots, the loudness still moves.
private struct LiveDots: NSViewRepresentable {
    /// Nil: drawn once, standing.
    let start: Date?
    let inks: (_ size: CGSize, _ time: Double) -> [Ink]
    /// A grille's lit holes (`Grille.voice`, `Grille.wake`): drawn as `holeLight`, with their bloom (`Grille.Haze`; `fine` when every
    /// hole may light).
    var lit: ((_ time: Double) -> [InkDot])?
    var grille: Grille?
    var fine = false

    init(start: Date?, inks: @escaping (_ size: CGSize, _ time: Double) -> [Ink]) { (self.start, self.inks) = (start, inks) }

    init(start: Date?, grille: Grille, fine: Bool, lit: @escaping (_ time: Double) -> [InkDot]) {
        (self.start, self.inks, self.grille, self.fine, self.lit) = (start, { _, _ in [] }, grille, fine, lit)
    }

    func makeNSView(context: Context) -> Sheet { Sheet() }

    func updateNSView(_ sheet: Sheet, context: Context) { sheet.show(self, context.environment) }

    static func dismantleNSView(_ sheet: Sheet, coordinator: ()) { sheet.stop() }

    final class Sheet: NSView {
        private var live: LiveDots?
        private var environment = EnvironmentValues()
        private var link: CADisplayLink?
        private let dots = CALayer(), glow = CALayer()

        init() {
            super.init(frame: .zero)
            wantsLayer = true
            layer?.addSublayer(dots)
            glow.magnificationFilter = .linear
            layer?.addSublayer(glow)
        }

        required init?(coder: NSCoder) { nil }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func show(_ live: LiveDots, _ environment: EnvironmentValues) {
            (self.live, self.environment) = (live, environment)
            if live.start != nil, !Snapshot.still, link == nil {
                let link = displayLink(target: self, selector: #selector(tick))
                link.preferredFrameRateRange = CAFrameRateRange(minimum: 24, maximum: 24, preferred: 24)
                link.add(to: .main, forMode: .common)
                self.link = link
            } else if live.start == nil {
                stop()
            }
            draw()
        }

        /// The link holds its target: without this the sheet would draw on after it is gone.
        func stop() {
            link?.invalidate()
            link = nil
        }

        override func layout() {
            super.layout()
            draw()
        }

        /// Hidden, covered, on another Space: nothing is drawn. A feed's run measures the frames behind other windows too.
        @objc private func tick() {
            guard Snapshot.feeding || window?.occlusionState.contains(.visible) == true else { return }
            if Snapshot.feeding { Snapshot.frames += 1 }
            draw()
        }

        private func draw() {
            guard let live, bounds.width > 0 else { return }
            let still = live.start == nil || Snapshot.still || environment.accessibilityReduceMotion
            let time = still ? SampleVoice.second : Date.now.timeIntervalSince(live.start ?? .now)
            let lit = live.lit?(time) ?? [], inks = live.grille.map { holeLight(lit, in: $0) } ?? live.inks(bounds.size, time)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            defer { CATransaction.commit() }
            if lit.isEmpty {
                glow.contents = nil
            } else {
                let (width, height) = (Double(bounds.width), Double(bounds.height))
                show(live.fine ? .fine(of: lit, width: width, height: height) : Grille.Haze(of: lit, width: width, height: height), Instrument.grilleGlow, in: glow)
            }
            guard let (picture, place) = dotPicture(inks, in: bounds.size, scale: 1, environment: environment) else { return dots.contents = nil }
            dots.contents = picture
            dots.contentsScale = environment.displayScale
            // The layer's y runs up, the picture's down.
            dots.frame = CGRect(x: place.minX, y: bounds.height - place.maxY, width: place.width, height: place.height)
        }

        private func show(_ haze: Grille.Haze, _ color: Color, in layer: CALayer) {
            let (width, height) = (Double(haze.columns) * haze.cell, Double(haze.rows) * haze.cell)
            layer.contents = glowPicture(haze, color: color, environment: environment)
            layer.frame = CGRect(x: 0, y: bounds.height - height, width: width, height: height)
        }
    }
}

/// One dot's coverage, drawn by Core Graphics once per size and place within a pixel (an eighth of a pixel apart).
private struct DotMask {
    let size: Int
    let alpha: [UInt8]

    private struct Key: Hashable { let rx, ry, x, y: Int }
    private static var drawn: [Key: DotMask] = [:]

    /// The ellipse of radii `rx`, `ry` pixels around `x`, `y`; its top left at the pixel under `x`, `y` less half `size`.
    static func of(rx: Double, ry: Double, x: Double, y: Double) -> DotMask {
        let eighth = { (v: Double) in Int((v * 8).rounded()) }
        let (fx, fy) = (eighth(x - x.rounded(.down)), eighth(y - y.rounded(.down)))
        let key = Key(rx: eighth(rx), ry: eighth(ry), x: fx, y: fy)
        if let mask = drawn[key] { return mask }
        let size = 2 * Int(max(rx, ry).rounded(.up)) + 4
        var alpha = [UInt8](repeating: 0, count: size * size)
        alpha.withUnsafeMutableBytes { bytes in
            guard let cg = CGContext(data: bytes.baseAddress, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size, space: CGColorSpaceCreateDeviceGray(),
                                     bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue) else { return }
            // Top left first, as the picture's rows.
            cg.translateBy(x: 0, y: CGFloat(size))
            cg.scaleBy(x: 1, y: -1)
            let (cx, cy) = (Double(size / 2) + Double(fx) / 8, Double(size / 2) + Double(fy) / 8)
            let (w, h) = (Double(key.rx) / 8, Double(key.ry) / 8)
            cg.fillEllipse(in: CGRect(x: cx - w, y: cy - h, width: 2 * w, height: 2 * h))
        }
        let mask = DotMask(size: size, alpha: alpha)
        drawn[key] = mask
        return mask
    }
}

/// The recording's halftone, at the display's bottom edge: the microphone in coral, the call in blue.
struct WavesView: View {
    let mic: Double
    var call: Double?
    let time: Double
    /// 4 on H-foundation, 5 on the screens.
    var gap = 5.0

    var body: some View {
        Canvas { context, size in
            context.fill(Self.inks(size, mic: mic, call: call, time: time, gap: gap), in: size)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    fileprivate static func inks(_ size: CGSize, mic: Double, call: Double?, time: Double, gap: Double) -> [Ink] {
        let dots = { (loud: Double, second: Bool) in Waves.dots(width: size.width, height: size.height, loud: loud, time: time, gap: gap, second: second) }
        return [(dots(mic, false), Instrument.gc, 0.72), (dots(call ?? 0, true), Instrument.gb, 0.72)]
    }
}

/// The waves while recording since `start`, as the launch film's talking wave: the display's plate lit from behind through its own
/// holes (`Waves.holes`), the microphone's loudness now in coral and the call's with `call` in blue (`Microphone.loudness`). As large
/// as the display, so the holes are the plate's (`perforate`).
struct LivePlate: View {
    let start: Date
    let call: Bool
    /// The plate of the last size: its holes do not change while recording.
    private static var plate: Plate?

    var body: some View {
        LiveDots(start: start) { size, time in
            let mic = Microphone.shared
            let plate = Self.plate.flatMap { $0.width == size.width && $0.height == size.height ? $0 : nil }
                ?? Plate(width: size.width, height: size.height, corner: 30) // grid: ok the display's corner, as `Opening` cuts it
            Self.plate = plate
            let lit = Waves.holes(in: plate, mic: mic.loudness(call: false)[0], call: call ? mic.loudness(call: true)[0] : nil, time: time)
            return plateLight(lit.mic, edge: Instrument.grilleEdge, core: Instrument.plateCore, glow: Instrument.grilleGlow)
                + plateLight(lit.call, edge: Instrument.gb, core: Instrument.callCore, glow: Instrument.gb)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The plate's lit holes as the grille's (`holeLight`): a disc inside each hole with a soft edge and a graded pale core (`Grille.light`),
/// a little light in its bore and escaping round it (`Plate.halo`). The plate's holes are dark already, so no veil.
private func plateLight(_ lit: [InkDot], edge: Color, core: Color, glow: Color) -> [Ink] {
    guard !lit.isEmpty else { return [] }
    let (shown, cores, rim) = Grille.light(lit)
    return [(Plate.halo(shown), glow, 1), (rim, edge, 1), (Plate.over(shown), edge, 1), (cores, core, 1)]
}

/// Test Microphone's meter, `height` (48 or 24) high. `columns`: `Meter`'s, left to right. The board's svg is 360 units stretched to its
/// width (`preserveAspectRatio="none"`), so its dots are that much narrower.
struct MeterView: View {
    let columns: [Double]
    let height: CGFloat
    let color: Color

    var body: some View {
        Canvas { context, size in
            let across = size.width / 360
            let dots = Meter.dots(height: height, columns: columns).map { InkDot(x: $0.x * across, y: $0.y, rx: $0.rx * across, ry: $0.ry) }
            context.fill([(dots, color, 1)], in: size)
        }
        .frame(height: height)
        .allowsHitTesting(false)
    }
}

/// The microphone's grille, 194 × 218 pt as on the boards; the microphone scales it. `past`: the last second's loudness, each
/// `Grille.step` (`Grille.voice`). `since`: recording since then, the microphone's own loudness in place of `past`. `whole`: as
/// large as the microphone's head, 216 × 238 pt, its holes out to the edge (owner, 2026-12-16). `wakes`: the start page's, which
/// lights up once just after launch.
/// `holes`: false for only the light, drawn over the microphone's sheen (`Holes` under it), since the light comes from behind the metal.
struct GrilleView: View {
    let past: [Double]
    var since: Date?
    var whole = false
    var wakes = false
    var holes = true
    static let grille = Grille(width: 194, height: 218) // grid: ok the board's grille
    static let head = Grille(width: 216, height: 238) // grid: ok the microphone's head
    /// Once a launch: a return to the start page stays still.
    private static var woke = false
    /// Lighting up since then; nil once it is dark again, so its display link stops.
    @State private var waking: Date?
    @Environment(\.frozenAt) private var frozenAt
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let grille = whole ? Self.head : Self.grille, dark = scheme == .dark
        Group {
            if let since {
                // Only the voice moves it: the frame's time is not used. Reduce Motion: the loudness smoothed over 0.9 s, as the
                // waves', and no past, so a round core swells and settles with the voice and nothing pulses or runs outward.
                LiveDots(start: since, grille: grille, fine: true) { [reduceMotion] _ in
                    grille.voice(past: reduceMotion ? Microphone.shared.loudness(call: false) : Microphone.shared.grilleLoudness())
                }
            } else if let waking {
                LiveDots(start: waking, grille: grille, fine: false) { time in grille.wake(at: time * 1000 / Move.wake.ms, dark: dark) }
            } else {
                // Snapshots draw the light `frozenAt` ms in, and none without it.
                let at = wakes ? frozenAt.map { $0 / Move.wake.ms } : nil, lit = at.map { grille.wake(at: $0, dark: dark) } ?? grille.voice(past: past)
                Canvas { context, size in
                    context.fill(holeLight(lit, in: grille), in: size)
                    let (width, height) = (Double(size.width), Double(size.height))
                    context.fill(at == nil ? .fine(of: lit, width: width, height: height) : Grille.Haze(of: lit, width: width, height: height), with: Instrument.grilleGlow)
                }
            }
        }
        .task(id: wakes) { await wake() }
        .background { if holes { Holes(whole: whole) } }
        .frame(width: whole ? 216 : 194, height: whole ? 238 : 218) // grid: ok the board's grille and the head
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// The grille's holes as they stand, unlit.
    struct Holes: View {
        var whole = false

        var body: some View {
            let grille = whole ? GrilleView.head : GrilleView.grille
            Canvas { context, size in
                context.fill([(grille.rim, Instrument.grilleRim, 1), (grille.dark, Instrument.grilleHole, 1)], in: size)
            }
            .frame(width: whole ? 216 : 194, height: whole ? 238 : 218) // grid: ok the board's grille and the head
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    /// Only when the start page is the launch's first page: a page reached later, Reduce Motion and snapshots stay still.
    private func wake() async {
        guard wakes, since == nil, !Self.woke else { return }
        Self.woke = true
        let launched = NSRunningApplication.current.launchDate.map { -$0.timeIntervalSinceNow < 10 } ?? false
        guard launched, !reduceMotion, Snapshot.voice == nil else { return }
        waking = .now
        try? await Task.sleep(for: .milliseconds(Move.wake.ms))
        waking = nil
    }
}

/// The call's strip on the microphone's base, 260 × 30 pt. `past`: `Loudness.values` each `CallStrip.step`.
/// `since`: recording since then, the call's own loudness in place of `past`.
struct CallStripView: View {
    let past: [Double]
    var since: Date?

    var body: some View {
        Group {
            if let since {
                LiveDots(start: since) { size, _ in
                    [(CallStrip.lit(width: size.width, height: size.height, past: Microphone.shared.loudness(call: true, step: CallStrip.step, count: CallStrip.count)),
                      Instrument.gb, 1)]
                }
            } else {
                Canvas { context, size in
                    context.fill([(CallStrip.lit(width: size.width, height: size.height, past: past), Instrument.gb, 1)], in: size)
                }
            }
        }
        .background { Places() }
        .frame(width: 260, height: 30) // grid: ok the board's strip
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private struct Places: View {
        var body: some View {
            Canvas { context, size in
                context.fill([(CallStrip.places(width: size.width, height: size.height), Instrument.stripOff, 1)], in: size)
            }
        }
    }
}

/// A disc in its round well: the well and the disc's face stand, `content` (dots, grooves, label) turns with `turn`, and the light on it stays.
struct DiscWell<Content: View>: View {
    let inset: CGFloat
    let label: String
    let turn: Angle
    /// The well's size on its board: the inset scales with it, as a board's `scale()` does (the transcript's disc beside the paper).
    var drawnAt: CGFloat?
    @ViewBuilder let content: () -> Content

    var body: some View {
        GeometryReader { area in
            let size = area.size.width, disc = size - 2 * inset * (drawnAt.map { size / $0 } ?? 1)
            ZStack {
                DiscBed(size: size, disc: disc).equatable()
                content()
                    .rotationEffect(turn)
                    .overlay { Circle().fill(Instrument.discSheen) }
                    .frame(width: disc, height: disc)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .allowsHitTesting(false)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityAddTraits(.isImage)
    }
}

/// The well and the disc's face, with their shades. Equatable: not drawn again while the disc turns.
private struct DiscBed: View, Equatable {
    let size: CGFloat
    let disc: CGFloat
    @Environment(\.colorScheme) private var scheme

    nonisolated static func == (a: Self, b: Self) -> Bool { a.size == b.size && a.disc == b.disc }

    var body: some View {
        ZStack {
            Canvas { context, box in
                let well = CGRect(origin: .zero, size: box)
                context.clip(to: Circle().path(in: well))
                context.fill(Path(well), with: .color(Instrument.wellFill))
                context.insets(Instrument.wellShade[scheme], in: well, corners: Corners(all: size / 2 / 0.7))
            }
            .background { Sides(shades: Instrument.wellShade, corner: size / 2) }
            Canvas { context, box in
                let face = CGRect(origin: .zero, size: box)
                context.clip(to: Circle().path(in: face))
                context.fill(Path(face), with: .style(Instrument.discInk))
                context.insets(Instrument.discShade[scheme], in: face, corners: Corners(all: disc / 2 / 0.7))
            }
            .background { Sides(shades: Instrument.discShade, corner: disc / 2) }
            .frame(width: disc, height: disc)
        }
    }
}

/// The grooves, label and pin a disc carries, in the boards' 286 units: `speakers` is the transcript's disc, else the file's.
/// Equatable: not drawn again while the disc turns.
private struct DiscLabel: View, Equatable {
    let speakers: Bool

    var body: some View {
        Canvas { context, box in
            let unit = box.width / SpeakerDisc.size
            context.scaleBy(x: unit, y: unit)
            func circle(_ r: Double, _ x: Double = 143, _ y: Double = 143) -> Path { Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)) }
            for i in 0..<(speakers ? 20 : 32) {
                let r = speakers ? 143 * (0.34 + 0.0315 * Double(i)) : 47.2 + 2.931 * Double(i)
                context.stroke(circle(r), with: .color(Instrument.grooveLine), lineWidth: speakers ? 0.8 : 0.5)
            }
            context.fill(circle(speakers ? 37.2 : 37), with: .color(Instrument.dl))
            context.stroke(circle(31.5), with: .color(Instrument.labelLine), lineWidth: speakers ? 1 : 0.7)
            context.fill(speakers ? circle(3.2, 159.2, 126.8) : circle(2.6, 158.5, 127.5), with: .color(Instrument.discPin))
            context.fill(circle(speakers ? 5 : 3.4), with: .color(Instrument.discPin))
        }
    }
}

/// The file before its transcript (562 pt in the deck). `done`: what is transcribed or played. Made once per file; it turns as a layer.
/// `grown` animates: the dots are drawn again only while they grow.
struct FileDiscView: View, Animatable {
    let disc: FileDisc
    let done: Double
    var grown = 1.0
    let turn: Angle
    let label: String

    var animatableData: Double {
        get { grown }
        set { grown = newValue }
    }

    var body: some View {
        // Played, the disc turns as a layer; transcribing or growing, its dots change, so SwiftUI turns it.
        let still = done == 1 && grown == 1
        DiscWell(inset: 9, label: label, turn: still ? .zero : turn) {
            if still {
                GeometryReader { box in
                    // A new file's disc grows from 0 first, which makes the picture again.
                    TurningPicture(key: true, size: box.size.width, turn: turn) {
                        ZStack {
                            DiscLabel(speakers: false)
                            FileDots(disc: disc, done: 1, grown: 1)
                        }
                    }
                }
            } else {
                ZStack {
                    DiscLabel(speakers: false).equatable()
                    FileDots(disc: disc, done: done, grown: grown).equatable()
                }
            }
        }
    }
}

/// Equatable, so the dots are not drawn again while the disc turns. Not the disc: before it grows (`grown` 0) every disc draws nothing.
private struct FileDots: View, Equatable {
    let disc: FileDisc
    let done: Double
    let grown: Double

    nonisolated static func == (a: Self, b: Self) -> Bool { a.done == b.done && a.grown == b.grown }

    var body: some View {
        Canvas { context, box in
            let (read, left) = disc.dots(done: done, grown: grown)
            context.fill([(read, Instrument.discRead, 1), (left, Instrument.idle, 1)], in: box, scale: box.width / 542)
        }
    }
}

/// The transcript's disc (286 pt): who speaks when. Made once per transcript, off the main thread; it turns as a layer.
struct SpeakerDiscView: View {
    let disc: SpeakerDisc
    let turn: Angle
    let label: String

    private struct Key: Equatable { let dots: [[SpeakerDisc.Dot]], marks: Int }

    var body: some View {
        DiscWell(inset: 7, label: label, turn: .zero, drawnAt: 286) {
            GeometryReader { box in
                TurningPicture(key: Key(dots: disc.speakers, marks: disc.marks.count), size: box.size.width, turn: turn) {
                    ZStack {
                        DiscLabel(speakers: true)
                        SpeakerDots(disc: disc)
                    }
                }
            }
        }
    }
}

/// A disc's grooves, label and dots, drawn once as a picture (again when `key` changes) and turned by Core Animation: between the
/// player's steps the window server turns it, so playing draws no frames here (measured: SwiftUI's own turn cost 29 % of a core).
private struct TurningPicture<Key: Equatable, Content: View>: View {
    let key: Key
    let size: CGFloat
    let turn: Angle
    @ViewBuilder let content: () -> Content
    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var pixels
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var picture: CGImage?

    private struct Redraw: Equatable { let key: Key, size: CGFloat, dark: Bool, pixels: CGFloat }

    var body: some View {
        TurningLayer(picture: picture, turn: turn, animated: Move.follow.animation(reduceMotion: reduceMotion) != nil)
            .onChange(of: Redraw(key: key, size: size, dark: scheme == .dark, pixels: pixels), initial: true) {
                let renderer = ImageRenderer(content: content()
                    .frame(width: size, height: size)
                    .environment(\.colorScheme, scheme)
                    .environment(\.displayScale, pixels))
                renderer.scale = pixels
                picture = renderer.cgImage
            }
            .accessibilityHidden(true)
    }
}

/// A picture in a layer of its own, turned clockwise by `turn`; a new turn moves on from where it stands, linearly (`Move.follow`).
private struct TurningLayer: NSViewRepresentable {
    let picture: CGImage?
    let turn: Angle
    let animated: Bool

    final class Turntable: NSView {
        let picture = CALayer()

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            layer?.addSublayer(picture)
        }

        required init?(coder: NSCoder) { nil }

        // SwiftUI can size the view after its last update, which left a first picture 0 × 0.
        override func setFrameSize(_ size: NSSize) {
            super.setFrameSize(size)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            // Not `frame`: it is undefined on a turned layer.
            (picture.bounds, picture.position) = (bounds, CGPoint(x: bounds.midX, y: bounds.midY))
            CATransaction.commit()
        }
    }

    func makeNSView(context: Context) -> Turntable { Turntable() }

    func updateNSView(_ view: Turntable, context: Context) {
        let layer = view.picture
        // A disc that shows up while playing stands at the time, not turning there from 0.
        let placed = layer.contents != nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.contents = picture
        // AppKit's layers turn counterclockwise.
        let from = (layer.presentation() ?? layer).value(forKeyPath: "transform.rotation.z") as? Double ?? 0, to = -turn.radians
        layer.setValue(to, forKeyPath: "transform.rotation.z")
        CATransaction.commit()
        guard animated, placed, abs(from - to) > 1e-9 else { return }
        let move = CABasicAnimation(keyPath: "transform.rotation.z")
        (move.fromValue, move.toValue, move.duration, move.timingFunction) = (from, to, Double(Move.follow.ms) / 1000, CAMediaTimingFunction(name: .linear))
        layer.add(move, forKey: "turn")
    }
}

/// A filled mark in a layer of its own, its left edge at `x`; a new place moves on from where it stands, linearly (`Move.follow`).
/// Core Animation slides it between the player's steps, so playing draws no frames for it (measured: SwiftUI's slide cost 13 % of a core).
struct SlidingMark: NSViewRepresentable {
    let x: CGFloat
    let size: CGSize
    let corner: CGFloat
    let color: Color
    let animated: Bool

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        view.layer?.addSublayer(CALayer())
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        guard let layer = view.layer?.sublayers?.first else { return }
        let placed = !layer.bounds.isEmpty, from = (layer.presentation() ?? layer).position.x, to = x + size.width / 2
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        (layer.bounds, layer.cornerRadius) = (CGRect(origin: .zero, size: size), corner)
        layer.backgroundColor = color.resolve(in: context.environment).cgColor
        layer.position = CGPoint(x: to, y: size.height / 2)
        CATransaction.commit()
        guard animated, placed, abs(from - to) > 0.01 else { return }
        let move = CABasicAnimation(keyPath: "position.x")
        (move.fromValue, move.toValue, move.duration, move.timingFunction) = (from, to, Double(Move.follow.ms) / 1000, CAMediaTimingFunction(name: .linear))
        layer.add(move, forKey: "slide")
    }
}

private struct SpeakerDots: View {
    let disc: SpeakerDisc

    var body: some View {
        Canvas { context, box in
            let unit = box.width / SpeakerDisc.size
            context.fill(disc.speakers.enumerated().map { speaker, dots in
                (dots.map { InkDot(x: $0.x, y: $0.y, r: $0.width / 2) }, Instrument.g[speaker % Instrument.g.count], 1)
            }, in: box, scale: unit)
            context.scaleBy(x: unit, y: unit)
            var marks = Path()
            for mark in disc.marks {
                marks.move(to: CGPoint(x: mark.from.x, y: mark.from.y))
                marks.addLine(to: CGPoint(x: mark.to.x, y: mark.to.y))
            }
            context.stroke(marks, with: .color(Instrument.discMinute), style: StrokeStyle(lineWidth: 1.6, lineCap: .round)) // grid: ok the board's mark
        }
    }
}

/// The transcript disc's arm on its base (`.side1 .ab` and `.armw` on `S-4-transcript`), in the disc's 286 units: it lies on the disc
/// at −45°, its line lit, and does not move. Drawn once; the disc's label says what it shows.
struct SpeakerArm: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { area in
            let unit = area.size.width / SpeakerDisc.size, drop = Instrument.armDrop[scheme][0]
            ZStack {
                Canvas { context, _ in
                    context.scaleBy(x: unit, y: unit)
                    let base = CGRect(x: 143 + 107.5 - 13, y: 143 - 107.5 - 13, width: 26, height: 26)
                    context.outside(Instrument.armBaseShade[scheme]) { Path(ellipseIn: base.insetBy(dx: -$0, dy: -$0)) }
                    context.fill(Path(ellipseIn: base), with: Layers(Instrument.armBase), in: base)
                    context.drawLayer { context in
                        context.clip(to: Path(ellipseIn: base))
                        context.insets(Instrument.armBaseShade[scheme], in: base, corners: Corners(all: 13 / 0.7))
                    }
                    context.fill(Path(ellipseIn: base.insetBy(dx: 26 * 0.34, dy: 26 * 0.34)), with: .color(Instrument.hole))
                }
                Canvas { context, _ in
                    context.scaleBy(x: unit, y: unit)
                    context.translateBy(x: 143, y: 143)
                    context.rotate(by: .degrees(-45))
                    let box = CGRect(x: 64, y: -6, width: 92, height: 12), arm = Path(roundedRect: box, cornerRadius: 6)
                    context.fill(arm, with: Layers(Instrument.arm), in: box)
                    context.drawLayer { context in
                        context.clip(to: arm)
                        context.insets(Instrument.armShade[scheme], in: box, corners: Corners(all: 6 / 0.7))
                    }
                    context.fill(Path(roundedRect: CGRect(x: 71, y: -1, width: 58, height: 2), cornerRadius: 1), with: .color(Instrument.lamp))
                    context.fill(Path(roundedRect: CGRect(x: 148, y: -2, width: 4, height: 4), cornerRadius: 2), with: .color(Instrument.hole))
                }
                .shadow(color: drop.color, radius: drop.radius * unit, x: drop.x * unit, y: drop.y * unit)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A speaker's strip: when they talk. `label`: "When Alva speaks".
struct LaneView: View {
    let turns: [(start: Double, speaker: Int)]
    let length: Double
    let speaker: Int
    let label: String

    var body: some View {
        Canvas { context, size in
            for part in SpeakerLane.parts(width: size.width, turns: turns, length: length, speaker: speaker) {
                let high = part.lit ? max(1, part.height * size.height) : part.height == 0 ? 1 : size.height
                context.fill(Path(CGRect(x: part.x, y: size.height - high, width: part.width, height: high)),
                             with: .color(part.lit ? Instrument.g[speaker % Instrument.g.count] : Instrument.laneOff))
            }
        }
        .allowsHitTesting(false)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityAddTraits(.isImage)
    }
}

/// A long meeting's ruler: a tick a minute, the played part in ink, and the tens in numbers under it. 40 pt high, as a ruler.
struct MinuteTicks: View {
    let length: Double
    /// 0…1.
    let played: Double
    @State private var width: CGFloat = 0

    var body: some View {
        Ticks(lit: played * width, minutes: length)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

extension GraphicsContext {
    /// A picture's part: `layers` in `box` (CSS's border box), the bottom one first, inside `path`.
    func fill(_ path: Path, with layers: Layers, in box: CGRect) {
        drawLayer { context in
            context.clip(to: path)
            for layer in (environment.colorScheme == .dark ? layers.dark : layers.light).reversed() {
                switch layer {
                case .paint(let fill):
                    context.fill(Path(box), with: .style(Paint(fill)))
                case .ellipse(let size, let relative, let at, let stops):
                    let (rx, ry) = relative ? (size.width * box.width, size.height * box.height) : (size.width, size.height)
                    var round = context
                    round.translateBy(x: box.minX + at.x * box.width, y: box.minY + at.y * box.height)
                    round.scaleBy(x: 1, y: ry / rx)
                    let reach = 4 * max(box.width, box.height) * max(1, rx / ry)
                    round.fill(Path(CGRect(x: -reach, y: -reach, width: 2 * reach, height: 2 * reach)),
                               with: .radialGradient(Gradient(stops: stops), center: .zero, startRadius: 0, endRadius: rx))
                case .stripes(let period, let stops):
                    for x in stride(from: box.minX, to: box.maxX, by: period) {
                        context.fill(Path(CGRect(x: x, y: box.minY, width: period, height: box.height)),
                                     with: .linearGradient(Gradient(stops: stops), startPoint: CGPoint(x: x, y: 0), endPoint: CGPoint(x: x + period, y: 0)))
                    }
                case .spokes(let period, let stops):
                    let turns = Int((360 / period).rounded())
                    let all: [Gradient.Stop] = (0..<turns).flatMap { turn in
                        stops.map { Gradient.Stop(color: $0.color, location: (Double(turn) + $0.location) / Double(turns)) }
                    }
                    // CSS turns from straight up.
                    context.fill(Path(box), with: .conicGradient(Gradient(stops: all), center: CGPoint(x: box.midX, y: box.midY), angle: .degrees(-90)))
                }
            }
        }
    }

    /// CSS's box-shadows outside a part, under it: `shape` of the part grown by each one's spread.
    func outside(_ shades: [Shade], _ shape: (CGFloat) -> Path) {
        for shade in shades.reversed() where shade.kind == .box {
            drawLayer { layer in
                if shade.blur > 0 { layer.addFilter(.blur(radius: shade.radius)) }
                layer.fill(shape(shade.spread).offsetBy(dx: shade.x, dy: shade.y), with: .color(shade.color))
            }
        }
    }
}

/// A box of a picture with CSS's border-radius (top left, top right, bottom right, bottom left).
private struct Part {
    let box: CGRect
    var radii: (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)

    init(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ radii: CGFloat...) {
        box = CGRect(x: x, y: y, width: width, height: height)
        if radii.count == 1 { self.radii = (radii[0], radii[0], radii[0], radii[0]) }
        if radii.count == 4 { self.radii = (radii[0], radii[1], radii[2], radii[3]) }
    }

    var shape: UnevenRoundedRectangle { grown(0) }
    var path: Path { shape.path(in: box) }
    /// For `insets`, which turns a corner at 0.7 of it.
    var corners: Corners { Corners(topLeading: radii.0 / 0.7, topTrailing: radii.1 / 0.7, bottomTrailing: radii.2 / 0.7, bottomLeading: radii.3 / 0.7) }

    /// Its shape `by` larger all round, as a CSS shadow's spread grows it.
    func grown(_ by: CGFloat) -> UnevenRoundedRectangle {
        let r = { (radius: CGFloat) in radius > 0 ? radius + by : 0 }
        return UnevenRoundedRectangle(topLeadingRadius: r(radii.0), bottomLeadingRadius: r(radii.3), bottomTrailingRadius: r(radii.2),
                                      topTrailingRadius: r(radii.1), style: .circular)
    }
    func path(grown by: CGFloat) -> Path { grown(by).path(in: box.insetBy(dx: -by, dy: -by)) }

    /// Its shadows round it, its fill, and its shadows inside it.
    func draw(_ context: GraphicsContext, _ fill: Layers, _ shades: Shades? = nil, scheme: ColorScheme) {
        if let shades { context.outside(shades[scheme]) { path(grown: $0) } }
        context.fill(path, with: fill, in: box)
        guard let shades else { return }
        context.drawLayer { context in
            context.clip(to: path)
            context.insets(shades[scheme], in: box, corners: corners)
        }
    }
}

/// The microphone of the start and recording screens (boards `S-1-start`, `S-2-recording`): the boards' 560 × 680 box, drawn `scale`
/// large with its top left at `origin` of the space it is given; placed in the drawing, as a view's place is rounded to the pixel.
/// It stands 24 lower at rest and rises on its post to record. `grille` and `time` light its grille (`GrilleView`), `call` the
/// strip in its base (`CallStripView`); no strip without call audio. A picture, never pressed.
struct MicrophonePicture: View {
    let on: Bool
    let scale: CGFloat
    let origin: CGPoint
    /// Recording since then: the grille and the strip follow the sound.
    var since: Date?
    var call = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.frozenAt) private var frozenAt

    /// The point of the box it is scaled about and placed by: under the middle of its base.
    static let anchor = CGPoint(x: 280, y: 672) // grid: ok the board's transform-origin

    var body: some View {
        // Up: 1. Snapshots stop the rise `frozenAt` ms after Record.
        let up = on ? frozenAt.map { MotionCurve.travel.progress(at: $0, duration: Move.rise.ms) } ?? 1 : 0
        ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                Drawing(part: .rig, on: on, call: false, scale: scale, origin: origin)
                onHead(GrilleView.Holes(whole: true))
                Drawing(part: .sheen, on: false, call: false, scale: scale, origin: origin)
                // The light comes from behind the metal: its sheen and shade lie on the metal, not over the light.
                onHead(GrilleView(past: [], since: since, whole: true, wakes: !on, holes: false))
            }
            .offset(y: 24 * scale * (1 - up)) // grid: ok the board's rise
            .animation(frozenAt == nil ? Move.rise.animation(reduceMotion: reduceMotion) : nil, value: on)
            Drawing(part: .stand, on: false, call: call, scale: scale, origin: origin)
            if call {
                CallStripView(past: [], since: since)
                    .clipShape(Self.slot.shape)
                    .scaleEffect(scale, anchor: .topLeading)
                    .offset(x: origin.x + Self.slot.box.minX * scale, y: origin.y + Self.slot.box.minY * scale)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        // VoiceOver's picture lies over it, so reading the levels anew each second does not draw the microphone again.
        .overlay { Levels(on: on, since: since, call: call) }
    }

    /// The picture as VoiceOver reads it; recording, with the levels read anew each second.
    private struct Levels: View {
        let on: Bool
        let since: Date?
        let call: Bool

        var body: some View {
            TimelineView(.animation(minimumInterval: 1, paused: since == nil)) { _ in
                Color.clear
                    .accessibilityElement()
                    .accessibilityLabel(on ? "Microphone, recording" : "Microphone, off")
                    .accessibilityValue(since == nil ? "" : MicrophonePicture.levels(call: call))
                    .accessibilityAddTraits(.isImage)
            }
        }
    }

    /// Recording: the input and its level now, and the call's, as the display's sources row read them before it went (owner, 2026-12-18).
    private static func levels(call: Bool) -> String {
        let mic = Microphone.shared, decibels = { (level: Float?) in level.map { ", \(Int($0)) decibels" } ?? "" }
        let input = (mic.deviceName.isEmpty ? "Microphone" : mic.deviceName) + decibels(mic.level)
        return call ? "\(input); call audio\(decibels(mic.computerLevel))" : input
    }

    private func onHead(_ grille: some View) -> some View {
        grille
            .clipShape(Self.head.shape)
            .scaleEffect(scale, anchor: .topLeading)
            .offset(x: origin.x + Self.head.box.minX * scale, y: origin.y + Self.head.box.minY * scale)
    }

    /// What does not change while the grille and the strip move, in plain values, so their frames do not draw it again.
    private struct Drawing: View {
        enum Part { case rig, sheen, stand }
        let part: Part
        let on, call: Bool
        let scale: CGFloat
        let origin: CGPoint
        @Environment(\.colorScheme) private var scheme

        var body: some View {
            Canvas { context, _ in
                context.translateBy(x: origin.x, y: origin.y)
                context.scaleBy(x: scale, y: scale)
                switch part {
                case .rig: MicrophonePicture.rig(context, on: on, scheme: scheme)
                case .stand: MicrophonePicture.stand(context, call: call, scheme: scheme)
                case .sheen:
                    context.fill(head.path, with: Instrument.micSheen, in: head.box)
                    context.drawLayer { context in
                        context.clip(to: head.path)
                        context.insets(Instrument.micSheenShade[scheme], in: head.box, corners: head.corners)
                        context.insets(Instrument.micFilmShade[scheme], in: head.box, corners: head.corners)
                    }
                }
            }
        }
    }

    // The boards' `.mic` parts, in its box.
    private static let head = Part(172, 36, 216, 238, 108, 108, 8, 8)
    private static let band = Part(166, 270, 228, 26, 7)
    private static let plug = Part(262, 440, 36, 30, 2, 2, 7, 7)
    private static let lamp = Part(267, 342, 26, 26, 13)
    private static let lampLight = Part(275, 350, 10, 10, 5)
    private static let knobs = [Part(122, 263, 40, 40, 20), Part(398, 263, 40, 40, 20)]
    private static let sock = Part(260, 556, 40, 56)
    private static let nut = Part(253, 548, 54, 18, 5)
    private static let base = CGRect(x: 120, y: 602, width: 320, height: 70)
    private static let slot = Part(150, 619, 260, 30, 9)
    private static let screws = [Part(131, 629, 10, 10, 5), Part(419, 629, 10, 10, 5)]

    /// What rises: post, cable, plug, body with its lamp, head, band, yoke and knobs, with their shadow.
    private static func rig(_ context: GraphicsContext, on: Bool, scheme: ColorScheme) {
        context.dropping(Instrument.micDrop[scheme]) { context in
            context.fill(Path(CGRect(x: 271, y: 498, width: 18, height: 150)), with: .style(Instrument.mt))
            func cable(_ points: [CGFloat]) -> Path {
                var path = Path()
                path.move(to: CGPoint(x: points[0], y: 464))
                path.addCurve(to: CGPoint(x: points[5], y: 640), control1: CGPoint(x: points[1], y: points[2]), control2: CGPoint(x: points[3], y: points[4]))
                return path
            }
            let cord = cable([280, 280, 560, 206, 500, 200]), light = cable([278.5, 278.5, 558, 204, 498, 198])
            context.stroke(cord.offsetBy(dx: 0, dy: 7), with: .color(Instrument.micCableShade), lineWidth: 8)
            context.stroke(cord, with: .color(Instrument.micCable), lineWidth: 8)
            context.stroke(light, with: .color(Instrument.micCableLight), lineWidth: 1.5)
            plug.draw(context, Layers(Instrument.micPlug), Instrument.micEdge, scheme: scheme)
            barrel(context, on: on, scheme: scheme)
            // No case around the grille (owner, 2026-12-16): its black fills the head to the edge.
            context.fill(head.path, with: Instrument.micMesh, in: head.box)
            band.draw(context, Layers(Instrument.mt), Instrument.micBandShade, scheme: scheme)
            var yoke = Path()
            yoke.move(to: CGPoint(x: 142.5, y: 283))
            yoke.addLine(to: CGPoint(x: 142.5, y: 360))
            yoke.addRelativeArc(center: CGPoint(x: 280, y: 360), radius: 137.5, startAngle: .degrees(180), delta: .degrees(-180))
            yoke.addLine(to: CGPoint(x: 417.5, y: 283))
            for (color, width, by) in [(Instrument.y1, 13.0, 0.0), (Instrument.y2, 10.5, -0.3), (Instrument.y3, 6.5, -1), (Instrument.y4, 2, -2)] {
                // Round where the arm turns into its arc: a miter there shows a tick the board does not have.
                context.stroke(yoke.offsetBy(dx: by, dy: by), with: .color(color), style: StrokeStyle(lineWidth: width, lineJoin: .round))
            }
            for knob in knobs {
                knob.draw(context, Instrument.micKnob, Instrument.micKnobShade, scheme: scheme)
                Part(knob.box.minX + 6, knob.box.minY + 6, 28, 28, 14).draw(context, Layers(Instrument.micKnobCap), Instrument.micKnobCapShade, scheme: scheme)
            }
        }
    }

    /// The body under the head, cut as on the board, with its two rings and its lamp.
    private static func barrel(_ context: GraphicsContext, on: Bool, scheme: ColorScheme) {
        var outline = Path()
        outline.move(to: CGPoint(x: 0, y: 0))
        outline.addLine(to: CGPoint(x: 208, y: 0))
        outline.addLine(to: CGPoint(x: 197, y: 116))
        outline.addQuadCurve(to: CGPoint(x: 158, y: 150), control: CGPoint(x: 193, y: 150))
        outline.addLine(to: CGPoint(x: 50, y: 150))
        outline.addQuadCurve(to: CGPoint(x: 11, y: 116), control: CGPoint(x: 15, y: 150))
        outline.closeSubpath()
        let box = CGRect(x: 176, y: 294, width: 208, height: 150)
        let path = outline.offsetBy(dx: box.minX, dy: box.minY)
        context.fill(path, with: Instrument.micBarrel, in: box)
        context.drawLayer { context in
            context.clip(to: path)
            for top in [112.0, 120] { context.fill(Path(CGRect(x: box.minX, y: box.minY + top, width: box.width, height: 3)), with: .style(Instrument.micRing)) }
            lamp.draw(context, Layers(Paint(.flat(Instrument.micWell))), Instrument.micLampShade, scheme: scheme)
            context.fill(lampLight.path, with: .color(on ? Instrument.gc : Instrument.micLampOff))
        }
    }

    /// What stands: the socket and nut on the base, and the base with its screws and, with call audio, its slot.
    private static func stand(_ context: GraphicsContext, call: Bool, scheme: ColorScheme) {
        sock.draw(context, Layers(Instrument.mt), Instrument.micEdge, scheme: scheme)
        nut.draw(context, Instrument.micNut, Instrument.micNutShade, scheme: scheme)
        context.slab(.machine, in: base)
        for screw in screws {
            screw.draw(context, Layers(Instrument.micScrew), Instrument.micScrewShade, scheme: scheme)
            var turned = context
            turned.translateBy(x: screw.box.midX, y: screw.box.midY)
            turned.rotate(by: .degrees(38))
            turned.fill(Path(CGRect(x: -3.5, y: -0.5, width: 7, height: 1)), with: .color(Instrument.micScrewSlot))
        }
        if call { slot.draw(context, Layers(Paint(.flat(Instrument.micWell))), Instrument.micSlotShade, scheme: scheme) }
    }
}

/// A drawing part, not a kind (SPEC.md "Drawings"): what the V5 boards cut into the plate with CSS's round corner (`--well`,
/// `.glass`). What `fill` draws, clipped to its corners, its shade inside (`Instrument.Onboarding.wellCut`, `.glassCut`), and the
/// plate's lit edge (`--cutL`) 1 pt under it. With Increase Contrast its edge is `edge`. A picture's ground, never a control.
///   CutIn()                                                            a well: the step's model list, a card's
///   CutIn(shade: Instrument.Onboarding.glassCut, fill: CutIn.glass)    the display with its holes
struct CutIn: View {
    /// CSS's border-radius.
    var corner: CGFloat = 16
    var shade = Instrument.Onboarding.wellCut
    var fill: (inout GraphicsContext, CGRect) -> Void = { context, box in context.fill(Path(box), with: .color(Instrument.Onboarding.well)) }
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        Canvas { context, canvas in
            // The canvas reaches 1 pt lower, for the lit edge. `insets` turns a corner at 0.7 of it: `roundPath`.
            let box = CGRect(x: 0, y: 0, width: canvas.width, height: canvas.height - 1), corners = Corners(all: corner / 0.7)
            context.fill(corners.roundPath(in: box.offsetBy(dx: 0, dy: 1)), with: .color(Instrument.Onboarding.cutLight))
            context.drawLayer { context in
                context.clip(to: corners.roundPath(in: box))
                fill(&context, box)
                context.insets(shade[scheme], in: box, corners: corners)
                if contrast == .increased { context.insets([.inset(0, 0, 0, 1, Instrument.edge)], in: box, corners: corners) }
            }
        }
        .padding(.bottom, -1)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// The display's glass: dark, a hole every 8 pt from 4, 4, each dark to 1.5, a faint lip to 1.9, gone at 2.4 (the boards'
    /// radial-gradient, 8 pt a tile).
    static func glass(_ context: inout GraphicsContext, _ box: CGRect) {
        context.fill(Path(box), with: .linearGradient(Gradient(colors: [Instrument.Onboarding.glassTop, Instrument.Onboarding.glassBottom]),
                                                      startPoint: CGPoint(x: 0, y: box.minY), endPoint: CGPoint(x: 0, y: box.maxY)))
        let hole = Gradient(stops: [.init(color: Instrument.Onboarding.glassHole, location: 0), .init(color: Instrument.Onboarding.glassHole, location: 1.5 / 2.4),
                                    .init(color: Instrument.Onboarding.glassHoleLip, location: 1.9 / 2.4), .init(color: Instrument.Onboarding.glassHoleLip.opacity(0), location: 1)])
        for y in stride(from: box.minY + 4, to: box.maxY, by: 8) {
            for x in stride(from: box.minX + 4, to: box.maxX, by: 8) {
                context.fill(Path(ellipseIn: CGRect(x: x - 2.4, y: y - 2.4, width: 4.8, height: 4.8)),
                             with: .radialGradient(hole, center: CGPoint(x: x, y: y), startRadius: 0, endRadius: 2.4))
            }
        }
    }
}
