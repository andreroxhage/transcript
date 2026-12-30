// grid: boards
import AppKit
import Combine
import SwiftUI
import TranscribeKit

// Onboarding V5 in its own window (ADR 0004, boards `V5-*`): 960 × 600, fixed, centred, our own frame with the traffic lights, all three
// on (owner, 2026-12-30); in full screen the 960 × 600 stand in the middle of the plate. The page of the step on screen, and under it
// the bar: a line at 504, the step dots at 56,549, a note after them, the keys right 24, top 530.
//
// The step contract, so each step's unit works in its own file only (never Models.swift, Snapshot.swift or this file):
// - Each step is a view in `Onboarding/<Name>Step.swift` that conforms to `OnboardingStepView`. It draws the whole window above the
//   bar, in the boards' window coordinates (its own frame is 960 × 600, top left 0,0), and reads `AppModel` from the environment.
//   `OnboardingWindow.page` picks it by `Onboarding.Step`.
// - Its state: `AppModel`'s onboarding block (Models.swift) has what the bar and other steps read (spoken languages, the speech model
//   choice, the grants and `recordingStep`, the summary download, `folderCheck`, `readyState`, `press`). What only the step needs
//   lives in the step's file: an `@Observable` class of its own (a shared instance, or `@State` in the view), or an `AppModel`
//   extension of computed values and functions.
// - Its snapshots: `snapshotStates` lists the `V5-*` boards it draws. For each, snapshot mode sets a new user's run on this step with
//   a new user's Mac (`Snapshot.onboarding`), calls `snapshot(_:in:)`, which sets the model and the step's own state as the board has
//   them, then opens this window and shoots it at 960 × 600. A new state is one name in the list and one case in `snapshot`; one
//   without a board is named `onboarding-…`.
// - The bar: the keys are `Onboarding.keys` for the step (ink key last, Return presses it). A key's act is the step's `press` if it
//   returns true, else `AppModel.act`; then the key leads on (`AppModel.follow`). `barNote` puts a note after the dots
//   (`V5-3-not-now`). A step's headline (`StepHead`, or `voiceOverStart` on its own) takes VoiceOver as it opens. A step without the
//   bar (step 7, which draws its own Get Started) says `showsBar` false and presses its key through `OnboardingWindow.press`.
// - What the window already does for the steps: Ollama asked on step 5, every 2 s while it does not answer (`AppModel.pollOllama`);
//   summaries dropped or added while the user has not reached them (`checkSummaries`); the lid read every 2 s while step 3's
//   `checksAgain`; on the window becoming key, the folder's write check, this Mac's free disk and models, Ollama, the grants and the
//   AI apps read again (`onboardingWindowBecameKey`); the grants also on the app becoming active. A stopped speech model's download
//   is announced by `AppModel`. Ending (Get Started, Escape) shows the main window and fades this one out over it (`Move.settle`),
//   from full screen once it is back on the desktop.
// - A new step's page fades in as the old one fades out (`Move.pageOut`, `pageIn`); the bar stays. Moves are `Move` tokens, once per
//   event; with Reduce Motion each step shows its still at once.

/// A step of onboarding, drawn by its own file (the contract above).
protocol OnboardingStepView: View {
    init()
    /// The boards this step draws in snapshot mode, and its states without a board (`onboarding-…`).
    static var snapshotStates: [String] { get }
    /// Snapshot mode only: the model and the step's own state as board `state` has them. The run is already on this step.
    static func snapshot(_ state: String, in model: AppModel)
    /// The bar under the step. Step 7 draws its own key and no bar.
    static var showsBar: Bool { get }
    /// A note in the bar after the dots.
    static func barNote(_ model: AppModel) -> String?
    /// A key's act done by the step itself: true, and `AppModel.act` is skipped. The key's lead follows either way.
    static func press(_ key: Onboarding.Key, in model: AppModel) -> Bool
}

extension OnboardingStepView {
    static var snapshotStates: [String] { [] }
    static func snapshot(_ state: String, in model: AppModel) {}
    static var showsBar: Bool { true }
    static func barNote(_ model: AppModel) -> String? { nil }
    static func press(_ key: Onboarding.Key, in model: AppModel) -> Bool { false }
}

struct OnboardingWindow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// `Move.windowIn`: once a launch, when it opens on the welcome.
    @State private var shown = OnboardingWindow.cameIn
    /// `Move.settle`: the run has ended and the window gives way; it keeps drawing the last step meanwhile.
    @State private var leaving = false
    /// The run has ended in full screen: `giveWay` waits until the window is back on the desktop.
    @State private var waitsForDesktop = false
    /// The way into full screen is under way: AppKit may not hear `toggleFullScreen` until it is in.
    @State private var enteringFullScreen = false
    /// A key pressed before then is not heard: a new step's keys wait until its page is in, so a double press never skips a step
    /// unseen.
    private static var answersFrom = Date.distantPast
    @State private var last: AppModel.OnboardingRun?

    /// Each step's file: the one place a step is tied to its view.
    static func view(of step: Onboarding.Step) -> any OnboardingStepView.Type {
        switch step {
        case .welcome: WelcomeStep.self
        case .languages: LanguageStep.self
        case .model: ModelStep.self
        case .recording: RecordingStep.self
        case .projects: ProjectsStep.self
        case .summaries: SummariesStep.self
        case .agents: AgentsStep.self
        case .ready: ReadyStep.self
        }
    }

    /// Every step's snapshot states, in the steps' order.
    static var snapshotStates: [String] { Onboarding.Step.allCases.flatMap { view(of: $0).snapshotStates } }

    /// A key of the bar or a step: the step's own act or the model's, then where the key leads.
    static func press(_ key: Onboarding.Key, in model: AppModel) {
        // A held Return presses once, not through the steps.
        if let event = NSApp.currentEvent, event.type == .keyDown, event.isARepeat { return }
        guard let run = model.onboarding, Date.now >= answersFrom else { return }
        if !view(of: run.step).press(key, in: model) { model.act(key) }
        model.follow(key)
    }

    /// The window, once it has shown: snapshot mode shoots it, and the menu bar keeps less while it is open.
    static weak var window: NSWindow?
    private static var cameIn = false
    /// The windows change places: the onboarding window closes before the main window has shown, and the app must not quit between.
    /// The main window's first appearance clears it.
    static var handingOver = false
    /// Quitting closes this window too, but leaves onboarding where it was for the next launch.
    static var quitting = false
    /// The close light closed it: no settle on a window that is already going.
    private static var closedHere = false

    /// Ollama's app starts or quits. Watched through the list of apps: macOS posts no launch or quit of an app that lives in the menu bar.
    private static let ollamaRuns = NSWorkspace.shared.publisher(for: \.runningApplications)
        .map { $0.contains { $0.bundleURL?.lastPathComponent == "Ollama.app" } }
        .removeDuplicates().dropFirst().eraseToAnyPublisher()

    private static let fullScreenMoves = Publishers.MergeMany(
        [NSWindow.willEnterFullScreenNotification, NSWindow.didEnterFullScreenNotification, NSWindow.didExitFullScreenNotification]
            .map { NotificationCenter.default.publisher(for: $0) })

    /// Get Model… while its window is behind the main one, or in the Dock.
    static func bringForward() {
        window?.deminiaturize(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    var body: some View {
        let run = model.onboarding ?? last
        ZStack(alignment: .topLeading) {
            if let run {
                let step = Self.view(of: run.step)
                page(step)
                    .frame(width: 960, height: 600, alignment: .topLeading)
                    // A new page: its pictures play once, as it opens. By its step dot, so the model's list comes into the
                    // languages' page (one dot) and the keys and the display stay.
                    .id(Self.pageKey(run))
                    .transition(.asymmetric(insertion: fade(.pageIn), removal: fade(.pageOut)))
                if step.showsBar {
                    OnboardingBar(run: run, note: step.barNote(model)).transition(.asymmetric(insertion: .identity, removal: fade(.pageOut)))
                }
            }
        }
        .frame(width: 960, height: 600, alignment: .topLeading)
        .opacity(shown ? 1 : 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Instrument.plate)
        .ignoresSafeArea()
        // The window's size is set on the window (`opened`): SwiftUI adds more than the title bar's inset to a fixed content size.
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
        .background(WindowChrome())
        .background(Hook(opened: opened, becameKey: becameKey, closed: closed))
        // Escape, once onboarding may end. Command-W, as File, with its Close, is not in the menu bar here: with the end's fade where it
        // may end, else as the close light.
        .background {
            Group {
                Button("") { if model.onboardingMayClose { model.endOnboarding() } }
                    .keyboardShortcut(.cancelAction)
                Button("") { if model.onboardingMayClose { model.endOnboarding() } else { Self.window?.performClose(nil) } }
                    .keyboardShortcut("w")
            }
            // Not `opacity(0)` with `accessibilityHidden`: VoiceOver still met two buttons without a name.
            .hidden()
        }
        .ownAlert(model.error?.failureReason ?? model.error?.errorDescription ?? "",
                  isOpen: Binding(get: { model.error != nil && run?.modelOnly == false }, set: { if !$0 { model.error = nil } }),
                  model.error?.recoverySuggestion ?? "")
        .modifier(FolderChangeHere(on: run?.modelOnly == false))
        .overlaysHere()
        .noInitialFocus()
        .probeWindow("onboarding")
        // Snapshots draw the window in front as the boards do.
        .transformEnvironment(\.appearsActive) { if Snapshot.voice != nil { $0 = true } }
        .windowMinimizeBehavior(.enabled)
        .navigationTitle(run?.modelOnly == true ? "Speech Model" : "Welcome to \(AppInfo.name)")
        .onChange(of: model.onboarding, initial: true) { _, now in if let now { last = now } else { settle() } }
        .onReceive(Self.fullScreenMoves) { note in
            guard let window = Self.window, note.object as? NSWindow === window else { return }
            switch note.name {
            case NSWindow.willEnterFullScreenNotification:
                enteringFullScreen = true
                // A fixed window may keep its size there: it fills the screen as one that can resize.
                window.styleMask.insert(.resizable)
            case NSWindow.didEnterFullScreenNotification:
                enteringFullScreen = false
                MenuBar.focus.fullScreen = true
                // After this notification: AppKit is still in the move while it posts it.
                if waitsForDesktop { DispatchQueue.main.async { window.toggleFullScreen(nil) } }
            default: // Out of it.
                enteringFullScreen = false
                MenuBar.focus.fullScreen = false
                window.styleMask.remove(.resizable)
                if waitsForDesktop { giveWay() }
            }
        }
        .onChange(of: run?.step) { Self.answersFrom = .now + (Move.pageIn.delay + Move.pageIn.ms) / 1000 }
        // Step 5: Ollama may start, get its model or quit at any time. Step 3: the lid changes without telling the app.
        .task(id: run?.step) { await model.recheckOllama() }
        .task(id: run?.step == .summaries && model.summaries.waitsForOllama) { await model.pollOllama() }
        .onReceive(Self.ollamaRuns) { _ in
            Task {
                await model.recheckOllama()
                // Its server ends a little after the app.
                try? await Task.sleep(for: .seconds(2))
                await model.recheckOllama()
            }
        }
        .task(id: run?.step == .recording && model.recordingStep.checksAgain) {
            while model.onboarding?.step == .recording, model.recordingStep.checksAgain,
                  (try? await Task.sleep(for: .seconds(2))) != nil { model.refreshRecordFacts() }
        }
        .onAppear {
            model.watchRecordFacts()
            if run?.atLaunch == true {
                // A restored main window: at launch, one window or the other (ADR 0004).
                dismissWindow(id: "main")
                Task { await model.checkSummaries() }
            }
            guard !shown else { return }
            Self.cameIn = true
            // Once a launch, on the welcome; snapshots show the still.
            guard run?.atLaunch == true, run?.step == .welcome, Snapshot.voice == nil,
                  let move = Move.windowIn.animation(reduceMotion: reduceMotion) else { shown = true; return }
            withAnimation(move) { shown = true }
        }
    }

    private func page(_ step: any OnboardingStepView.Type) -> AnyView { AnyView(step.init()) }

    /// Snapshots set their step after the window shows, and show it at once.
    private func fade(_ move: Move) -> AnyTransition {
        Snapshot.voice == nil ? AnyTransition.opacity.animation(move.animation(reduceMotion: reduceMotion)) : .identity
    }

    /// A run without dots (Get Model…) has one step.
    private static func pageKey(_ run: AppModel.OnboardingRun) -> AnyHashable {
        Onboarding.dots(run.step, in: run.steps).map { AnyHashable($0.number) } ?? AnyHashable(run.step)
    }

    /// The run has ended (Get Started, Escape). From full screen the window goes back to the desktop first, where the main window opens.
    private func settle() {
        guard !leaving else { return }
        leaving = true
        if !Self.closedHere, let window = Self.window, enteringFullScreen || window.styleMask.contains(.fullScreen) {
            waitsForDesktop = true
            if !enteringFullScreen { window.toggleFullScreen(nil) }
            // A move that fails is told only to the window's delegate, which is SwiftUI's: never a page left with dead keys.
            Task {
                try? await Task.sleep(for: .seconds(3))
                if waitsForDesktop { giveWay() }
            }
        } else {
            giveWay()
        }
    }

    /// The main window shows, and this one fades out over it, then goes; never a moment with no window. The whole window fades, not
    /// its content inside the plate.
    private func giveWay() {
        waitsForDesktop = false
        showMain()
        guard !Self.closedHere, Snapshot.voice == nil, let window = Self.window else { return close() }
        // AppKit fades the window, so `Move.settle` plays here by hand; it `stays` with Reduce Motion.
        let (x1, y1, x2, y2) = Move.settle.curve.controls
        // Above the main window while it fades, so it is seen to give way to it.
        window.level = .floating
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Move.settle.ms / 1000
            context.timingFunction = CAMediaTimingFunction(controlPoints: Float(x1), Float(y1), Float(x2), Float(y2))
            window.animator().alphaValue = 0
        } completionHandler: {
            MainActor.assumeIsolated {
                // A run that began during the fade (Get Model…) keeps this window.
                guard model.onboarding == nil else { return restore() }
                close()
            }
        }
    }

    private func opened(_ window: NSWindow) {
        Self.window = window
        // 960 × 600 with the title bar in it, fixed (decision 9); after `WindowChrome` has made the content full size.
        DispatchQueue.main.async { fixSize(window) }
        MenuBar.onboardingOpen = true
    }

    private func fixSize(_ window: NSWindow) {
        window.styleMask.remove(.resizable)
        window.setContentSize(NSSize(width: 960, height: 600))
        window.center()
    }

    private func becameKey() {
        DispatchQueue.main.async {
            guard let window = Self.window else { return }
            allowFullScreen(window)
            // Closed in full screen, it may open again as large as the screen.
            if !enteringFullScreen, !window.styleMask.contains(.fullScreen), window.frame.size != NSSize(width: 960, height: 600) { fixSize(window) }
        }
        model.onboardingWindowBecameKey()
    }

    /// The green light: full screen is the fixed window's only other size. SwiftUI's `windowFullScreenBehavior` leaves it off on a window
    /// that cannot resize, and turns it off again each time the window opens, so it is set after that.
    private func allowFullScreen(_ window: NSWindow) {
        window.collectionBehavior.remove(.fullScreenNone)
        window.collectionBehavior.insert(.fullScreenPrimary)
    }

    /// The close light: the end, as Get Started. At a launch before onboarding may end there is no app to go on to yet, so it quits
    /// and the next launch starts onboarding again (owner, 2026-12-30).
    private func closed() {
        MenuBar.onboardingOpen = false
        // Closed on its way back to the desktop, after the end: the main window now, or the app quits with its last window.
        if waitsForDesktop, !Self.quitting {
            Self.closedHere = true
            return giveWay()
        }
        guard let run = model.onboarding, !Self.quitting else { return }
        guard !run.atLaunch || model.onboardingMayClose else {
            // Not left to the last window's close: Settings may be open. After this close is done.
            DispatchQueue.main.async { NSApp.terminate(nil) }
            return
        }
        Self.closedHere = true
        // Now, not when the view hears of the end: AppKit may ask before that whether to quit with its last window.
        Self.handingOver = !MenuBar.mainOpen
        model.endOnboarding()
    }

    /// The main window first. The app quits with its last window, so it waits for the main window's first appearance unless that
    /// window is already there (Get Model…, snapshot mode).
    private func showMain() {
        Self.handingOver = !MenuBar.mainOpen
        if Snapshot.voice == nil { openWindow(id: "main") }
    }

    /// Then this one goes, ready to come back whole (Get Model…).
    private func close() {
        dismissWindow(id: "onboarding")
        restore()
    }

    private func restore() {
        (leaving, Self.closedHere, waitsForDesktop, enteringFullScreen) = (false, false, false, false)
        MenuBar.focus.fullScreen = false
        Self.window?.level = .normal
        Self.window?.alphaValue = 1
    }

    /// Finds the window it is in, and hears it become key and close.
    private struct Hook: NSViewRepresentable {
        let opened: (NSWindow) -> Void
        let becameKey: () -> Void
        let closed: () -> Void

        func makeNSView(context: Context) -> Probe { Probe() }
        func updateNSView(_ probe: Probe, context: Context) { (probe.opened, probe.becameKey, probe.closed) = (opened, becameKey, closed) }

        final class Probe: NSView {
            var opened: (NSWindow) -> Void = { _ in }
            var becameKey: () -> Void = {}
            var closed: () -> Void = {}

            override func viewDidMoveToWindow() {
                super.viewDidMoveToWindow()
                guard let window else { return }
                let center = NotificationCenter.default
                center.removeObserver(self)
                center.addObserver(self, selector: #selector(willClose), name: NSWindow.willCloseNotification, object: window)
                center.addObserver(self, selector: #selector(didBecomeKey), name: NSWindow.didBecomeKeyNotification, object: window)
                opened(window)
            }

            @objc private func willClose(_ note: Notification) { closed() }
            @objc private func didBecomeKey(_ note: Notification) { becameKey() }
        }
    }
}

/// Where files go's Choose Folder…, while the main window is not there to ask.
private struct FolderChangeHere: ViewModifier {
    let on: Bool

    func body(content: Content) -> some View {
        if on { content.folderChangeAlert(inSettings: false) } else { content }
    }
}

/// The headline at 56, 72 of a step whose page is a column of 340 beside a picture, and its line 8 under it.
struct StepHead: View {
    let title, line: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Typeset(title, .stepTitle, Instrument.ink).accessibilityAddTraits(.isHeader).voiceOverStart()
            Typeset(line, TypeStyle.Onboarding.stepLine, Instrument.ink2)
        }
        .frame(width: 340, alignment: .leading)
        .offset(x: 56, y: 72)
    }
}

extension View {
    /// VoiceOver goes here as the step opens: the key pressed is gone with its step. The keyboard's focus stays out (`noInitialFocus`).
    func voiceOverStart() -> some View { modifier(VoiceOverStart()) }
}

private struct VoiceOverStart: ViewModifier {
    @AccessibilityFocusState private var focused: Bool

    func body(content: Content) -> some View {
        // After this update: before it, the new page is not there for VoiceOver.
        content.accessibilityFocused($focused).onAppear { DispatchQueue.main.async { focused = true } }
    }
}

/// The bar under every step but the last: a line at 504, the step dots, a note, and the keys.
private struct OnboardingBar: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let run: AppModel.OnboardingRun
    let note: String?

    var body: some View {
        let keys = model.onboardingKeys.map { (id: $0.id(on: run.step), key: $0) }
        ZStack(alignment: .topLeading) {
            // The plate under the page, with its engraved line along the top.
            Instrument.plate
                .frame(width: 960, height: 96)
                .overlay(alignment: .top) { Instrument.barLine.frame(height: 1).offset(y: -1) }
                .overlay(alignment: .top) { Instrument.engraved.frame(height: 1).offset(y: -2) }
                .offset(y: 504)
                .accessibilityHidden(true)
            if let dots = Onboarding.dots(run.step, in: run.steps) {
                StepDots(number: dots.number, of: dots.of).offset(x: 56, y: 549)
            }
            if let note {
                Typeset(note, .body, Instrument.ink2)
                    .id(note)
                    .transition(.note(reduceMotion))
                    .offset(x: 184, y: 544)
            }
            // The boards center the caps; the walls hang under them.
            HStack(alignment: .top, spacing: 12) {
                ForEach(keys, id: \.id) { id, key in
                    BarKey(key: key, ink: id == keys.last?.id) { OnboardingWindow.press(key.key, in: model) }
                }
            }
            .frame(width: 960 - 24, alignment: .trailing)
            .frame(height: 52, alignment: .top)
            // The keys are the step's at once: only the page moves.
            .transaction { $0.animation = nil }
            .offset(y: 530)
        }
        .frame(width: 960, height: 600, alignment: .topLeading)
    }
}

/// "Step 3 of 7": done green, the current one ink, the rest off; one element for VoiceOver.
private struct StepDots: View {
    let number: Int
    let of: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 8) {
            ForEach(1...of, id: \.self) { index in
                Circle()
                    .fill((index < number ? Instrument.ready : index == number ? Instrument.ink : Instrument.dotOff)
                        .shadow(.inner(color: Instrument.dotShade, radius: 0.5, y: 1)))
                    .frame(width: 8, height: 8)
            }
        }
        // Snapshots set the run after the window shows: their dots stand.
        .animation(Snapshot.voice == nil ? Move.dotTurn.animation(reduceMotion: reduceMotion) : nil, value: number)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(number) of \(of)")
    }
}

/// A key of the bar (`KeySize.bar`): the ink key the main one, the others plain.
private struct BarKey: View {
    let key: Onboarding.BarKey
    let ink: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) { KeyLabel(key.key.title) }
            .buttonStyle(.key(ink ? .bar : .barPlain, ink ? .ink : .plain))
            .keyboardShortcut(ink && key.enabled ? .defaultAction : nil)
            .disabled(!key.enabled)
    }
}

/// Under onboarding the menu bar keeps only the app menu, Edit and Window: nothing that needs the library (ADR 0004). So while the
/// onboarding window is open and the main window is not, whichever window is key (Settings, none); beside the main window (Get
/// Model…), while the onboarding window is key.
enum MenuBar {
    static var onboardingOpen = false { didSet { refresh() } }
    /// The main window's content is there (ContentView appears and disappears).
    static var mainOpen = false { didSet { refresh() } }
    private static var less = false
    /// The onboarding window is key: only then does Window have its step's links (`OnboardingLinks`), never in the main window's.
    static let focus = Focus()

    @Observable final class Focus {
        fileprivate(set) var onboardingKey = false
        /// The onboarding window is in full screen: Window's item says Exit (`OnboardingFullScreen`).
        fileprivate(set) var fullScreen = false
    }

    static func refresh() {
        let key = NSApp.keyWindow.map { $0 === OnboardingWindow.window } ?? false
        if focus.onboardingKey != key { focus.onboardingKey = key }
        keepsLess(onboardingOpen && (!mainOpen || key))
    }

    private static func keepsLess(_ on: Bool) {
        less = on
        guard let items = NSApp.mainMenu?.items else { return }
        for item in items.dropFirst() {
            let hide = on && item.submenu !== NSApp.windowsMenu && item.title != "Edit"
            if item.isHidden != hide { item.isHidden = hide }
        }
    }

    /// From the app's start: which window is key, and every change SwiftUI makes to the menu bar.
    static func watch() {
        let center = NotificationCenter.default
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { _ in MainActor.assumeIsolated { refresh() } }
        }
        for name in [NSMenu.didAddItemNotification, NSMenu.didChangeItemNotification] {
            // Identities only: the notes come off the main actor.
            center.addObserver(forName: name, object: nil, queue: .main) { note in
                let menu = (note.object as AnyObject?).map(ObjectIdentifier.init)
                MainActor.assumeIsolated { if less, menu != nil, menu == NSApp.mainMenu.map(ObjectIdentifier.init) { keepsLess(true) } }
            }
        }
    }
}
