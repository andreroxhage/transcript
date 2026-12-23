// grid: boards
import SwiftUI
import TranscribeKit

/// Step 6, AI apps (`V5-agents*`): on the left what AI apps may read, per project (Off, Anonymized, All; decision 19: Off until the
/// owner turns it on); on the right, in the well, the display showing what an app reads, the AI apps on this Mac with Connect, and the
/// setup for any other app. As `ConnectApps` in Settings, inline (no Connect App dialog). The display lights once as the step opens
/// and on its events, a project going from all off to read and an app connected; with Reduce Motion it stands lit.
struct AgentsStep: OnboardingStepView {
    static let snapshotStates = ["V5-agents", "V5-agents-all-off", "V5-agents-long-names", "V5-agents-many-projects", "V5-agents-multi",
                                 "V5-agents-no-apps", "V5-agents-one-app", "V5-agents-setup-copied"]

    var body: some View {
        let projects = ProjectStore.shared.projects.list
        let counts = TranscriptCounts.shared
        ZStack(alignment: .topLeading) {
            StepHead(title: "Let AI apps read transcripts", line: "Only the projects you allow, on this Mac.")
            Typeset("What AI apps can read", .group, Instrument.ink2)
                .accessibilityAddTraits(.isHeader)
                .offset(x: 56, y: 160)
            ProjectReach(projects: projects, counts: counts.counts)
                .offset(x: 56, y: 184)
            Typeset("An online AI app sends what it reads to its model. A local one, such as LM Studio, keeps it on this Mac.", .body, Instrument.ink2)
                .frame(width: 340, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .offset(x: 56, y: ProjectReach.noteTop(count: projects.count))
            AppsWell(reads: projects.contains { $0.agents.reach != .off }, copied: Self.showsCopied)
                .offset(x: 440, y: 48)
        }
        .frame(width: 960, height: 600, alignment: .topLeading)
        // Both as the step opens. The apps again each time the window becomes key (OnboardingWindow).
        .task { await counts.count(projects) }
        .task { await ConnectApps.shared.refresh() }
    }

    /// Snapshot mode: Copy Setup's check, as `V5-agents-setup-copied` has it.
    private static var showsCopied = false

    static func snapshot(_ state: String, in model: AppModel) {
        let fixture = Fixture(state)
        ProjectStore.shared.show(fixture.projects)
        TranscriptCounts.shared.counts = fixture.counts
        let apps = ConnectApps.shared
        ClaudeLinks.shared.show(connected: false, claudeFound: fixture.claude)
        apps.show(connected: false, none: fixture.apps.isEmpty)
        apps.found = AgentApp.all.filter { fixture.apps.contains($0.id) }
        apps.claudeDesktopFound = fixture.claude
        if fixture.claude { ClaudeLinks.shared.desktop = .init(state: .connected) }
        if state == "V5-agents-one-app" { apps.links["chatgpt"] = .init(state: .connected, justConnected: true) }
        showsCopied = state == "V5-agents-setup-copied"
    }

    /// The boards' made-up projects, their transcripts and the apps on the made-up Mac. Paths in this Mac's home, never read.
    private struct Fixture {
        var projects: Projects
        var counts: [UUID: Int] = [:]
        var apps = ["chatgpt", "cline", "cursor", "lmstudio", "vscode"]
        var claude = true

        init(_ state: String) {
            let rows: [(String, Int, Project.AgentAccess.Reach)] = switch state {
            case "V5-agents-all-off": [("Weekly check-ins", 12, .off), ("Client interviews", 8, .off), ("Team retros", 5, .off)]
            case "V5-agents-multi": [("Weekly check-ins", 12, .all), ("Client interviews", 8, .anonymized), ("Team retros", 5, .off)]
            case "V5-agents-many-projects":
                [("Weekly check-ins", 12, .all), ("Client interviews", 8, .anonymized), ("Team retros", 5, .off), ("Board meetings", 4, .off),
                 ("Research interviews", 21, .anonymized), ("Sales calls", 9, .off), ("One-on-ones", 17, .off), ("Hiring", 6, .off)]
            case "V5-agents-long-names": [("Quarterly reviews with the board and the auditors, 2026", 143, .anonymized)]
            default: [("Weekly check-ins", 12, .anonymized)]
            }
            let home = NSHomeDirectory() + "/Projekt/"
            projects = Projects(Project(name: rows[0].0, folder: home + rows[0].0))
            for row in rows.dropFirst() { _ = try? projects.add(name: row.0, folder: home + row.0) }
            for (project, row) in zip(projects.list, rows) {
                projects.setReach(project.id, to: row.2)
                counts[project.id] = row.1
            }
            switch state {
            case "V5-agents-long-names": apps = ["chatgpt", "devin", "cursor", "lmstudio", "vscode"]
            case "V5-agents-one-app": (apps, claude) = (["chatgpt"], false)
            case "V5-agents-no-apps": (apps, claude) = ([], false)
            default: break
            }
        }
    }
}

/// The step's own numbers.
private enum AgentsLook {
    /// With 4 or more projects the rows tighten and the list scrolls between 184 and 416.
    static let tight = 4
    /// The well holds 7 apps and Any other app. With more the apps scroll, 6 rows of 35 and half of the next, so a row is cut at the foot.
    static let apps = 7
    static let appsHeight: CGFloat = 6 * 35 + 17
}

/// The transcripts in each project's folder, as AI apps find them (`TranscriptFiles`), not counting Anonymize's copies. Read off the
/// main thread; snapshots set them.
@MainActor @Observable final class TranscriptCounts {
    static let shared = TranscriptCounts()
    var counts: [UUID: Int] = [:]

    func count(_ projects: [Project]) async {
        guard Snapshot.voice == nil else { return }
        let folders = projects.map { ($0.id, $0.folder) }
        counts = await Task.detached {
            Dictionary(uniqueKeysWithValues: folders.map { ($0.0, TranscriptFiles.originals(in: $0.1)) })
        }.value
    }
}

/// One row a project: its name and transcripts, and what AI apps may read in it. With 4 or more, tighter rows that scroll.
private struct ProjectReach: View {
    let projects: [Project]
    let counts: [UUID: Int]
    @Environment(AppModel.self) private var model

    /// The note 16 under the last project; under the scrolling list's foot with 4 or more.
    static func noteTop(count: Int) -> CGFloat { count >= AgentsLook.tight ? 432 : CGFloat(200 + 64 * count) }

    var body: some View {
        let tight = projects.count >= AgentsLook.tight
        let rows = VStack(spacing: 0) {
            ForEach(projects) { project in
                row(project)
                    .padding(.vertical, tight ? 6 : 12)
                    .overlay(alignment: .top) { Instrument.barLine.frame(height: 1) }
                    .padding(.top, 1)
            }
        }
        .padding(.bottom, 1)
        .overlay(alignment: .bottom) { Instrument.barLine.frame(height: 1) }
        .frame(width: 340)
        if tight {
            ScrollView { rows }
                .scrollIndicators(.automatic)
                .frame(width: 340, height: 232)
        } else {
            rows
        }
    }

    private func row(_ project: Project) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                // Cut at the end; VoiceOver and the tip read the whole name.
                Typeset(project.name, .label, Instrument.ink).lineLimit(1).truncationMode(.tail).help(project.name)
                Typeset(Self.transcripts(counts[project.id]), .body, Instrument.ink2).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            Choice("What AI apps can read in \(project.name)", selection: model.reach(of: project.id),
                   options: [.init("Off", Project.AgentAccess.Reach.off, width: 44), .init("Anonymized", .anonymized, width: 100), .init("All", .all, width: 44)],
                   look: .track(first: 44))
                .fixedSize()
        }
    }

    private static func transcripts(_ count: Int?) -> String {
        guard let count else { return " " }
        return count == 1 ? "1 transcript" : "\(count) transcripts"
    }
}

/// The well on the right: the display, the AI apps on this Mac and any other app's setup, then what to do next.
private struct AppsWell: View {
    let reads: Bool
    let copied: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let apps = ConnectApps.shared
        ZStack(alignment: .topLeading) {
            ReadsDisplay(lit: reads, connected: apps.apps.filter(apps.connected).count).offset(x: 24, y: 24)
            Typeset("AI apps on this Mac", .group, Instrument.ink2)
                .accessibilityAddTraits(.isHeader)
                .offset(x: 24, y: 96)
            VStack(alignment: .leading, spacing: 0) {
                VStack(spacing: 0) {
                    if apps.apps.isEmpty {
                        Typeset("No AI apps found on this Mac.", .sheetNote, Instrument.ink2)
                            .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
                            .hairline()
                    }
                    if apps.apps.count > AgentsLook.apps {
                        ScrollView { VStack(spacing: 0) { rows(apps.apps) } }
                            .scrollIndicators(.automatic)
                            .frame(height: AgentsLook.appsHeight)
                    } else {
                        rows(apps.apps)
                    }
                    HStack(spacing: 10) {
                        GlyphImage(.terminal).foregroundStyle(Instrument.ink2).frame(width: 20, height: 20).accessibilityHidden(true)
                        Typeset("Any other app", .body, Instrument.ink).fixedSize()
                        CommandField(name: "Command", command: AgentSetup.command(binary: AgentSetup.binary), form: .sunk)
                        CopySetupKey(copied: copied).offset(y: Self.capCentred)
                    }
                    .frame(height: 34)
                    .hairline()
                    .padding(.bottom, 1)
                    .overlay(alignment: .bottom) { Instrument.barLine.frame(height: 1) }
                }
                if let note = apps.note {
                    Typeset(note, .note, Instrument.ink).fixedSize(horizontal: false, vertical: true).padding(.top, 7).transition(.note(reduceMotion))
                }
            }
            .frame(width: 448)
            .offset(x: 24, y: 120)
        }
        .frame(width: 496, height: 424, alignment: .topLeading)
        .background { CutIn(corner: 18) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("AI apps")
    }

    private func rows(_ apps: [ConnectableApp]) -> some View {
        ForEach(apps) { app in
            HStack(spacing: 10) {
                AppIcon(app: app)
                Typeset(app.name, .body, Instrument.ink).lineLimit(1).truncationMode(.tail).help(app.name)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ConnectControl(app: app).offset(y: Self.capCentred)
            }
            .frame(height: 34)
            .hairline()
        }
    }

    /// The boards centre a key's cap in its row; its wall hangs under it.
    private static let capCentred: CGFloat = 1.5

}

private extension View {
    /// A row's hairline along its top, `--line`.
    func hairline() -> some View {
        padding(.top, 1).overlay(alignment: .top) { Instrument.barLine.frame(height: 1) }
    }
}

/// The display: three lines of a transcript in holes, the names covered in the call's blue, as an app reads an Anonymized project.
/// Dark (each hole at .12, no blue) while every project is Off. It lights once (`Move.holeWake`, each hole later by its place along its
/// line and by its line), from what it showed: from nothing as the step opens, from its dark dots when a project goes from all off to
/// read, from .4 of its light when an app is connected. Back to all Off it dims over `Move.lamp`. Never through black.
private struct ReadsDisplay: View {
    let lit: Bool
    /// The apps connected: one more lights it, as the board's Connect does.
    let connected: Int
    @State private var since: Date?
    /// What it showed as the move began.
    @State private var from = From.nothing
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum From { case nothing, dark, lit }

    /// Each hole: its centre, and whether it is a name's.
    private struct Hole {
        let x, y: CGFloat
        let name: Bool
        let wait: Double

        /// Blue (a name, lit) and how bright.
        func look(lit: Bool) -> (blue: Bool, opacity: Double) { (lit && name, lit ? name ? 0.95 : 0.55 : 0.12) }
    }

    /// The board's lines: a hole every 8 pt, its rows' lengths, the word gaps where a wave crosses .86, and the names' spans.
    private static let holes: [Hole] = {
        let rows: [(y: CGFloat, length: CGFloat, name: ClosedRange<CGFloat>)] = [(12, 420, 12...60), (28, 364, 196...244), (44, 404, 84...132)]
        var holes: [Hole] = []
        for (line, row) in rows.enumerated() {
            for x in stride(from: CGFloat(12), through: 12 + row.length, by: 8) where sin(x * 0.9 + row.y * 0.3 + 1) <= 0.86 {
                holes.append(Hole(x: x, y: row.y, name: row.name.contains(x), wait: Double(x - 12) * 1.2 + Double(line) * 120))
            }
        }
        return holes
    }()

    private static let longest = (holes.map(\.wait).max() ?? 0) + Move.holeWake.ms

    var body: some View {
        TimelineView(.animation(paused: since == nil)) { timeline in
            let elapsed = since.map { timeline.date.timeIntervalSince($0) * 1000 }
            Canvas { context, _ in
                for hole in Self.holes {
                    let to = hole.look(lit: lit)
                    // Dimming: every hole at once, as a lamp. Lighting: each by its place.
                    let done = elapsed.map { lit ? MotionCurve.out.progress(at: $0, duration: Move.holeWake.ms, delay: hole.wait)
                                                 : Move.lamp.curve.progress(at: $0, duration: Move.lamp.ms) } ?? 1
                    let start: (blue: Bool, opacity: Double) = switch from {
                    case .nothing: (to.blue, 0)
                    case .dark: hole.look(lit: false)
                    case .lit: lit ? (to.blue, 0.4 * to.opacity) : hole.look(lit: true)
                    }
                    // Only from nothing does a hole grow, from .4 of its size.
                    let size = 3.4 * (from == .nothing ? 0.4 + 0.6 * CGFloat(done) : 1)
                    let parts = start.blue == to.blue ? [(to.blue, start.opacity + (to.opacity - start.opacity) * done)]
                        : [(start.blue, start.opacity * (1 - done)), (to.blue, to.opacity * done)]
                    for (blue, opacity) in parts where opacity > 0 {
                        let color = blue ? Instrument.gb : Instrument.Onboarding.voice
                        context.drawLayer { context in
                            context.opacity = opacity
                            context.addFilter(.shadow(color: color, radius: 2.5))
                            context.fill(Path(ellipseIn: CGRect(x: hole.x - size / 2, y: hole.y - size / 2, width: size, height: size)), with: .color(color))
                        }
                    }
                }
            }
        }
        .frame(width: 448, height: 56)
        .background { Opening(.display, corner: 16, round: 11.2) }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isImage)
        .accessibilityLabel(lit ? "Picture: a transcript as an AI app reads it, the names covered" : "Picture: AI apps read nothing")
        .onAppear { if lit { play(from: .nothing) } }
        .onChange(of: lit) { _, now in play(from: now ? .dark : .lit) }
        .onChange(of: connected) { before, now in if now > before, lit { play(from: .lit) } }
        .task(id: since) {
            guard since != nil, (try? await Task.sleep(for: .milliseconds(Int(lit ? Self.longest : Move.lamp.ms)))) != nil else { return }
            since = nil
        }
    }

    /// Once: snapshots and Reduce Motion show the still at once.
    private func play(from: From) {
        guard Snapshot.voice == nil, Move.holeWake.animation(reduceMotion: reduceMotion) != nil else { return }
        (self.from, since) = (from, .now)
    }
}
