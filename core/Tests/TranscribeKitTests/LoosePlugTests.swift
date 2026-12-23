import Foundation
import Testing
@testable import TranscribeKit

private func timesOut(turn: Double, fall: Double, land: Double, settle: Double) -> LoosePlug.Times {
    .init(turn: .init(ms: turn, curve: .out), fall: .init(ms: fall, curve: .out), land: .init(ms: land, curve: .out), settle: .init(ms: settle, curve: .out))
}
private let times = timesOut(turn: 150, fall: 260, land: 70, settle: 150)
private let start = CGPoint(x: 522, y: 400), jack = CGPoint(x: 822, y: 389)
/// The held cable a plain catenary: no stiffness in its boots.
private let bench = LoosePlug.Bench(
    jack: jack, heldCable: HangingCable.points(from: start, to: CGPoint(x: 870, y: 454), length: 417, count: 97),
    desk: LoosePlug.Pose(boot: CGPoint(x: 776, y: 468), turn: -4), bounds: picture,
    homeCable: line(CGPoint(x: 522, y: 400), CGPoint(x: 822, y: 411)), deskCable: line(CGPoint(x: 522, y: 400), CGPoint(x: 776, y: 468)), times: times)
private let picture = CGRect(x: 0, y: 0, width: 960, height: 600)
private let later = 100_000.0

private func line(_ from: CGPoint, _ to: CGPoint) -> [CGPoint] {
    (0...96).map { CGPoint(x: from.x + (to.x - from.x) * CGFloat($0) / 96, y: from.y + (to.y - from.y) * CGFloat($0) / 96) }
}
private func length(_ points: [CGPoint]) -> Double { zip(points, points.dropFirst()).reduce(0) { $0 + gap($1.0, $1.1) } }
private func gap(_ a: CGPoint, _ b: CGPoint) -> Double { hypot(b.x - a.x, b.y - a.y) }

/// Pulled out of its jack by a point 9 right of and 12 under its middle, as the boards' hand holds it.
private func pulled(to pointer: CGPoint, at now: Double = 0) -> LoosePlug {
    var plug = LoosePlug(bench)
    plug.drag(from: CGPoint(x: 831, y: 401), to: pointer, now: now)
    return plug
}

// MARK: The hanging cable

@Test func aCableHangsFromEndToEndAndKeepsItsLength() {
    for end in [CGPoint(x: 870, y: 454), CGPoint(x: 822, y: 411), CGPoint(x: 400, y: 300), CGPoint(x: 523, y: 420), CGPoint(x: 522, y: 200)] {
        let points = HangingCable.points(from: start, to: end, length: 417, count: 97)
        #expect(points.count == 97)
        #expect(gap(points[0], start) < 0.01)
        #expect(gap(points[96], end) < 0.01)
        // The points cut the corner of a fold, by less than the way between two of them.
        #expect(abs(length(points) - 417) < 417 / 96)
    }
}

@Test func aCableSagsDeeperAsItsEndsComeCloser() {
    let sags = [900.0, 860, 800, 700, 600].map { x in
        HangingCable.points(from: start, to: CGPoint(x: x, y: 400), length: 417, count: 97).map(\.y).max()!
    }
    #expect(sags == sags.sorted())
    #expect(sags[0] > 400)
}

@Test func aTautCableIsStraight() {
    let end = CGPoint(x: 939, y: 400)
    let points = HangingCable.points(from: start, to: end, length: 417, count: 97)
    #expect(points.allSatisfy { abs($0.y - 400) < 0.01 })
    #expect(points[96] == end)
}

@Test func aHeldCableIsTheBoardsWhereTheBoardHasItAndHangsAsItElsewhere() {
    // Stiff at its boots: 10 to the side of a plain catenary half way.
    let end = CGPoint(x: 870, y: 454)
    let stiff = HangingCable.points(from: start, to: end, length: 417, count: 97).enumerated().map {
        CGPoint(x: $1.x + 10 * sin(.pi * Double($0) / 96), y: $1.y)
    }
    let bench = LoosePlug.Bench(jack: jack, heldCable: stiff, desk: .init(boot: CGPoint(x: 776, y: 468), turn: -4), bounds: picture,
                                homeCable: stiff, deskCable: stiff, times: times)
    #expect(zip(bench.hanging(to: end), stiff).allSatisfy { gap($0, $1) < 0.01 })
    for end in [CGPoint(x: 830, y: 415), CGPoint(x: 500, y: 440), CGPoint(x: 522, y: 480)] {
        let points = bench.hanging(to: end)
        #expect(gap(points[0], start) < 0.01)
        #expect(gap(points[96], end) < 0.01)
    }
    // Taut, it is straight.
    #expect(bench.hanging(to: CGPoint(x: 522 + bench.length, y: 400)).allSatisfy { abs($0.y - 400) < 0.01 })
}

// MARK: Pulling

@Test func aPlugAtRestIsHomeAndLit() {
    let plug = LoosePlug(bench)
    #expect(plug.place == .home)
    #expect(plug.pose(0) == LoosePlug.Pose(boot: CGPoint(x: 822, y: 411), turn: -90))
    #expect(plug.seat(0) == LoosePlug.Seat(offset: .zero, scale: 1))
    #expect(plug.lamp(0) == .lit)
    #expect(plug.cable(0) == bench.homeCable)
}

@Test func aPressAloneLeavesThePlugInItsJack() {
    var plug = pulled(to: CGPoint(x: 833, y: 402))
    #expect(plug.pressed)
    #expect(plug.place == .home)
    plug.release(now: 10)
    #expect(!plug.pressed)
    #expect(plug.place == .home)
    #expect(plug.lamp(11) == .lit)
}

@Test func thePlugFollowsThePointerFromWhereItWasTaken() {
    // The board's frame 2: the plug's middle at 870, 432, so its boot ends 22 under it.
    var plug = pulled(to: CGPoint(x: 879, y: 444))
    #expect(plug.place == .held)
    // At once, with no easing, and the pointer stays on the point it took.
    #expect(plug.pose(0) == LoosePlug.Pose(boot: CGPoint(x: 870, y: 454), turn: -90))
    plug.drag(from: CGPoint(x: 831, y: 401), to: CGPoint(x: 850, y: 450), now: 5)
    #expect(plug.pose(5).boot == CGPoint(x: 841, y: 460))
    #expect(gap(plug.cable(5).last!, CGPoint(x: 841, y: 460)) < 0.01)
}

@Test func theLampGoesOutAsThePlugLeaves() {
    let plug = pulled(to: CGPoint(x: 879, y: 444), at: 1000)
    #expect(plug.lamp(1000) == .lit)
    #expect(plug.lamp(1050).lit < 1)
    #expect(plug.lamp(1000 + LampLight.offMs) == .dark)
}

@Test func thePlugReachesNoFurtherThanItsCableAndStaysInThePicture() {
    for pointer in [CGPoint(x: 2000, y: 420), CGPoint(x: 900, y: -500), CGPoint(x: -400, y: 900), CGPoint(x: 522, y: 5000)] {
        let boot = pulled(to: pointer).pose(later).boot
        #expect(gap(boot, start) <= bench.length + 0.001)
        #expect(picture.contains(CGPoint(x: boot.x, y: boot.y - LoosePlug.tip)))
        #expect(picture.contains(boot))
    }
}

@Test func thePlugComesBackToThePointerFromItsLimit() {
    var plug = pulled(to: CGPoint(x: 2000, y: 420))
    plug.drag(from: CGPoint(x: 831, y: 401), to: CGPoint(x: 879, y: 444), now: 50)
    #expect(plug.pose(50).boot == CGPoint(x: 870, y: 454))
}

// MARK: Letting go

@Test func letGoAwayFromTheJackThePlugFallsToTheDesk() {
    var plug = pulled(to: CGPoint(x: 879, y: 444))
    plug.release(now: 1000)
    #expect(plug.place == .desk)
    #expect(plug.pose(1000) == LoosePlug.Pose(boot: CGPoint(x: 870, y: 454), turn: -90))
    #expect(plug.pose(1000 + times.fall.ms) == bench.desk)
    #expect(plug.cable(1000 + times.fall.ms) == bench.deskCable)
    #expect(plug.lamp(later) == .dark)
}

@Test func within24PointsOfTheJackThePlugSnapsHome() {
    // The pointer took it 9 right of and 12 under its middle.
    for (away, place) in [(0.0, LoosePlug.Place.home), (24, .home), (25, .desk)] {
        var plug = pulled(to: CGPoint(x: 879, y: 444))
        plug.drag(from: CGPoint(x: 831, y: 401), to: CGPoint(x: 831 + away, y: 401), now: 500)
        plug.release(now: 1000)
        #expect(plug.place == place, "\(away)")
    }
}

@Test func theSnapStartsWhereItWasLetGoBouncesOnceAndRests() {
    var plug = pulled(to: CGPoint(x: 841, y: 411))
    plug.release(now: 1000)
    #expect(plug.seat(1000) == LoosePlug.Seat(offset: CGSize(width: 10, height: 10), scale: 1.16))
    #expect(plug.seat(1000 + times.land.ms) == LoosePlug.Seat(offset: CGSize(width: 0, height: 0.5), scale: 0.96))
    #expect(plug.seat(1000 + times.land.ms + times.settle.ms) == LoosePlug.Seat(offset: .zero, scale: 1))
    #expect(plug.cable(1000 + times.land.ms + times.settle.ms) == bench.homeCable)
}

@Test func theLampLightsAsThePlugLands() {
    var plug = pulled(to: CGPoint(x: 879, y: 444))
    plug.drag(from: CGPoint(x: 831, y: 401), to: CGPoint(x: 835, y: 401), now: 500)
    plug.release(now: 1000)
    #expect(plug.lamp(1000 + times.land.ms) == .dark)
    #expect(plug.lamp(1000 + times.land.ms + LampLight.peakMs).lit == 1)
    #expect(plug.lamp(1000 + times.longest) == .lit)
}

@Test func aSecondReleaseDoesNothing() {
    for pointer in [CGPoint(x: 879, y: 444), CGPoint(x: 835, y: 401), CGPoint(x: 831, y: 401)] {
        var plug = pulled(to: pointer)
        plug.release(now: 1000)
        let (place, since, pose) = (plug.place, plug.since, plug.pose(1020))
        plug.release(now: 1010)
        #expect(!plug.pressed)
        #expect(plug.place == place)
        #expect(plug.since == since)
        #expect(plug.pose(1020) == pose)
    }
}

@Test func eachMoveHasItsOwnCurve() {
    let linear = LoosePlug.Timed(ms: 200, curve: .linear)
    let bench = LoosePlug.Bench(jack: jack, heldCable: bench.homeCable, desk: .init(boot: CGPoint(x: 776, y: 468), turn: -4), bounds: picture,
                                homeCable: bench.homeCable, deskCable: bench.deskCable,
                                times: .init(turn: linear, fall: linear, land: linear, settle: linear))
    var plug = LoosePlug(bench)
    plug.drag(from: jack, to: CGPoint(x: 700, y: 400), now: 0)
    let held = plug.pose(0).boot
    plug.release(now: 1000)
    // Half the time, half the way.
    #expect(abs(plug.pose(1100).turn - -47) < 0.001)
    #expect(gap(plug.pose(1100).boot, CGPoint(x: (held.x + 776) / 2, y: (held.y + 468) / 2)) < 0.001)
}

// MARK: Where the pointer takes it

@Test func thePointerTakesThePlugWhereItIs() {
    var plug = LoosePlug(bench)
    // The boards' hand on a plug at home, well inside.
    #expect(plug.area(0).insetBy(dx: 4, dy: 4).contains(CGPoint(x: 831, y: 401)))
    #expect(plug.area(0).contains(jack))
    plug.drag(from: CGPoint(x: 831, y: 401), to: CGPoint(x: 879, y: 444), now: 0)
    #expect(plug.area(0) == picture)
    plug.release(now: 1000)
    // Lying: from its boot to its tip.
    let area = plug.area(later)
    #expect(area.contains(CGPoint(x: 776, y: 468)))
    #expect(area.contains(CGPoint(x: 819, y: 465)))
    #expect(!area.contains(CGPoint(x: 776, y: 430)))
}

// MARK: Catching

@Test func aFallingPlugIsCaughtWhereItIs() {
    var plug = pulled(to: CGPoint(x: 879, y: 444))
    plug.release(now: 1000)
    let caught = plug.pose(1040), cable = plug.cable(1040)
    #expect(caught != bench.desk)
    let hand = CGPoint(x: caught.boot.x + 5, y: caught.boot.y - 8)
    plug.drag(from: hand, to: hand, now: 1040)
    #expect(plug.place == .held)
    // No jump, of the plug or its cable; then it stands up about the point the pointer holds.
    #expect(gap(plug.pose(1040).boot, caught.boot) < 0.001)
    #expect(plug.pose(1040).turn == caught.turn)
    #expect(zip(plug.cable(1040), cable).allSatisfy { gap($0, $1) < 0.001 })
    #expect(plug.pose(1040 + times.turn.ms).turn == -90)
}

@Test func aPlugOnTheDeskTurnsAboutThePointThePointerHolds() {
    var plug = pulled(to: CGPoint(x: 879, y: 444))
    plug.release(now: 1000)
    // 30 along the plug from its boot's end, lying.
    let turn = -4 * Double.pi / 180, hand = CGPoint(x: 776 + 30 * cos(turn), y: 468 + 30 * sin(turn))
    plug.drag(from: hand, to: hand, now: 5000)
    let up = plug.pose(later)
    #expect(gap(CGPoint(x: up.boot.x, y: up.boot.y - 30), hand) < 0.001)
}

@Test func aPlugSnappingHomeIsCaughtWhereItIs() {
    var plug = pulled(to: CGPoint(x: 845, y: 411))
    plug.release(now: 1000)
    let boot = plug.pose(1020).boot, hand = CGPoint(x: boot.x, y: boot.y - 10)
    plug.drag(from: hand, to: hand, now: 1020)
    #expect(plug.place == .held)
    #expect(gap(plug.pose(1020).boot, boot) < 0.001)
}

@Test func theLampDimsFromTheLightItHad() {
    var plug = pulled(to: CGPoint(x: 845, y: 411))
    plug.release(now: 1000)
    let landed = 1000 + times.land.ms
    plug.drag(from: CGPoint(x: 831, y: 401), to: CGPoint(x: 879, y: 444), now: landed + 30)
    #expect(plug.lamp(landed + 30).lit > 0)
    #expect(plug.lamp(landed + 30).lit < 1)
    #expect(plug.lamp(later) == .dark)
}

// MARK: Reduce Motion

@Test func calmEveryMoveIsAtItsEndAtOnceButThePlugStillFollows() {
    var plug = LoosePlug(bench)
    plug.calm = true
    plug.drag(from: CGPoint(x: 831, y: 401), to: CGPoint(x: 879, y: 444), now: 0)
    #expect(plug.pose(0).boot == CGPoint(x: 870, y: 454))
    #expect(plug.lamp(0) == .dark)
    plug.release(now: 1000)
    #expect(plug.pose(1000) == bench.desk)
    plug.drag(from: CGPoint(x: 790, y: 467), to: CGPoint(x: 822, y: 400), now: 2000)
    #expect(plug.pose(2000).turn == -90)
    plug.release(now: 3000)
    #expect(plug.place == .home)
    #expect(plug.seat(3000) == LoosePlug.Seat(offset: .zero, scale: 1))
    #expect(plug.lamp(3000) == .lit)
}
