// grid: boards
import AppKit
import Observation
import SwiftUI
import TranscribeKit

/// One app in the Connect App sheet: a Claude client (`ClaudeLinks`) or an app Transcript connects through its config file (`AgentApp`).
enum ConnectableApp: Identifiable, Equatable {
    case claude(ClaudeLinks.Client)
    case app(AgentApp)

    var id: String { if case .app(let app) = self { app.id } else { name } }
    var name: String { switch self { case .claude(let client): client.rawValue; case .app(let app): app.name } }
    /// Claude Code is a command: it has no app of its own to take an icon from.
    var bundleIDs: [String] {
        switch self {
        case .claude(let client): client == .desktop ? [ConnectApps.claudeDesktopID] : []
        case .app(let app): app.bundleIDs
        }
    }
}

extension AgentHome {
    /// This launch's: a test copy never touches the real apps' settings.
    static let atLaunch = AgentHome(real: FileManager.default.homeDirectoryForCurrentUser, support: Engine.support,
                                    bundleID: Bundle.main.bundleIdentifier)
}

/// The AI apps on this Mac that Transcript connects with one click (boards `S-13-settings-ai-connect-app`, `V5-agents*`),
/// in the order of their names, so no app comes first; and the setup to copy for any other app.
@MainActor @Observable final class ConnectApps {
    static let shared = ConnectApps()
    static let claudeDesktopID = "com.anthropic.claudefordesktop"

    struct Link: Equatable {
        var state: ClaudeConnection.State = .notConnected
        /// Connected in this run: the app must start again to see it.
        var justConnected = false
        var problem: String?
        var connected: Bool { state == .connected }
    }

    /// The config-file apps found on this Mac, or connected.
    var found: [AgentApp] = []
    var links: [String: Link] = [:]
    var claudeDesktopFound = false
    /// The sheet, over Settings.
    var openInSettings = false

    /// Snapshot mode never reads or writes the owner's configs: the boards' apps, none connected, until a state says otherwise.
    init(home: AgentHome = .atLaunch) {
        self.home = home
        if snapshot { show(connected: false) }
    }

    /// A board's made-up state: Claude Desktop, ChatGPT, Grok Build and VS Code on this Mac (none with `none`), Grok Build connected,
    /// taken by another tool's server (`conflict`) or neither, the sheet open or not. Claude Code is `ClaudeLinks`'.
    func show(connected: Bool, none: Bool = false, conflict: Bool = false, open: Bool = false) {
        found = none ? [] : AgentApp.all.filter { ["chatgpt", "cursor", "vscode"].contains($0.id) }
        claudeDesktopFound = !none
        let grok = found.first { $0.id == "cursor" }?.name ?? ""
        links = connected ? ["cursor": Link(state: .connected)]
            : conflict ? ["cursor": Link(state: .taken(command: "/usr/local/bin/transcript"), problem: ClaudeConnection.conflict(app: grok))] : [:]
        openInSettings = open
    }

    subscript(app: AgentApp) -> Link {
        get { links[app.id] ?? Link() }
        set { links[app.id] = newValue }
    }

    /// Every app in the sheet, by name.
    var apps: [ConnectableApp] {
        let claude = ClaudeLinks.shared
        var apps = found.map(ConnectableApp.app)
        if claude.claude != nil || claude.code.connected { apps.append(.claude(.code)) }
        if claudeDesktopFound || claude.desktop.connected || claude.desktop.problem != nil { apps.append(.claude(.desktop)) }
        return apps.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func connected(_ app: ConnectableApp) -> Bool {
        switch app {
        case .claude(let client): ClaudeLinks.shared[client].connected
        case .app(let app): self[app].connected
        }
    }

    /// Settings' line beside Connect App…: which are connected.
    var summary: String? { AgentApp.connected(apps.filter(connected).map(\.name)) }

    /// The line under the apps: what went wrong, or what to do after connecting.
    var note: String? {
        let problems = found.compactMap { self[$0].problem }
        let restart = AgentApp.restart(found.filter { self[$0].justConnected && self[$0].connected })
        let lines = [ClaudeLinks.shared.note, problems.isEmpty ? restart : problems.joined(separator: " ")].compactMap(\.self)
        return lines.isEmpty ? nil : lines.joined(separator: " ")
    }

    @ObservationIgnored private let home: AgentHome
    private var snapshot: Bool { ProcessInfo.processInfo.environment["APP_SNAPSHOT"] != nil }

    /// Looks for the apps again (their app, or the folder of their config) and reads each one's config. An entry for a copy of this app
    /// that is gone points at this one again, as Claude Desktop's does; another tool's under Transcript's name stays, and the note says so.
    func refresh() async {
        guard !snapshot else { return }
        let binary = AgentSetup.binary, home = home
        let hasApp = { (id: String) in NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) != nil }
        var found: [AgentApp] = []
        for app in AgentApp.all {
            var link = self[app]
            link.problem = nil
            do {
                let before = try app.state(home: home.settings, binary: binary)
                link.state = try app.repair(home: home.settings, binary: binary)
                if before != link.state { link.justConnected = true }
                if case .taken = link.state { link.problem = ClaudeConnection.conflict(app: app.name) }
            } catch {
                link.state = .notConnected
                link.problem = problem(app, error, fix: Self.addYourself(app))
            }
            links[app.id] = link
            // A file problem alone lists no app: Codex CLI shares ChatGPT's file without ChatGPT.
            if link.state != .notConnected || app.isOnThisMac(home: home.real, hasApp: hasApp) { found.append(app) }
        }
        self.found = found
        claudeDesktopFound = hasApp(Self.claudeDesktopID)
            || FileManager.default.fileExists(atPath: ClaudeConnection.desktopConfig(home: home.real).deletingLastPathComponent().path)
        await ClaudeLinks.shared.refresh()
    }

    func connect(_ app: AgentApp) {
        self[app].problem = nil
        if !snapshot {
            do { try app.connect(home: home.settings, binary: AgentSetup.binary) } catch {
                self[app].problem = problem(app, error, fix: Self.addYourself(app))
                announce(self[app].problem ?? "")
                return
            }
        }
        self[app] = Link(state: .connected, justConnected: true)
        announce(note ?? "\(app.name) connected")
    }

    func disconnect(_ app: AgentApp) {
        self[app].problem = nil
        if !snapshot {
            do { try app.disconnect(home: home.settings) } catch {
                self[app].problem = problem(app, error, fix: "Remove Transcript in \(app.name)'s MCP settings.")
                announce(self[app].problem ?? "")
                return
            }
        }
        self[app] = Link()
        announce("\(app.name) disconnected")
    }

    /// Codex's file takes TOML, which the setup below is not: ChatGPT's own settings add it.
    private static func addYourself(_ app: AgentApp) -> String {
        app.config.hasSuffix(".toml") ? "Add Transcript in \(app.name)'s settings, under MCP servers, with the command below."
            : "Copy the setup below and paste it in yourself."
    }

    /// A file Transcript can't safely edit (comments, another form of its entry) is never written: `fix` says what the owner does instead.
    /// Nor is another tool's server under Transcript's name.
    private func problem(_ app: AgentApp, _ error: Error, fix: String) -> String {
        switch error as? ClaudeConnection.Failure {
        case .unreadable: "Transcript can't safely edit \(app.name)'s settings file, so it left it alone. \(fix)"
        case .taken: ClaudeConnection.conflict(app: app.name)
        case nil: "Transcript can't save \(app.name)'s settings. Check that you can edit \(Projects.shown(app.configURL(home: home.settings).deletingLastPathComponent().path)), then try again."
        }
    }

    /// VoiceOver reads what changed beside the key just pressed.
    private func announce(_ text: String) {
        guard let window = NSApp.keyWindow else { return }
        NSAccessibility.post(element: window, notification: .announcementRequested,
                             userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }
}

/// The Connect App sheet's inside: the AI apps on this Mac, each with Connect or Connected and Disconnect, then the setup for any other app.
struct ConnectAppSheet: View {
    var body: some View {
        let apps = ConnectApps.shared
        // Each time it opens: an app may have come since Settings last looked.
        Typeset("Connect App", .panelTitle, Instrument.ink).accessibilityAddTraits(.isHeader)
            .task { await apps.refresh() }
        if apps.apps.isEmpty {
            Typeset("No AI app Transcript can connect is on this Mac. Use the setup below.", .body, Instrument.ink2)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            SettingsSection(note: apps.note) {
                ForEach(apps.apps) { app in
                    SettingsRow {
                        HStack(spacing: 10) {
                            AppIcon(app: app)
                            Typeset(app.name, .body, Instrument.ink).lineLimit(1)
                        }
                    } control: {
                        ConnectControl(app: app)
                    }
                }
            }
        }
        SettingsSection("Any other app", note: Self.anyOther) {
            HStack(spacing: 12) {
                CommandField(name: "Command", command: AgentSetup.command(binary: AgentSetup.binary))
                CopySetupKey()
            }
        }
    }

    /// One sentence a line, as on the board: SwiftUI and WebKit break a full line in different places.
    /// Settings' boards (`S-13-*`, built) have the straight apostrophe.
    static let anyOther = "Paste the setup into the app's MCP settings.\nIf it asks for a command, use the line above."
}

extension ConnectableApp {
    /// Connect's and Disconnect's act, whichever kind of app.
    func connect() {
        switch self {
        case .claude(let client): Task { await ClaudeLinks.shared.connect(client) }
        case .app(let app): ConnectApps.shared.connect(app)
        }
    }

    func disconnect() {
        switch self {
        case .claude(let client): Task { await ClaudeLinks.shared.disconnect(client) }
        case .app(let app): ConnectApps.shared.disconnect(app)
        }
    }
}

/// Connect, or Connected and Disconnect, for one app: the sheet's rows and onboarding's.
struct ConnectControl: View {
    let app: ConnectableApp
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Connect and Connected with Disconnect give way to each other as a crossfade (`copied`), as the board's.
        let swap = AnyTransition.opacity.animation(Move.copied.animation(reduceMotion: reduceMotion))
        let links = ClaudeLinks.shared
        let busy = if case .claude(let client) = app { links[client].busy } else { false }
        if ConnectApps.shared.connected(app) {
            HStack(spacing: 12) {
                Typeset("Connected", .body, Instrument.ink2)
                    .lineLimit(1)
                    .padding(.bottom, 2) // grid: ok level with the key's label, above its lip
                Button { app.disconnect() } label: { KeyLabel("Disconnect") }
                    .buttonStyle(.key(.small))
                    .fixedSize()
                    .accessibilityLabel("Disconnect \(app.name)")
                    .disabled(busy || app == .claude(.code) && links.claude == nil)
            }
            .transition(swap)
        } else {
            Button { app.connect() } label: { KeyLabel(busy ? "Connecting…" : "Connect") }
                .buttonStyle(.key(.small))
                .fixedSize()
                .accessibilityLabel(busy ? "Connecting \(app.name)" : "Connect \(app.name)")
                .disabled(busy)
                .transition(swap)
        }
    }
}

/// Copy Setup: copies the setup as JSON; as CopyKey, a check stands before its words for 1.5 s (`Move.copied`), from the last press,
/// and VoiceOver says "Copied" (decision 21). The key keeps its place and width: the copied key lies over it, growing to the left.
struct CopySetupKey: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var copied: Bool
    @State private var presses = 0

    /// `copied`: snapshot mode, the board's still.
    init(copied: Bool = false) { _copied = State(initialValue: copied) }

    var body: some View {
        Button {} label: { key(copied: false) }
            .buttonStyle(.key(.small))
            .fixedSize()
            .hidden()
            .accessibilityHidden(true)
            .overlay(alignment: .trailing) {
                Button {
                    model.copy(AgentApp.setup(binary: AgentSetup.binary))
                    presses += 1
                    withAnimation(Move.copied.animation(reduceMotion: reduceMotion)) { copied = true }
                    AccessibilityNotification.Announcement("Copied").post()
                } label: { key(copied: copied) }
                    .buttonStyle(.key(.small))
                    .fixedSize()
                    .help("Copy the setup as JSON, to paste into the app’s MCP settings")
            }
            .task(id: presses) {
                guard presses > 0 else { return }
                let press = presses
                try? await Task.sleep(for: .seconds(1.5))
                // Gone, or 1.5 s on: the check goes. A new press has its own wait.
                guard presses == press else { return }
                withAnimation(Move.copied.animation(reduceMotion: reduceMotion)) { copied = false }
            }
    }

    private func key(copied: Bool) -> some View {
        KeyLabel("Copy Setup", icon: copied ? .check : nil, iconSize: 12)
    }
}

/// The app's own icon, as macOS shows it; Claude Code, a command, gets the terminal glyph, and an app macOS gives no icon the boards'
/// blank tile, as snapshots draw every app: never this Mac's.
struct AppIcon: View {
    let app: ConnectableApp

    var body: some View {
        Group {
            if app == .claude(.code) {
                GlyphImage(.terminal).foregroundStyle(Instrument.ink2)
            } else if ProcessInfo.processInfo.environment["APP_SNAPSHOT"] == nil,
                      let url = app.bundleIDs.lazy.compactMap({ NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }).first {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable()
            } else {
                RoundedRectangle(cornerRadius: Instrument.appTileRadius).fill(Instrument.track)
                    .frame(width: 18, height: 18) // grid: ok the board's `.ca-ic` tile inside its 20 pt box
            }
        }
        .frame(width: 20, height: 20)
        .accessibilityHidden(true)
    }
}

/// The key that opens the sheet, in Settings' AI apps row.
struct ConnectAppKey: View {
    let isOpen: Binding<Bool>

    var body: some View {
        Button { isOpen.wrappedValue = true } label: { KeyLabel("Connect App…") }
            .buttonStyle(.key(.small))
            .fixedSize()
            .opens(isOpen)
            .help("Connect an AI app on this Mac, or copy the setup for any other app that speaks MCP")
    }
}

extension View {
    /// The Connect App sheet, over this window.
    func connectAppSheet(isOpen: Binding<Bool>) -> some View {
        ownDialog("Connect App", isOpen: isOpen, width: 520, keys: [.init("Done", .ink)]) { ConnectAppSheet() }
    }
}
