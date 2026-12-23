import Foundation

/// Step 7's easter egg (`V5-first-egg-*`): the microphone's plug, which the pointer pulls out of its jack, drops on the desk and plugs
/// back in. A picture's state only, never a setting: where the plug, its cable and the MIC lamp are at any ms, so a press catches it
/// mid-move without a jump.
public struct LoosePlug: Sendable {
    public enum Place: Sendable { case home, held, desk }

    /// Where the plug is: the end of its boot, where its cable leaves, and its turn in degrees: 0 lies with its tip to the right, -90
    /// stands tip up.
    public struct Pose: Equatable, Sendable {
        public var boot: CGPoint
        public var turn: Double
        public init(boot: CGPoint, turn: Double) { (self.boot, self.turn) = (boot, turn) }
    }

    /// The plug seen end-on at its jack: how far from its place, and its size.
    public struct Seat: Equatable, Sendable {
        public let offset: CGSize
        public let scale: Double
    }

    /// A move's time and curve; none of the plug's waits first.
    public struct Timed: Sendable {
        let ms: Double
        let curve: MotionCurve
        public init(ms: Double, curve: MotionCurve) { (self.ms, self.curve) = (ms, curve) }
    }

    /// Its moves: caught, the plug stands up; let go, it falls to the desk; near its jack it lands, then settles.
    public struct Times: Sendable {
        let turn, fall, land, settle: Timed
        public init(turn: Timed, fall: Timed, land: Timed, settle: Timed) {
            (self.turn, self.fall, self.land, self.settle) = (turn, fall, land, settle)
        }
        /// Its cable is home when the plug has settled.
        var home: Timed { Timed(ms: land.ms + settle.ms, curve: settle.curve) }
        /// Every move, and the lamp's, is over so long after it began.
        public var longest: Double { max(turn.ms, fall.ms, home.ms, land.ms + LampLight.onMs) }
    }

    /// What the plug moves among, in the picture's points: its jack, where it lies on the desk, the picture, and the cable as the board
    /// draws it held, home and on the desk (as many points each, from the end that stays in its jack).
    public struct Bench: Sendable {
        let jack: CGPoint
        let desk: Pose
        let bounds: CGRect
        let homeCable, deskCable: [CGPoint]
        public let times: Times
        /// The end that stays in its jack.
        let start: CGPoint
        /// The held cable's. Home and on the desk the board draws less of it: its slack lies on the desk.
        let length: Double
        /// How far each point of the held cable is from a plain catenary's, which its stiff boots bend straight at the ends.
        private let bend: [CGPoint]
        private let held: CGPoint

        public init(jack: CGPoint, heldCable: [CGPoint], desk: Pose, bounds: CGRect, homeCable: [CGPoint], deskCable: [CGPoint], times: Times) {
            (self.jack, self.desk, self.bounds, self.homeCable, self.deskCable, self.times) = (jack, desk, bounds, homeCable, deskCable, times)
            (start, held) = (heldCable[0], heldCable[heldCable.count - 1])
            length = zip(heldCable, heldCable.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
            bend = zip(heldCable, HangingCable.points(from: start, to: held, length: length, count: heldCable.count)).map { $0 - $1 }
        }

        /// The cable from its start to a held plug's boot: a catenary of its length, bent by its boots as the board's is, less as it
        /// goes taut, and the other way when the plug is on the other side.
        func hanging(to boot: CGPoint) -> [CGPoint] {
            let far = hypot(boot.x - start.x, boot.y - start.y), boards = hypot(held.x - start.x, held.y - start.y)
            let slack = min(1, max(0, (length - far) / (length - boards)))
            let side = min(1, max(-1, (boot.x - start.x) / (held.x - start.x)))
            return zip(HangingCable.points(from: start, to: boot, length: length, count: bend.count), bend).map {
                CGPoint(x: $0.x + $1.x * slack * side, y: $0.y + $1.y * slack)
            }
        }
    }

    /// From the boot's end to the point that sits in the jack.
    public static let middle = 22.0
    /// And to its tip, seen from its side; end-on, to the top of its barrel.
    static let tip = 44.0, barrel = 28.0
    /// The pointer takes it so near.
    static let margin = 14.0
    /// Let go this near its jack, the plug goes home.
    static let snap = 24.0
    /// It lands from `landScale`, goes `sinkDepth` too far in at `sinkScale`, then settles.
    static let landScale = 1.16, sinkScale = 0.96, sinkDepth = 0.5
    /// A press moves this far before it pulls the plug, so a click leaves it in.
    static let slop = 3.0
    private static let upright = -90.0

    public private(set) var place = Place.home
    /// The pointer is down on it, pulled out or not.
    public var pressed: Bool { grip != nil }
    /// When its last move began.
    public private(set) var since = -Double.infinity

    private let bench: Bench
    /// Reduce Motion: every move shows its end at once. It still follows the pointer.
    public var calm = false
    /// The point the pointer holds, along the plug and across it from its boot's end.
    private var grip: CGPoint?
    private var pointer = CGPoint.zero
    /// Where the last move started.
    private var from: Pose
    private var fromCable: [CGPoint]
    private var fromLamp = LampLight.lit

    public init(_ bench: Bench) {
        (self.bench, fromCable) = (bench, bench.homeCable)
        from = Pose(boot: CGPoint(x: bench.jack.x, y: bench.jack.y + Self.middle), turn: Self.upright)
    }

    // MARK: The pointer

    /// The pointer went down on the plug at `start` and is now at `pointer`. A plug in its jack comes out after `slop`; a loose or moving
    /// one is caught at once.
    public mutating func drag(from start: CGPoint, to pointer: CGPoint, now: Double) {
        if grip == nil {
            let pose = pose(now)
            grip = (start - pose.boot).turned(-pose.turn)
            if place == .desk || place == .home && elapsed(now) < bench.times.land.ms { begin(.held, now) }
        }
        if place == .home, hypot(pointer.x - start.x, pointer.y - start.y) > Self.slop { begin(.held, now) }
        self.pointer = pointer
    }

    /// Let go: near its jack it goes home, anywhere else it falls to the desk. Let go already, nothing happens.
    public mutating func release(now: Double) {
        if place == .held {
            let away = middle(pose(now)) - bench.jack
            begin(hypot(away.x, away.y) <= Self.snap ? .home : .desk, now)
        }
        grip = nil
    }

    private mutating func begin(_ place: Place, _ now: Double) {
        (from, fromCable, fromLamp) = (pose(now), cable(now), lamp(now))
        (self.place, since) = (place, now)
    }

    // MARK: At any ms

    public func pose(_ now: Double) -> Pose {
        switch place {
        case .home:
            let offset = seat(now).offset
            return Pose(boot: CGPoint(x: bench.jack.x + offset.width, y: bench.jack.y + Self.middle + offset.height), turn: Self.upright)
        case .held:
            let turn = from.turn + (Self.upright - from.turn) * done(now, bench.times.turn)
            return Pose(boot: reached(pointer - (grip ?? .zero).turned(turn)), turn: turn)
        case .desk:
            let done = done(now, bench.times.fall)
            return Pose(boot: from.boot.toward(bench.desk.boot, done), turn: from.turn + (bench.desk.turn - from.turn) * done)
        }
    }

    /// Home, the plug lands from where it was let go, a little large, goes a touch too far in and settles.
    public func seat(_ now: Double) -> Seat {
        let landed = done(now, bench.times.land), settled = done(now - bench.times.land.ms, bench.times.settle)
        guard landed == 1 else {
            let away = middle(from) - bench.jack
            return Seat(offset: CGSize(width: away.x * (1 - landed), height: away.y + (Self.sinkDepth - away.y) * landed),
                        scale: Self.landScale + (Self.sinkScale - Self.landScale) * landed)
        }
        return Seat(offset: CGSize(width: 0, height: Self.sinkDepth * (1 - settled)), scale: Self.sinkScale + (1 - Self.sinkScale) * settled)
    }

    /// Where the pointer takes the plug: `margin` round it, and the whole picture while it holds it, past the cable's reach too.
    public func area(_ now: Double) -> CGRect {
        guard !pressed else { return bench.bounds }
        let pose = pose(now), far = CGPoint(x: place == .home ? Self.barrel : Self.tip, y: 0).turned(pose.turn)
        return CGRect(x: pose.boot.x, y: pose.boot.y, width: far.x, height: far.y).standardized.insetBy(dx: -Self.margin, dy: -Self.margin)
    }

    /// The cable's points, from its start to the plug: hanging while the plug is held, else as the boards draw it.
    public func cable(_ now: Double) -> [CGPoint] {
        let boot = pose(now).boot
        let (to, move) = switch place {
        case .home: (bench.homeCable, bench.times.home)
        case .held: (bench.hanging(to: boot), bench.times.turn)
        case .desk: (bench.deskCable, bench.times.fall)
        }
        let done = done(now, move)
        guard done < 1, let last = to.last, let fromLast = fromCable.last else { return to }
        // Between two shapes its end stays on the plug.
        let off = boot - fromLast.toward(last, done), steps = CGFloat(to.count - 1)
        return zip(fromCable, to).enumerated().map { index, pair in
            let point = pair.0.toward(pair.1, done), part = CGFloat(index) / steps
            return CGPoint(x: point.x + off.x * part, y: point.y + off.y * part)
        }
    }

    /// The MIC lamp: out as the plug leaves its jack, struck as it lands.
    public func lamp(_ now: Double) -> LampLight {
        place == .home ? .at(elapsed(now) - bench.times.land.ms, on: true, from: fromLamp) : .at(elapsed(now), on: false, from: fromLamp)
    }

    private func elapsed(_ now: Double) -> Double { calm ? .infinity : now - since }
    private func done(_ now: Double, _ move: Timed) -> Double { move.curve.progress(at: elapsed(now), duration: move.ms) }

    private func middle(_ pose: Pose) -> CGPoint {
        let up = CGPoint(x: Self.middle, y: 0).turned(pose.turn)
        return CGPoint(x: pose.boot.x + up.x, y: pose.boot.y + up.y)
    }

    /// As near `boot` as the cable's length allows, the whole plug inside the picture.
    private func reached(_ boot: CGPoint) -> CGPoint {
        let away = boot - bench.start, far = hypot(away.x, away.y), part = min(1, bench.length / max(far, 1))
        let room = bench.bounds.insetBy(dx: 8, dy: 8)
        // The picture holds the cable's start, so this only brings the plug nearer it.
        return CGPoint(x: min(max(bench.start.x + away.x * part, room.minX), room.maxX),
                       y: min(max(bench.start.y + away.y * part, room.minY + Self.tip), room.maxY))
    }
}

/// A cable of a fixed length hanging between two points: a catenary, straight when it is taut.
public enum HangingCable {
    /// `count` points as far apart along the cable, y downwards.
    public static func points(from start: CGPoint, to end: CGPoint, length: Double, count: Int) -> [CGPoint] {
        let parts = (0..<count).map { Double($0) / Double(count - 1) }
        let across = end.x - start.x, up = start.y - end.y
        // Straight up or down, the two halves would lie on one line: held half a point apart, then drawn in.
        let wide = max(abs(across), 0.5)
        let slack = (max(0, length * length - up * up)).squareRoot() / wide
        guard slack > 1.000_001 else { return parts.map { start.toward(end, $0) } }
        // sinh(m) / m = slack grows with m, so halving finds it.
        var low = 0.0, high = 50.0
        for _ in 0..<60 {
            let m = (low + high) / 2
            if sinh(m) / m < slack { low = m } else { high = m }
        }
        // y = a cosh(x / a) about its lowest point; along it, `run` from there, y = √(a² + run²).
        let a = wide / (2 * high)
        let first = a * atanh(up / length) - wide / 2, firstRun = a * sinh(first / a)
        let lowest = (a * a + firstRun * firstRun).squareRoot()
        return parts.map { part in
            let run = firstRun + length * part
            return CGPoint(x: start.x + (a * asinh(run / a) - first) * across / wide, y: start.y - ((a * a + run * run).squareRoot() - lowest))
        }
    }
}

private extension CGPoint {
    static func - (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x - b.x, y: a.y - b.y) }

    func toward(_ other: CGPoint, _ part: Double) -> CGPoint { CGPoint(x: x + (other.x - x) * part, y: y + (other.y - y) * part) }

    /// Turned about 0, 0 by degrees, clockwise as y goes down.
    func turned(_ degrees: Double) -> CGPoint {
        let turn = degrees * .pi / 180
        return CGPoint(x: x * cos(turn) - y * sin(turn), y: x * sin(turn) + y * cos(turn))
    }
}
