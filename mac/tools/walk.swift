// What VoiceOver meets on a sheet: role, name, value, state, one line per control, read from outside the app.
//   swift mac/tools/walk.swift foundation          (or kinds, menus, proof: the sheets in Snapshot.swift; or a screen board's state, S-…: the main window, V5-…: onboarding)
//   swift mac/tools/walk.swift menubar [state]     every menu item with its shortcut and state, the main window in that state (default S-4-transcript)
//   swift mac/tools/walk.swift layers              opens, uses and closes a menu, a dialog and an alert with keys and clicks posted to that
//                                                  process only, and says of each line of SPEC.md "Own menus, sheets and alerts" if it holds.
//                                                  About a minute, with its window in front: not while you type.
//   swift mac/tools/walk.swift S-7-lid-is-closed   (or S-7-a-part-is-missing, S-3-file-unreadable, S-3-silent-recording, anonymize)
//                                                  the main window's alert or dialog: its role and name, focus, Return or Escape; in anonymize Add Name over it, its field, Return and Escape
//   swift mac/tools/walk.swift shortcuts           real ⌘ keys posted to that process only, on a transcript (anonymize): ⌘N does nothing under
//                                                  a dialog, a menu or Settings; ⌘A, ⌘C, ⌘V edit the dialog's field, ⌘M minimizes, ⌘H hides, ⌥⌘E renames, ⌘W closes Settings, ⌘Q quits.
//                                                  Its window in front for some seconds; the pasteboard is put back.
//   swift mac/tools/walk.swift library-1000        the library's keys on 1 000 made-up rows: arrows, Home, End (the row scrolls into view),
//                                                  type-ahead, Return renames and Escape cancels, the row menu by VoiceOver
// Walks the copy at TRANSCRIBE_APP in snapshot mode, never the owner's app. Exits 1 at a control without a name.
// Needs Accessibility permission for the app that started this one (your terminal, or Claude).
import AppKit
import ApplicationServices

func stop(_ message: String) -> Never { print(message); exit(1) }
guard let bundle = ProcessInfo.processInfo.environment["TRANSCRIBE_APP"] else { stop("Set TRANSCRIBE_APP to the copy to walk.") }
guard AXIsProcessTrusted() else { stop("No Accessibility permission for this terminal.") }
let arguments = Array(CommandLine.arguments.dropFirst())
let menubar = arguments.first == "menubar"
let sheet = menubar ? arguments.dropFirst().first ?? "S-4-transcript" : arguments.first ?? "foundation"
let shortcuts = sheet == "shortcuts"

let app = Process(), output = Pipe()
app.executableURL = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "snap.sh")
app.environment = ProcessInfo.processInfo.environment.merging(
    ["TRANSCRIBE_APP": bundle, "APP_SNAPSHOT_PAGES": shortcuts ? "anonymize" : sheet, "APP_SNAPSHOT_WALK": "1", "SNAP_DIR": "/tmp/Transcribe-walk"]) { $1 }
app.standardOutput = output
try app.run()
var said = "", pid: pid_t?
while pid == nil, case let data = output.fileHandleForReading.availableData, !data.isEmpty {
    said += String(decoding: data, as: UTF8.self)
    pid = said.split(separator: "\n").first { $0.hasPrefix("SNAPSHOT walk ") }.flatMap { pid_t($0.dropFirst(14)) }
}
guard let pid else { stop("The app never opened the sheet:\n\(said)") }
defer { kill(pid, SIGTERM) }

func get(_ element: AXUIElement, _ name: String) -> AnyObject? {
    var value: AnyObject?
    AXUIElementCopyAttributeValue(element, name as CFString, &value)
    return value
}
func text(_ element: AXUIElement, _ name: String) -> String? { get(element, name).flatMap { "\($0)".isEmpty ? nil : "\($0)" } }

/// What VoiceOver's two actions make of a slider.
func step(_ slider: AXUIElement) {
    for action in [kAXIncrementAction, kAXDecrementAction] {
        let done = AXUIElementPerformAction(slider, action as CFString)
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        print("  \(action): \(done == .success ? text(slider, kAXValueDescriptionAttribute) ?? "no value" : "failed, \(done.rawValue)")")
    }
}

/// The element and all below it, each once. On macOS 27 a child can lead back to an element already met, and a walk down the
/// children would never end.
func tree(_ root: AXUIElement) -> [AXUIElement] {
    var seen: [CFHashCode: [AXUIElement]] = [:], found: [AXUIElement] = []
    func visit(_ element: AXUIElement) {
        let hash = CFHash(element)
        guard seen[hash]?.contains(where: { CFEqual($0, element) }) != true else { return }
        seen[hash, default: []].append(element)
        found.append(element)
        // A scroll bar's arrows are the system's, without names in every app.
        if text(element, kAXRoleAttribute) == kAXScrollBarRole { return }
        for child in get(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] { visit(child) }
    }
    visit(root)
    return found
}

let controls = [kAXButtonRole, kAXCheckBoxRole, kAXMenuButtonRole, kAXPopUpButtonRole, kAXRadioButtonRole, kAXSliderRole, kAXTextFieldRole, kAXTextAreaRole, kAXMenuItemRole, kAXProgressIndicatorRole]
var nameless = 0, count = 0
func walk(_ element: AXUIElement) {
    let role = text(element, kAXRoleAttribute) ?? "?", subrole = text(element, kAXSubroleAttribute)
    let name = text(element, kAXDescriptionAttribute) ?? text(element, kAXTitleAttribute)
    let heading = role == "AXHeading"
    if [kAXGroupRole, kAXRadioGroupRole, kAXTabGroupRole].contains(role), let name { print("\(role)  \(name)") }
    let windows = [kAXCloseButtonSubrole, kAXZoomButtonSubrole, kAXMinimizeButtonSubrole, kAXFullScreenButtonSubrole].contains(subrole ?? "")
    if controls.contains(role) && !windows || heading {
        count += 1
        if name == nil { nameless += 1 }
        let off = ((get(element, kAXSelectedAttribute) as? Bool) == true ? "  selected" : "") + ((get(element, kAXEnabledAttribute) as? Bool) == false ? "  disabled" : "")
        // A field says what is wrong with it in its help.
        let help = text(element, kAXHelpAttribute).map { "  (\($0))" } ?? ""
        print("\(role)\(subrole.map { " \($0)" } ?? "")  \(name ?? "NO NAME")\(text(element, kAXValueAttribute).map { "  = \($0)" } ?? "")\(help)\(off)")
    }
    if role == kAXSliderRole { step(element) }
}
if menubar {
    // One line per item: menu, title, shortcut, enabled. Two runs diffed say if a change lost a command.
    let modifiers = [(4, "⌃"), (2, "⌥"), (1, "⇧")]
    func items(_ menu: AXUIElement, _ path: String) {
        for item in get(menu, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
            let title = text(item, kAXTitleAttribute) ?? ""
            let flags = (get(item, kAXMenuItemCmdModifiersAttribute) as? Int) ?? 0
            let key = text(item, kAXMenuItemCmdCharAttribute) ?? (get(item, kAXMenuItemCmdGlyphAttribute) as? Int).map { "glyph \($0)" }
            let shortcut = key.map { k in modifiers.filter { flags & $0.0 != 0 }.map(\.1).joined() + (flags & 8 == 0 ? "⌘" : "") + k } ?? ""
            let off = (get(item, kAXEnabledAttribute) as? Bool) == false ? "  disabled" : ""
            if !title.isEmpty { print("\(path) > \(title)\(shortcut.isEmpty ? "" : "  \(shortcut)")\(off)") }
            for submenu in get(item, kAXChildrenAttribute) as? [AXUIElement] ?? [] { items(submenu, title.isEmpty ? path : "\(path) > \(title)") }
        }
    }
    RunLoop.current.run(until: Date().addingTimeInterval(1))
    guard let bar = get(AXUIElementCreateApplication(pid), kAXMenuBarAttribute) else { stop("No menu bar.") }
    for menu in get(bar as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
        let title = text(menu, kAXTitleAttribute) ?? "?"
        if title == "Apple" { continue }
        for submenu in get(menu, kAXChildrenAttribute) as? [AXUIElement] ?? [] { items(submenu, title) }
    }
    kill(pid, SIGTERM)
    exit(0)
}
let windows = get(AXUIElementCreateApplication(pid), kAXWindowsAttribute) as? [AXUIElement] ?? []
// A state of the main window (a screen's board) walks the main window.
let library = sheet == "library-1000"
/// The main window's own alerts and dialogs of today (S26 task 7).
let alerts = ["S-7-lid-is-closed", "S-7-a-part-is-missing", "S-3-file-unreadable", "S-3-silent-recording", "anonymize"].contains(sheet)
/// A step of onboarding, in the window of its own.
let onboarding = sheet.hasPrefix("V5-") || sheet.hasPrefix("onboarding-") ? windows.first { text($0, kAXIdentifierAttribute) == "onboarding" } : nil
guard let window = windows.first(where: { text($0, kAXTitleAttribute) == sheet }) ?? onboarding ?? (sheet.hasPrefix("S-") || library || alerts || shortcuts ? windows.first : nil) else { stop("No window called \(sheet).") }
if shortcuts || onboarding != nil {
    // Posted keys reach only the active app's key window, and the app cannot take the front from the owner's app by itself.
    // SwiftUI fills in an open dialog's part of the tree only at an activation after a first look at the tree.
    _ = tree(window)
    let process = AXUIElementCreateApplication(pid)
    // In front already (nobody uses the Mac): it needs to leave the front first, or there is no activation.
    if onboarding != nil, (get(process, kAXFrontmostAttribute) as? Bool) == true {
        AXUIElementSetAttributeValue(process, kAXHiddenAttribute as CFString, kCFBooleanTrue)
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        AXUIElementSetAttributeValue(process, kAXHiddenAttribute as CFString, kCFBooleanFalse)
    }
    AXUIElementSetAttributeValue(process, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
    AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
    RunLoop.current.run(until: Date().addingTimeInterval(1.5))
}
tree(window).forEach(walk)
print("\(nameless == 0 && count > 0 ? "PASS" : "FAIL") \(count) controls and headings, \(nameless) without a name")
var failed = nameless > 0 || count == 0
if sheet == "layers" || library || alerts || shortcuts { layers() }
kill(pid, SIGTERM)
exit(failed ? 1 : 0)

// MARK: - Layers

func layers() {
    let process = AXUIElementCreateApplication(pid)
    // A click posted to a process must say which window it is for, and where in it.
    let number = (CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID) as? [[String: Any]] ?? [])
        .first { $0[kCGWindowOwnerPID as String] as? pid_t == pid && $0[kCGWindowName as String] as? String == text(window, kAXTitleAttribute) ?? sheet }?[kCGWindowNumber as String] as? Int64 ?? 0
    typealias Place = @convention(c) (CGEvent, CGPoint) -> Void
    guard number != 0, let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGEventSetWindowLocation") else { stop("No way to click: Screen Recording permission?") }
    let place = unsafeBitCast(symbol, to: Place.self)
    var corner = CGPoint.zero
    if let value = get(window, kAXPositionAttribute) { AXValueGetValue(value as! AXValue, .cgPoint, &corner) }
    func pause(_ seconds: Double = 0.25) { RunLoop.current.run(until: Date().addingTimeInterval(seconds)) }
    func check(_ what: String, _ holds: Bool, _ found: @autoclosure () -> String = "") {
        print("\(holds ? "PASS" : "FAIL")  \(what)\(holds ? "" : ": \(found())")")
        if !holds { failed = true }
    }
    func role(_ element: AXUIElement) -> String { text(element, kAXSubroleAttribute).flatMap { $0.hasPrefix("AXApplication") ? $0 : nil } ?? text(element, kAXRoleAttribute) ?? "?" }
    func name(_ element: AXUIElement) -> String { text(element, kAXDescriptionAttribute) ?? text(element, kAXTitleAttribute) ?? (role(element) == kAXStaticTextRole ? text(element, kAXValueAttribute) : nil) ?? "" }
    func say(_ element: AXUIElement?) -> String { element.map { "\(role($0)) \(name($0))" } ?? "nothing" }
    func all(_ element: AXUIElement? = nil) -> [AXUIElement] { tree(element ?? window) }
    func find(_ called: String) -> AXUIElement? { all().first { name($0) == called && text($0, kAXRoleAttribute) != kAXGroupRole as String } }
    func layer(_ kind: String) -> AXUIElement? { all().first { role($0) == kind } }
    func focus() -> AXUIElement? { get(process, kAXFocusedUIElementAttribute).map { $0 as! AXUIElement } }
    func inside(_ element: AXUIElement?, _ kind: String) -> Bool {
        var at = element
        while let here = at {
            if role(here) == kind { return true }
            at = get(here, kAXParentAttribute).map { $0 as! AXUIElement }
        }
        return false
    }
    func key(_ code: CGKeyCode, _ flags: CGEventFlags = [], letters: String? = nil) {
        for down in [true, false] {
            guard let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down) else { continue }
            event.flags = flags
            if let letters { event.keyboardSetUnicodeString(stringLength: letters.utf16.count, unicodeString: Array(letters.utf16)) }
            event.postToPid(pid)
        }
        pause()
    }
    func write(_ letters: String) { for letter in letters { key(0, letters: String(letter)) } }
    func middle(_ element: AXUIElement) -> CGPoint {
        var point = CGPoint.zero, size = CGSize.zero
        if let value = get(element, kAXPositionAttribute) { AXValueGetValue(value as! AXValue, .cgPoint, &point) }
        if let value = get(element, kAXSizeAttribute) { AXValueGetValue(value as! AXValue, .cgSize, &size) }
        return CGPoint(x: point.x + size.width / 2, y: point.y + size.height / 2)
    }
    func click(_ point: CGPoint, times: Int64 = 1) {
        for type in [CGEventType.leftMouseDown, .leftMouseUp] {
            guard let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left) else { continue }
            event.setIntegerValueField(.mouseEventClickState, value: times)
            // As AppKit reads them: the window's number, and the place in it.
            event.setIntegerValueField(CGEventField(rawValue: 51)!, value: number)
            place(event, CGPoint(x: point.x - corner.x, y: point.y - corner.y))
            event.postToPid(pid)
            pause(0.05)
        }
        pause()
    }
    let space: CGKeyCode = 49, enter: CGKeyCode = 36, down: CGKeyCode = 125, up: CGKeyCode = 126, home: CGKeyCode = 115, end: CGKeyCode = 119, escape: CGKeyCode = 53, tab: CGKeyCode = 48
    func take(_ called: String) {
        if let opener = find(called) { AXUIElementSetAttributeValue(opener, kAXFocusedAttribute as CFString, kCFBooleanTrue) }
        pause()
        // A button takes no focus from accessibility: the sheet gives it to an opener, and Tab to what is in a dialog.
        if let number = ["Share": 18, "Add Speaker…": 19, "Trash…": 20][called] as CGKeyCode? { key(number, .maskCommand, letters: ["Share": "1", "Add Speaker…": "2", "Trash…": "3"][called]) }
        for _ in 0..<6 where focus().map(name) != called { key(tab) }
    }
    /// What has been done, so far.
    func done() -> String { all().map(name).first { $0.hasPrefix("Done:") }.map { String($0.dropFirst(5)) } ?? "?" }
    /// What the last step added to it.
    var before = ""
    func did() -> String {
        let now = done()
        defer { before = now }
        return now.hasPrefix(before) ? now.dropFirst(before.count).trimmingCharacters(in: .whitespaces) : now
    }
    if shortcuts {
        let n: CGKeyCode = 45, a: CGKeyCode = 0, c: CGKeyCode = 8, v: CGKeyCode = 9, right: CGKeyCode = 124, m: CGKeyCode = 46, h: CGKeyCode = 4, q: CGKeyCode = 12, comma: CGKeyCode = 43, w: CGKeyCode = 13, e: CGKeyCode = 14
        let kind = "AXApplicationDialog", running = NSRunningApplication(processIdentifier: pid)
        func share() { if let share = find("Share") { AXUIElementPerformAction(share, kAXPressAction as CFString) }; pause() }
        /// Share is only there with a transcript open: ⌘N (New Recording) would go back to the start page.
        func transcript() -> Bool { find("Share") != nil }
        func value() -> String { find("Label for Maria").flatMap { text($0, kAXValueAttribute) } ?? "no field" }
        let board = NSPasteboard.general
        let saved = board.pasteboardItems?.map { item in item.types.compactMap { type in item.data(forType: type).map { (type, $0) } } } ?? []
        if let field = find("Label for Maria") { AXUIElementSetAttributeValue(field, kAXFocusedAttribute as CFString, kCFBooleanTrue) }
        pause()
        key(n, .maskCommand)
        check("under a dialog ⌘N does nothing", layer(kind).map(name) == "Anonymize Transcript" && focus().map(name) == "Label for Maria", say(focus()))
        for code in [a, c] { key(code, .maskCommand) }
        key(right)
        key(v, .maskCommand)
        check("  ⌘A, ⌘C and ⌘V copy its text into its field", value() == "Person APerson A", value())
        board.clearContents()
        board.writeObjects(saved.map { types in
            let item = NSPasteboardItem()
            for (type, data) in types { item.setData(data, forType: type) }
            return item
        })
        key(escape)
        check("  the transcript is still open", layer(kind) == nil && transcript(), say(layer(kind)))

        key(e, [.maskCommand, .maskAlternate])
        let field = find("New title"), old = field.flatMap { text($0, kAXValueAttribute) }
        check("⌥⌘E opens the row’s field, with its title and the focus", old != nil && focus().map(name) == "New title", say(focus()))
        key(escape)
        check("  Escape: the field is gone, the title and the transcript stay", find("New title") == nil && transcript()
              && all().contains { role($0) == kAXButtonRole as String && name($0).hasPrefix((old ?? "?") + ",") }, say(focus()))

        share()
        key(n, .maskCommand)
        check("under a menu ⌘N does nothing", layer("AXMenu").map(name) == "Share", say(layer("AXMenu")))
        key(m, .maskCommand)
        pause(0.75)
        check("  ⌘M minimizes the window", get(window, kAXMinimizedAttribute) as? Bool == true)
        AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        pause(0.75)
        if layer("AXMenu") == nil { share() }
        key(h, .maskCommand)
        pause(0.75)
        check("  ⌘H hides the app", running?.isHidden == true)
        running?.unhide()
        AXUIElementSetAttributeValue(process, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        pause(0.75)
        // ⌥⌘H is left to MenuKeysTests: pressed for real it would hide the owner's other apps.
        if layer("AXMenu") != nil { key(escape) }
        check("  the transcript is still open", transcript())

        func settings() -> AXUIElement? { (get(process, kAXWindowsAttribute) as? [AXUIElement] ?? []).first { !CFEqual($0, window) } }
        key(comma, .maskCommand)
        pause(0.75)
        check("⌘, opens Settings", settings() != nil)
        key(n, .maskCommand)
        check("  in Settings ⌘N does nothing", transcript())
        key(w, .maskCommand)
        pause(0.5)
        check("  ⌘W closes Settings", settings() == nil, settings().flatMap { text($0, kAXTitleAttribute) } ?? "?")

        // Last, since it ends the app; checked before the walk's own kill.
        share()
        let menu = layer("AXMenu").map(name)
        key(q, .maskCommand)
        for _ in 0..<20 where running?.isTerminated == false { pause() }
        check("under a menu ⌘Q quits", menu == "Share" && running?.isTerminated != false, "menu \(menu ?? "none"), still running")
        return
    }
    if alerts {
        let kind = sheet == "anonymize" ? "AXApplicationDialog" : "AXApplicationAlertDialog"
        let title = ["S-7-lid-is-closed": "The microphone is silent", "S-7-a-part-is-missing": "whisper-cli is missing",
                     "S-3-file-unreadable": "Transcript can’t read the audio in “Intervju 14 november.m4a”",
                     "S-3-silent-recording": "The recording is silent"][sheet] ?? "Anonymize Transcript"
        pause(0.5)
        check("\(title) is an \(kind) with its name", layer(kind).map(name) == title, say(layer(kind)))
        check("  focus is in it", inside(focus(), kind), say(focus()))
        check("  the library behind is out of the tree", !all().contains { name($0).hasPrefix("Recording at 09:15") || name($0).hasPrefix("Försäkringssamtal,") })
        if sheet == "anonymize" {
            // More Tab stops before it than take() goes through: pressed as VoiceOver does.
            func addName() { if let button = find("Add Name…") { AXUIElementPerformAction(button, kAXPressAction as CFString) }; pause(0.5) }
            addName()
            check("Add Name opens over it, focus in its field", all().contains { role($0) == kind && name($0) == "Add Name" } && focus().map(name) == "Name", say(focus()))
            write("Eva")
            key(enter)
            pause(0.5)
            check("  Return adds the name and closes only Add Name", find("Label for Eva") != nil && layer(kind).map(name) == title, say(layer(kind)))
            check("  focus is back in Anonymize", inside(focus(), kind) && layer("AXApplicationDialog").map(name) == title, say(focus()))
            addName()
            key(escape)
            check("  Escape closes only Add Name", layer(kind).map(name) == title, say(layer(kind)))
            key(enter)
            pause(0.5)
            check("Return presses Anonymize: the words to check", find("Check these words") != nil, say(focus()))
            key(escape)
            pause(0.5)
            check("Escape closes it", layer(kind) == nil, say(layer(kind)))
        } else {
            key(sheet == "S-7-lid-is-closed" ? enter : escape)
            pause(0.5)
            check("\(sheet == "S-7-lid-is-closed" ? "Return" : "Escape") closes it", layer(kind) == nil, say(layer(kind)))
            check("  and the library is back in the tree", all().contains { name($0).hasPrefix("Recording at 09:15") })
        }
        return
    }
    if library {
        func rows() -> [AXUIElement] { all().filter { text($0, kAXRoleAttribute) == kAXButtonRole as String && inside($0, kAXScrollAreaRole as String) } }
        func chosen() -> AXUIElement? { rows().first { get($0, kAXSelectedAttribute) as? Bool == true } }
        func title(_ row: AXUIElement?) -> String { row.map { String(name($0).split(separator: ",").first ?? "") } ?? "none" }
        func frame(_ element: AXUIElement) -> CGRect {
            var point = CGPoint.zero, size = CGSize.zero
            if let value = get(element, kAXPositionAttribute) { AXValueGetValue(value as! AXValue, .cgPoint, &point) }
            if let value = get(element, kAXSizeAttribute) { AXValueGetValue(value as! AXValue, .cgSize, &size) }
            return CGRect(origin: point, size: size)
        }
        func shown(_ row: AXUIElement?) -> Bool {
            guard let row, let list = all().first(where: { role($0) == kAXScrollAreaRole as String }) else { return false }
            return frame(list).contains(frame(row))
        }
        func onList() -> Bool { focus().map { role($0) == kAXScrollAreaRole as String } == true }
        func choose(_ what: String, _ want: String) { check("\(what) chooses \(want)", title(chosen()) == want, title(chosen())) }
        guard let first = rows().first else { return check("rows", false, "none") }
        click(middle(first))
        choose("a click", "Veckomöte")
        check("  and the list has focus", onList(), say(focus()))
        key(down); choose("Down", "Recording at 09:15")
        key(up); choose("Up", "Veckomöte")
        key(up); choose("Up at the top", "Veckomöte")
        key(end)
        check("End chooses the last row (Veckomöte, 16 Nov 2025)", chosen().map(name)?.hasPrefix("Veckomöte, 16 Nov") == true, chosen().map(name) ?? "none")
        check("  and it scrolled into view", shown(chosen()), chosen().map { "\(frame($0))" } ?? "not in the tree")
        key(home)
        check("Home chooses the first row (Veckomöte, 10:30)", chosen().map(name)?.hasPrefix("Veckomöte, 10:30") == true, chosen().map(name) ?? "none")
        check("  and it scrolled into view", shown(chosen()), chosen().map { "\(frame($0))" } ?? "not in the tree")
        write("bud"); choose("typing “bud”", "Budget 2027")
        pause(1.1)
        write("v"); choose("typing “v” after a pause", "Veckomöte")
        check("  the next one down", shown(chosen()) && rows().firstIndex { get($0, kAXSelectedAttribute) as? Bool == true } ?? 0 > 0)
        key(home)
        key(enter)
        let field = find("New title")
        check("Return renames: a field with the title, focus in it", field.flatMap { text($0, kAXValueAttribute) } == "Veckomöte" && focus().map(name) == "New title", say(focus()))
        key(escape)
        check("  Escape: the field is gone, the title stays, focus is back on the list", find("New title") == nil && title(chosen()) == "Veckomöte" && onList(), say(focus()))
        key(enter)
        write(" x")
        check("  it can be written in", find("New title").flatMap { text($0, kAXValueAttribute) } == "Veckomöte x", find("New title").flatMap { text($0, kAXValueAttribute) } ?? "no field")
        key(enter)
        check("  Return in it: the field is gone, focus is back on the list", find("New title") == nil && onList(), say(focus()))
        key(down)
        if let row = chosen() { AXUIElementPerformAction(row, kAXShowMenuAction as CFString) }
        pause()
        check("VoiceOver’s Show Menu opens the row menu", layer("AXMenu").map(name) == "Recording at 09:15", say(layer("AXMenu")))
        check("  focus on its first line", focus().map(say) == "AXMenuItem Show in Finder", say(focus()))
        key(down)
        check("  Down lights Move to Trash", focus().map(say) == "AXMenuItem Move to Trash", say(focus()))
        key(escape)
        check("  Escape closes it, focus is back on the list", layer("AXMenu") == nil && onList(), say(focus()))
        key(enter)
        check("Return renames a recording with no transcript too", find("New title").flatMap { text($0, kAXValueAttribute) } == "Recording at 09:15", say(focus()))
        key(escape)
        check("  Escape: the field is gone, focus is back on the list", find("New title") == nil && title(chosen()) == "Recording at 09:15" && onList(), say(focus()))
        // A right-click opens the same menu where the pointer is; it needs the real pointer over the row (posted moves give no hover): by hand.
        return
    }
    let behind = ["Before", "Share", "Behind", "Speakers", "Detect", "Model", "Position", "Starred", "Add Speaker…", "Trash…"]
    let beside = find("Starred").map(middle) ?? .zero

    for (kind, opener, called) in [("AXMenu", "Share", "Share Transcript"), ("AXApplicationDialog", "Add Speaker…", "Add Speaker"), ("AXApplicationAlertDialog", "Trash…", "Move to Trash?")] {
        print("\n\(kind)")
        let spot = find(opener).map(middle) ?? .zero
        for (by, open) in [("click", { click(spot) }), ("Space", { key(space) }), ("Return", { key(enter) }), ("Down", { key(down) })] as [(String, () -> Void)] {
            take(opener)
            open()
            check("opens by \(by)", layer(kind).map(name) == called, say(layer(kind)))
            check("  focus is in it", inside(focus(), kind), say(focus()))
            key(escape)
            check("  Escape closes it", layer(kind) == nil)
            check("  focus is back on \(opener)", focus().map(name) == opener, say(focus()))
        }
        _ = did()

        take(opener)
        key(down)
        check("modal: \(text(layer(kind) ?? window, kAXRoleDescriptionAttribute) ?? "?")", get(layer(kind) ?? window, "AXModal") as? Bool == true)
        let reached = Set(all().map(name)).intersection(behind)
        check("nothing behind it in the accessibility tree", reached.isEmpty, "\(reached)")
        var stops: [String] = [], out: [String] = []
        for flags in [CGEventFlags(), .maskShift] {
            for _ in 0..<12 {
                key(tab, flags)
                let at = say(focus())
                if !stops.contains(at) { stops.append(at) }
                if !inside(focus(), kind), !out.contains(at) { out.append(at) }
            }
        }
        check("Tab and Shift-Tab stay in it (\(stops.joined(separator: ", ")))", out.isEmpty, "\(out)")
        let reach = ["AXApplicationDialog": ["Name of the speaker", "More…", "Cancel", "Add"], "AXApplicationAlertDialog": ["Cancel", "Move to Trash"]][kind] ?? []
        check("  and reach each control in it", reach.allSatisfy { name in stops.contains { $0.hasSuffix(" " + name) } })
        key(escape)
        _ = did()

        take(opener)
        key(down)
        click(beside)
        check("a click outside closes it", layer(kind) == nil)
        let cancel = ["AXMenu": "", "AXApplicationDialog": "Cancel", "AXApplicationAlertDialog": "Keep"][kind]!
        check("  and is \(cancel.isEmpty ? "nothing else" : cancel)", did() == cancel && text(find("Starred") ?? window, kAXValueAttribute) == "0", done())
        check("  focus is back on \(opener)", focus().map(name) == opener, say(focus()))

        take(opener)
        key(down)
        let other = (get(process, kAXWindowsAttribute) as? [AXUIElement] ?? []).first { !CFEqual($0, window) }
        if let other { AXUIElementPerformAction(other, kAXRaiseAction as CFString); AXUIElementSetAttributeValue(other, kAXMainAttribute as CFString, kCFBooleanTrue) }
        pause(0.5)
        check("the window losing focus closes it", other != nil && layer(kind) == nil, other == nil ? "no other window" : "open")
        AXUIElementPerformAction(window, kAXRaiseAction as CFString)
        AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
        pause(0.5)
        check("  and is \(cancel.isEmpty ? "nothing else" : cancel)", did() == cancel, done())
        check("  focus is back on \(opener)", focus().map(name) == opener, say(focus()))

        if kind == "AXMenu" {
            take(opener)
            key(down)
            func lit(_ what: String, _ want: String) { check("\(what) lights \(want)", focus().map(say) == "AXMenuItem \(want)", say(focus())) }
            lit("opening", "Copy Transcript")
            key(down)
            lit("Down (over a line that is off)", "Copy Summary")
            key(down)
            lit("Down (over a separator)", "Share…")
            key(up)
            lit("Up", "Copy Summary")
            key(end)
            lit("End", "Show in Finder")
            key(down)
            lit("Down at the end", "Copy Transcript")
            key(up)
            lit("Up at the start", "Show in Finder")
            key(home)
            lit("Home", "Copy Transcript")
            write("sa")
            lit("typing “sa”", "Save a Copy…")
            pause(1.1)
            write("copy s")
            lit("typing “copy s”", "Copy Summary")
            pause(1.1)
            key(enter)
            check("Return chooses it", did() == "Copy Summary", done())
            take(opener)
            key(space)
            key(end)
            key(space)
            check("Space chooses it", did() == "Show in Finder", done())
            take(opener)
            key(down)
            check("a line that is off is disabled", find("Copy Highlights").flatMap { get($0, kAXEnabledAttribute) as? Bool } == false)
            if let off = find("Copy Highlights") { click(middle(off)) }
            check("  and a click on it does nothing", layer(kind) != nil)
            if let line = find("Save a Copy…") { click(middle(line)) }
            check("a click chooses a line", did() == "Save a Copy…" && layer(kind) == nil, done())
            take(opener)
            key(down)
            if let line = find("Copy Transcript") { AXUIElementPerformAction(line, kAXPressAction as CFString) }
            pause()
            check("VoiceOver’s press chooses a line", did() == "Copy Transcript", done())
            take(opener)
            click(spot)
            click(spot)
            check("a click on its opener closes it", layer(kind) == nil && did().isEmpty, done())
            click(spot)
            click(spot, times: 2)
            check("the second click of a double-click does not", layer(kind) != nil)
            key(escape)
            take(opener)
            key(down)
            key(45, .maskCommand)
            check("no shortcut works under it", layer(kind) != nil)
            write("an")
            key(enter)
            pause(0.5)
            check("a line opens a dialog, and focus is in it", inside(focus(), "AXApplicationDialog"), say(focus()))
            key(escape)
            check("  and back on \(opener) after it", focus().map(name) == opener, say(focus()))
            _ = did()
        } else {
            take(opener)
            key(down)
            for code in [up, down, home, end] { key(code) }
            write("b")
            check("Up, Down, Home, End and letters stay in it", inside(focus(), kind), say(focus()))
            key(enter)
            check("Return presses the ink key", did() == (kind == "AXApplicationDialog" ? "Add" : "Trash") && layer(kind) == nil, done())
            check("  focus is back on \(opener)", focus().map(name) == opener, say(focus()))
            check("  and nothing was written behind it", all().contains { role($0) == kAXTextFieldRole && name($0) == "Behind" && (text($0, kAXValueAttribute) ?? "").isEmpty },
                  "\(all().filter { role($0) == kAXTextFieldRole }.map { "\(name($0)): \(text($0, kAXValueAttribute) ?? "")" })")
            take(opener)
            key(down)
            key(escape)
            check("Escape presses Cancel", did() == cancel, done())
            take(opener)
            key(down)
            take("Cancel")
            key(space)
            check("Space presses the key that has the focus", did() == cancel && layer(kind) == nil, done())
            take(opener)
            key(down)
            if let button = find(kind == "AXApplicationDialog" ? "Add" : "Move to Trash") { click(middle(button)) }
            check("a click presses a key", did() == (kind == "AXApplicationDialog" ? "Add" : "Trash"), done())
        }
        if kind == "AXApplicationDialog" {
            take(opener)
            key(down)
            take("Name of the speaker")
            write("ab")
            check("a field in it can be written in", find("Name of the speaker").flatMap { text($0, kAXValueAttribute) } == "ab", say(focus()))
            key(enter)
            check("  and Return there presses the ink key", did() == "Add", done())
            take(opener)
            key(down)
            take("Name of the speaker")
            key(escape)
            check("  and Escape there presses Cancel", did() == "Cancel", done())
            take(opener)
            key(down)
            take("More…")
            key(down)
            check("an alert opens over it", layer("AXApplicationAlertDialog").map(name) == "More" && inside(focus(), "AXApplicationAlertDialog"), say(focus()))
            let under = Set(all().map(name)).intersection(behind + ["Name of the speaker", "More…"])
            check("  with the dialog out of the accessibility tree", under.isEmpty, "\(under)")
            key(escape)
            check("  Escape closes only the alert", layer("AXApplicationAlertDialog") == nil && layer(kind) != nil)
            check("  focus is back on More…", focus().map(name) == "More…", say(focus()))
            key(escape)
            check("  Escape closes the dialog", layer(kind) == nil && did() == "Cancel", done())
            check("  focus is back on \(opener)", focus().map(name) == opener, say(focus()))
        }
    }
}
