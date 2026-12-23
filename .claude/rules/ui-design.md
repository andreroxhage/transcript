---
paths:
  - "mac/Sources/Transcribe/**/*.swift"
---

# UI design rules

Two looks live side by side until S35. Read `docs/DESIGN.md` before changing a screen; it says which look a screen has and where each number lives.

## The Instrument: new screens and kinds, and every screen its sprint rebuilds

- The boards are the truth, built 1:1 (`docs/design/instrument/SPEC.md` "1:1"). Read them with `docs/design/instrument/tool.sh`; take every place, size, weight, color and move from the board, never from memory.
- Compose from the kinds in `UI/Keys.swift`, `UI/Kinds.swift`, `UI/Menus.swift` and `UI/Drawings.swift` (DESIGN.md "Build a screen"). A part no kind covers becomes a new kind there, from its board.
- Tokens only from `Instrument` (`UI/Instrument.swift`): colors, paints, rims, `Shades`, speaker colors, `TypeStyle` with `Typeset`/`.typeset`, and `Move` for motion. A board value with no token gets one.
- Type is SF Pro (SF Mono for commands), at the board's exact weight, also where the board says `ui-rounded`.
- Our own window frame, sidebar, menus, sheets and alerts, as SPEC.md "Frame" and "Own menus, sheets and alerts" say, through `.ownMenu`, `.ownDialog`, `.ownAlert`, `.opens` and `.overlaysHere()`. Each meets SPEC.md's access list; one that cannot becomes the system's and gets a row in "Allowed differences". Pop-up keys, open and save panels, the menu bar and permission prompts stay the system's.
- Numbers come from the board. Start a file built from the boards with `// grid: boards`; it carries no `.gridProbe`. `mac/tools/board.sh <board>` checks it to 1 pt, in both modes; a board that passes goes into `built.txt`.
- Motion is SPEC.md "Motion", row by row, through `Move` and `animation(reduceMotion:)`. Anything not in that table stays still.

## Manuscript Soft: screens not yet rebuilt

- They keep `docs/design/manuscript-soft.md`: `Paper` tokens (`UI/Paper.swift`), its kinds (`.buttonStyle(.primary)`, `.textLink`, `.secondaryButton()`, `.paperCheckbox`, `.paperSwitch()`, `.paperField()`, or system controls), SF Pro Rounded where that file says so, and `Space` on its 4 pt grid with a `.gridProbe` on new text and controls.
- A change there is the smallest one that keeps it working; a screen is restyled only by its Instrument sprint. Every command, shortcut and flow of today keeps working.
- Our own text on the old sidebar is `Paper.ink` or `Paper.ink2`, except in library rows (system `.primary` and `.secondary`).
- Windows and sheets open calm: `.noInitialFocus()`, `.fitsContent()` on sheets and Settings tabs.

## Both looks

- Coral means live: recording, the playing mark and playhead, stars, a lamp that is on. Green (`ready`) is a lamp that says granted or ready: Allowed, a model that is ready. The call's channel is blue. Never a hex value in a view; colors made in code stay `nonisolated`.
- Every action has a menu bar item and a keyboard shortcut (`App.swift` commands). A context menu or a link is never the only way to it.
- Every control has its own accessible name: a label on each text field (a placeholder is not one) and on icon-only keys; no two controls on a screen share a name. Section titles are headings (`.isHeader`). Drawings have one label with their state and are never controls. Walk it with `mac/tools/walk.swift` in snapshot mode.
- Respect Reduce Motion, Increase Contrast and Reduce Transparency. On, off, playing and recording read without color.
- Honest states: every screen handles empty, loading, error and offline (Ollama not running, model missing, microphone silent). The microphone is on only while recording or while the owner tests it.
- Show, don't explain (DESIGN.md rule 6): text only for a consequence (replace, delete), a privacy fact, or an error with its fix; tips for hidden actions go in `.help`. Before adding a sentence, try a clearer label or state.
- Copy: plain words, short sentences; a control names its action; an error says the problem and the fix.
- Settings live where they act: transcription settings on the start and file-ready screens. The start display shows only the time and "Everything stays on this Mac.": no status, no settings. Two exceptions (S58): what keeps Record from starting takes the time's place as the display's title, and a speech model's download outside onboarding takes the privacy line's place. While recording the display shows only the time and its "Recording" lamp: no settings, no sources.
- Reading text lies on paper with nothing behind it; `.textSelection(.enabled)` on read-only text.
- The PostToolUse hook runs `mac/tools/grid-lint.sh` after every edit here; fix what it reports.
