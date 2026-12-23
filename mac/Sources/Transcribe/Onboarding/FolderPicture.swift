// grid: boards
import SwiftUI
import TranscribeKit

/// Step 4's picture (`V5-files`, `V5-4-*`): the projects' folders in a cut-in well, and three meetings above them. As the step opens,
/// each meeting drops into a folder: the folder opens (`Move.folderOpen`), takes it (`Move.cardDrop`), shuts (`Move.folderShut`) and
/// its count goes up (`Move.count`); then the meetings come back, so the picture ends on its still. Once; Reduce Motion and snapshots
/// show the still. A folder that is not there, or can't be written, takes no meeting.
struct FolderPicture: View {
    enum Look: Equatable { case open, gone, locked }

    struct Folder: Equatable {
        var name: String
        var count: Int
        var state: Projects.FolderState
        var look: Look { state.look }
    }

    let folders: [Folder]
    @Environment(\.frozenAt) private var frozenAt
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// When the drops began; nil before and after them.
    @State private var start: Date?
    /// The folders as the drops began: a project added while they play waits for their end, so no meeting jumps in mid-air.
    @State private var played: [Folder] = []

    var body: some View {
        let scene = Scene(start == nil ? folders : played)
        ZStack(alignment: .topLeading) {
            CutIn(corner: 18)
            TimelineView(.animation(minimumInterval: nil, paused: start == nil)) { context in
                let ms = frozenAt ?? start.map { context.date.timeIntervalSince($0) * 1000 } ?? 0
                if scene.layout.scrolls {
                    ScrollView(.vertical) { drawing(scene, at: ms) }.scrollIndicators(.never)
                } else {
                    drawing(scene, at: ms)
                }
            }
            .frame(width: 496, height: 424)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .circular))
        }
        .frame(width: 496, height: 424, alignment: .topLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isImage)
        .accessibilityLabel(label)
        .onAppear {
            guard Snapshot.voice == nil, frozenAt == nil, !reduceMotion, !scene.drops.isEmpty else { return }
            (played, start) = (folders, .now)
        }
        .task(id: start) {
            guard start != nil, (try? await Task.sleep(for: .milliseconds(Int(scene.end)))) != nil else { return }
            start = nil
        }
    }

    private var label: String {
        let each = folders.map { "\($0.name), \($0.state.pictureNote ?? Self.count($0.count))" }
        return "Folders of your projects, " + each.joined(separator: "; ")
    }

    static func count(_ n: Int) -> String { n == 0 ? "No meetings yet" : n == 1 ? "1 meeting" : "\(n) meetings" }

    private func drawing(_ scene: Scene, at ms: Double) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(scene.folders.indices, id: \.self) { index in
                FolderBack(folder: scene.folders[index], box: scene.layout.folders[index], tone: scene.tone(index))
            }
            ForEach(scene.cards.indices, id: \.self) { index in
                let card = scene.cards[index], at = scene.card(index, at: ms)
                MeetingCard(card: card)
                    .scaleEffect(at.scale, anchor: .bottom)
                    .rotationEffect(.degrees(at.tilt), anchor: .bottom)
                    .offset(x: card.x + at.x, y: card.y + at.y)
                    .opacity(at.opacity)
            }
            ForEach(scene.folders.indices, id: \.self) { index in
                let box = scene.layout.folders[index]
                FolderFront(folder: scene.folders[index], small: scene.layout.small, width: box.width, height: scene.layout.front,
                            counts: scene.counts(index, at: ms))
                    .modifier(Hinge(degrees: scene.hinge(index, at: ms)))
                    .offset(x: box.minX, y: box.maxY - scene.layout.front)
            }
        }
        .frame(width: 496, height: scene.height, alignment: .topLeading)
    }
}

// MARK: - The scene: where everything is, and where it is so many ms after the step opened

private struct Card {
    let x, y, width: CGFloat
    let title, date: String
    let lines: [(width: CGFloat, color: Color)]
    let tilt: Double

    /// Padding 10, title 15, date 14, each line 4 and 2 (the date's 3 below it falls in the first line's 4, as CSS's margins), padding 11.
    var height: CGFloat { 50 + 6 * CGFloat(lines.count) }
}

private struct Scene {
    struct Drop {
        let card, folder: Int
        let start: Double
        /// The card's bottom middle along a curve to the folder's mouth, then down behind the front, and how far along each point is.
        let points: [CGPoint]
        let lengths: [CGFloat]
        let scale: CGFloat
    }

    struct CardAt { var x: CGFloat = 0, y: CGFloat = 0, tilt: Double, scale: CGFloat = 1, opacity: Double = 1 }

    let folders: [FolderPicture.Folder]
    let layout: ProjectsLayout
    let cards: [Card]
    let drops: [Drop]
    /// The meetings come back to the top.
    let back: Double

    init(_ folders: [FolderPicture.Folder]) {
        self.folders = folders
        let layout = ProjectsLayout.for(count: folders.count)
        self.layout = layout
        let blue = Instrument.blue, other = Instrument.Onboarding.speakerOther
        cards = layout.small
            ? [Card(x: 30, y: 24, width: 104, title: "Check-in", date: "Mon 8 Dec", lines: [(70, blue), (56, other)], tilt: -2),
               Card(x: 196, y: 24, width: 104, title: "Retro", date: "Fri 12 Dec", lines: [(64, other), (74, blue)], tilt: 1.5),
               Card(x: 362, y: 24, width: 104, title: "Board", date: "Tue 9 Dec", lines: [(72, blue), (50, other)], tilt: 3)]
            : folders.count >= 3
            ? [Card(x: 24, y: 28, width: 140, title: "Check-in", date: "Mon 8 Dec", lines: [(96, blue), (70, other), (84, blue)], tilt: -2),
               Card(x: 178, y: 28, width: 140, title: "Retro", date: "Fri 12 Dec", lines: [(80, blue), (100, other), (64, blue)], tilt: 1.5),
               Card(x: 332, y: 28, width: 140, title: "Interview", date: "Thu 4 Dec", lines: [(90, other), (100, other), (60, other)], tilt: 3)]
            : [Card(x: 24, y: 28, width: 140, title: "Check-in", date: "Mon 8 Dec", lines: [(96, blue), (70, other), (84, blue)], tilt: -2),
               Card(x: 178, y: 28, width: 140, title: "Interview", date: "Thu 4 Dec", lines: [(90, other), (100, other), (64, other)], tilt: 1.5),
               Card(x: 332, y: 28, width: 140, title: "Check-in", date: "Mon 15 Dec", lines: [(80, blue), (96, other), (60, blue)], tilt: 3)]
        // Which folder each meeting drops into, and how far from its middle: only folders that are there and take files.
        let open = folders.indices.filter { folders[$0].look == .open }
        let aims: [(Int, CGFloat)] = switch open.count {
        case 0: []
        case 1: [(open[0], -12), (open[0], 0), (open[0], 12)]
        case 2: [(open[0], -8), (open[1], 0), (open[0], 10)]
        case 3: [(open[0], 0), (open[2], 0), (open[1], 0)]
        default: layout.small ? [(open[0], 0), (open[2], 0), (open[3], 0)] : [(open[0], 0), (open[2], 0), (open[1], 0)]
        }
        let cards = cards
        drops = aims.enumerated().map { k, aim in
            let card = cards[k], box = layout.folders[aim.0]
            // 3 under the card, as the board: it counts the date's 3.
            let from = CGPoint(x: card.x + card.width / 2, y: card.y + card.height + 3)
            let to = CGPoint(x: box.midX + aim.1, y: box.minY - 4)
            let rise = to.y - from.y
            let (c1, c2) = (CGPoint(x: from.x, y: from.y + 0.45 * rise), CGPoint(x: to.x, y: to.y - 0.45 * rise))
            var points = (0...200).map { n -> CGPoint in
                let t = CGFloat(n) / 200, a = (1 - t) * (1 - t) * (1 - t), b = 3 * (1 - t) * (1 - t) * t, c = 3 * (1 - t) * t * t, d = t * t * t
                return CGPoint(x: a * from.x + b * c1.x + c * c2.x + d * to.x, y: a * from.y + b * c1.y + c * c2.y + d * to.y)
            }
            let sunk = box.maxY - 8
            points += (1...40).map { CGPoint(x: to.x, y: to.y + (sunk - to.y) * CGFloat($0) / 40) }
            var lengths: [CGFloat] = [0]
            for (p, q) in zip(points, points.dropFirst()) { lengths.append(lengths.last! + hypot(q.x - p.x, q.y - p.y)) }
            return Drop(card: k, folder: aim.0, start: Move.firstDrop.delay + Move.dropEvery.delay * Double(k), points: points, lengths: lengths,
                        scale: min(1, (box.width - 28) / card.width))
        }
        back = Move.firstDrop.delay + Move.dropEvery.delay * Double(max(drops.count, 1) - 1) + Move.cardsBack.delay
    }

    /// The last meeting is back and every count with it.
    var end: Double { back + Move.cardBackEvery.delay * Double(cards.count - 1) + Move.cardBack.ms }

    var height: CGFloat { layout.scrolls ? (layout.folders.last?.maxY ?? 0) + 26 : 424 }

    /// The papers' line: blue and the other speaker's color by turns; one folder alone has the other's.
    func tone(_ index: Int) -> Color { folders.count > 1 && index.isMultiple(of: 2) ? Instrument.blue : Instrument.Onboarding.speakerOther }

    func card(_ index: Int, at ms: Double) -> CardAt {
        let card = cards[index]
        guard let drop = drops.first(where: { $0.card == index }) else { return CardAt(tilt: card.tilt) }
        let from = drop.start + Move.cardLeaves.delay, to = from + Move.cardDrop.ms, home = back + Move.cardBackEvery.delay * Double(index)
        if ms < from || ms >= home + Move.cardBack.ms { return CardAt(tilt: card.tilt) }
        if ms < to {
            let along = Move.cardDrop.curve.progress(at: ms - from, duration: Move.cardDrop.ms)
            let target = CGFloat(along) * drop.lengths.last!
            let at = drop.points[drop.lengths.firstIndex { $0 >= target - 1e-6 } ?? drop.points.count - 1]
            return CardAt(x: at.x - drop.points[0].x, y: at.y - drop.points[0].y, tilt: card.tilt * max(0, 1 - 2 * along),
                          scale: 1 + (drop.scale - 1) * CGFloat(along))
        }
        // Inside the folder until it comes back at the top, from 14 above.
        let back = Move.cardBack.curve.progress(at: ms - home, duration: Move.cardBack.ms)
        return CardAt(y: -14 * CGFloat(1 - back), tilt: card.tilt, opacity: back)
    }

    /// The front's turn: open as the meeting comes, shut as it is in.
    func hinge(_ index: Int, at ms: Double) -> Double {
        for drop in drops where drop.folder == index && ms >= drop.start && ms < drop.start + Move.folderShutAfter.delay + Move.folderShut.ms {
            let opened = Move.folderOpen.curve.progress(at: ms - drop.start, duration: Move.folderOpen.ms)
            let shut = Move.folderShut.curve.progress(at: ms - drop.start - Move.folderShutAfter.delay, duration: Move.folderShut.ms)
            return -52 * opened * (1 - shut)
        }
        return 0
    }

    /// Each count the folder shows during the drops, and how much it shows now: the next gives way as the front shuts on a meeting;
    /// the first comes back with the meetings.
    func counts(_ index: Int, at ms: Double) -> [(Int, Double)] {
        let folder = folders[index]
        let hits = drops.filter { $0.folder == index }.map { $0.start + Move.countHit.delay }
        guard !hits.isEmpty else { return [(folder.count, 1)] }
        let shown = { (from: Double) in MotionCurve.out.progress(at: ms - from, duration: Move.count.ms) }
        return (0...hits.count).map { j in
            let comes = j == 0 ? 1 : shown(hits[j - 1])
            let goes = j < hits.count ? shown(hits[j]) : shown(back)
            let returns = j == 0 ? shown(back) : 0
            return (folder.count + j, max(comes * (1 - goes), returns))
        }
    }
}

// MARK: - Parts

/// A box of CSS: its radii (top left, top right, bottom right, bottom left), its shadows outside and in, and its fill.
private struct Box {
    let rect: CGRect
    var radii: (CGFloat, CGFloat, CGFloat, CGFloat)

    init(_ rect: CGRect, _ r: CGFloat) { (self.rect, radii) = (rect, (r, r, r, r)) }
    init(_ rect: CGRect, _ radii: (CGFloat, CGFloat, CGFloat, CGFloat)) { (self.rect, self.radii) = (rect, radii) }

    func path(grown by: CGFloat = 0) -> Path {
        let r = { (radius: CGFloat) in radius > 0 ? max(0, radius + by) : 0 }
        return UnevenRoundedRectangle(topLeadingRadius: r(radii.0), bottomLeadingRadius: r(radii.3), bottomTrailingRadius: r(radii.2),
                                      topTrailingRadius: r(radii.1), style: .circular).path(in: rect.insetBy(dx: -by, dy: -by))
    }

    func draw(_ context: GraphicsContext, _ fill: GraphicsContext.Shading?, _ shades: [Shade] = []) {
        context.outside(shades) { path(grown: $0) }
        if let fill { context.fill(path(), with: fill) }
        context.drawLayer { layer in
            layer.clip(to: path())
            layer.insets(shades, in: rect, corners: Corners(topLeading: radii.0 / 0.7, topTrailing: radii.1 / 0.7,
                                                           bottomTrailing: radii.2 / 0.7, bottomLeading: radii.3 / 0.7))
        }
    }
}

/// A folder's tab and back, and two papers in it while it has meetings; or the dashed outline of one that is not there.
private struct FolderBack: View {
    let folder: FolderPicture.Folder
    let box: CGRect
    let tone: Color

    var body: some View {
        Canvas { context, _ in
            let (w, h) = (box.width, box.height)
            let tab = CGRect(x: 0, y: 0, width: (w * 0.4).rounded(.down), height: 24), back = CGRect(x: 0, y: 16, width: w, height: h - 16)
            guard folder.look != .gone else {
                var dashed = context
                dashed.opacity = 0.55
                let style = StrokeStyle(lineWidth: 1.5, dash: [4.5, 4.5])
                var top = Path()
                let t = tab.insetBy(dx: 0.75, dy: 0.75)
                top.move(to: CGPoint(x: t.minX, y: tab.maxY))
                top.addLine(to: CGPoint(x: t.minX, y: t.minY + 8.25))
                top.addArc(center: CGPoint(x: t.minX + 8.25, y: t.minY + 8.25), radius: 8.25, startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
                top.addLine(to: CGPoint(x: t.maxX - 8.25, y: t.minY))
                top.addArc(center: CGPoint(x: t.maxX - 8.25, y: t.minY + 8.25), radius: 8.25, startAngle: .degrees(270), endAngle: .degrees(0), clockwise: false)
                top.addLine(to: CGPoint(x: t.maxX, y: tab.maxY))
                dashed.stroke(top, with: .color(Instrument.ink2), style: style)
                dashed.stroke(Box(back.insetBy(dx: 0.75, dy: 0.75), (0, 9.25, 9.25, 9.25)).path(), with: .color(Instrument.ink2), style: style)
                return
            }
            let rim = Shade.inset(0, 0, 0, 0.5, Instrument.Onboarding.keyRim)
            Box(tab, (9, 9, 0, 0)).draw(context, .color(Instrument.dotOff), [rim])
            Box(back, (0, 10, 10, 10)).draw(context, .color(Instrument.dotOff), [rim])
            guard folder.count > 0 else { return }
            for inset in [16.0, 24] {
                let paper = CGRect(x: inset, y: inset - 10, width: w - 2 * inset, height: min(60, h - 60))
                Box(paper, 5).draw(context, .color(Instrument.sheet), [.box(0, 0, 0, 0.5, Instrument.Onboarding.keyRim)])
                Box(CGRect(x: paper.minX + 12, y: paper.minY + 10, width: paper.width * 0.4, height: 2), 1).draw(context, .color(tone))
            }
        }
        .frame(width: box.width, height: box.height)
        .offset(x: box.minX, y: box.minY)
    }
}

/// A meeting: paper with its title, its day, and lines in its speakers' colors.
private struct MeetingCard: View {
    let card: Card

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Typeset(card.title, TypeStyle.Onboarding.meetingTitle, Instrument.ink).lineLimit(1)
            Typeset(card.date, TypeStyle.Onboarding.meetingDay, Instrument.ink2)
            ForEach(card.lines.indices, id: \.self) { index in
                RoundedRectangle(cornerRadius: 1).fill(card.lines[index].color)
                    .frame(width: card.lines[index].width, height: 2)
                    .padding(.top, 4)
            }
        }
        .padding(EdgeInsets(top: 10, leading: 12, bottom: 11, trailing: 12))
        .frame(width: card.width, height: card.height, alignment: .topLeading)
        .background {
            Canvas { context, size in
                Box(CGRect(origin: .zero, size: size).insetBy(dx: 20, dy: 20), 8)
                    .draw(context, .color(Instrument.sheet), [.box(0, 0, 0, 0.5, Instrument.Onboarding.keyRim), .box(0, 6, 14, -6, Instrument.Onboarding.dropShadow)])
            }
            .padding(-20)
        }
    }
}

/// A folder's front, standing as a key's face with its name and count; flat where the folder can't be written; only words where it
/// is not there. Every count the drops show lies in one place, the one that shows now opaque.
private struct FolderFront: View {
    let folder: FolderPicture.Folder
    let small: Bool
    let width, height: CGFloat
    let counts: [(Int, Double)]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Typeset(folder.name, small ? .group : .label, Instrument.ink)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            switch folder.look {
            case .open:
                ZStack(alignment: .topLeading) {
                    ForEach(counts.indices, id: \.self) { index in
                        Typeset(FolderPicture.count(counts[index].0), .note, Instrument.ink2).lineLimit(1).fixedSize().opacity(counts[index].1)
                    }
                }
                .frame(height: 16, alignment: .topLeading)
            case .gone, .locked: Typeset(folder.state.pictureNote ?? "", .note, Instrument.ink)
            }
        }
        .padding(small ? EdgeInsets(top: 0, leading: 12, bottom: 10, trailing: 12) : EdgeInsets(top: 0, leading: 16, bottom: 14, trailing: 16))
        .frame(width: width, height: height, alignment: .bottomLeading)
        .background {
            if folder.look != .gone {
                Canvas { context, size in
                    let box = Box(CGRect(origin: .zero, size: size).insetBy(dx: 8, dy: 8), 10)
                    if folder.look == .locked {
                        box.draw(context, .style(Instrument.faceDown), [.box(0, 0, 0, 0.5, Instrument.Onboarding.keyRim), .inset(0, 2, 4, 0, Instrument.Onboarding.faceDownShade)])
                    } else {
                        box.draw(context, .style(Instrument.face), [.box(0, 3, 0, 0, Instrument.Onboarding.keyWall), .box(0, 0, 0, 0.5, Instrument.Onboarding.keyRim),
                                                                     .inset(0, 2, 1, 0, Instrument.Onboarding.faceShine)])
                    }
                }
                .padding(-8)
            }
        }
    }
}

/// CSS's rotateX about the bottom edge, in a perspective of 420.
private struct Hinge: GeometryEffect {
    var degrees: Double

    var animatableData: Double {
        get { degrees }
        set { degrees = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        guard degrees != 0 else { return ProjectionTransform() }
        var turn = CATransform3DIdentity
        turn.m34 = -1 / 420
        turn = CATransform3DRotate(turn, degrees * .pi / 180, 1, 0, 0)
        let edge = CATransform3DMakeTranslation(-size.width / 2, -size.height, 0)
        return ProjectionTransform(CATransform3DConcat(CATransform3DConcat(edge, turn), CATransform3DInvert(edge)))
    }
}
