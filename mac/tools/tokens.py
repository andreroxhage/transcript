# Are the Instrument's tokens (UI/Instrument.swift) the boards' own, digit for digit? mac/tools/board.sh runs it.
# The app prints what SwiftUI resolves of every token, light and dark, into tokens.json (Snapshot.swift); this reads the same from the
# boards' stylesheet, from every board's measures (type styles) and from its logic, and measures the contrast of every pair on the boards.
#   tokens.py <tokens.json> <boards/> <measures/>               what differs, and how many are equal
#   tokens.py <tokens.json> <boards/> <measures/> --all         every token and every contrast, too
#   tokens.py --presses                                         the steps tool.sh motion plays for it
#   tokens.py <tokens.json> <boards/> <measures/> --selftest    one digit changed on the board must be found, each kind of token
import glob, json, math, os, re, sys

SHEET, OLD = 'S-1-start', 'H-foundation'
MODES = ('light', 'dark')
# The token's rule is in this board's stylesheet (Settings has rules of its own).
SETTINGS = 'S-9-settings-general'

# Values that are not custom properties: token → the rule it comes from. A rule of `.dark` before it is the dark value.
RULES = {
    'disabledInk': ('.key:disabled>.cap', 'color'), 'disabledEdge': ('.key:disabled>.cap::after', 'background'), 'idle': ('.idle', 'color'),
    'hover': ('.pr:hover', 'background'), 'hoverTrack': ('.f4-off:hover', 'background'), 'pressRow': ('.lb-r:not(.sel):not(:disabled):active>.cap::before', 'background'),
    'pressTab': ('.ins .tb:active', 'background'), 'codeFill': ('.code', 'background'), 'separator': ('.sep', 'background'), 'scrim': ('.scrim', 'background'),
    'wellFill': ('.well.cut', 'background'), 'glassLine': ('.f4-f::before', 'background'), 'trayFill': ('.lb-tray i', 'background'),
    'grooveLine': ('.disc .gr', 'stroke'), 'discPin': ('.disc .pin', 'fill'), 'discMinute': ('.disc .lm-m', 'stroke'),
    'openRim': ('.open>.bg::after', 'background'), 'groove': ('.groove', 'background'), 'settingsGroove': ('.sect .l+.l::before', 'background'),
    'discInk': ('.disc.ink', 'background'), 'discSheen': ('.disc::after', 'background'), 'cast': ('.cast', 'background'),
    'arm': ('.arm', 'background'), 'deckArm': ('.deck .armt .arm', 'background'), 'armBase': ('.ab', 'background'),
    'inkBevelDown': ('.key.ink', '--bd'), 'coBevelDown': ('.key.coral', '--bd'), 'groundSunk': ('.down>.w', 'filter'),
    'fieldInset': ('.field::before', 'box-shadow'), 'editInset': ('.edit::before', 'box-shadow'), 'openInset': ('.open>.bg::before', 'box-shadow'),
    'glassInset': ('.glass>.bg::before', 'box-shadow'), 'overBevel': ('.over>.fc::before', 'box-shadow'), 'bodyBevel': ('.body>.fc::before', 'box-shadow'),
    'groundBody': ('.body', '--groundOver'), 'groundPanel': ('.f4-p>.w', 'filter'), 'wellShade': ('.well.cut', 'box-shadow'), 'discShade': ('.disc', 'box-shadow'),
    'armShade': ('.arm', 'box-shadow'), 'armDrop': ('.armw', 'filter'), 'deckArmDrop': ('.deck .armt', 'filter'), 'armBaseShade': ('.ab', 'box-shadow'),
    'paperShade': ('.paper', 'box-shadow'), 'bedShade': ('.bed', 'box-shadow'), 'sideShade': ('.sb', 'box-shadow'), 'footShade': ('.lb-foot', 'box-shadow'),
    'trayShade': ('.lb-tray i', 'box-shadow'), 'tipShade': ('.lb-tip', 'box-shadow'),
    # The microphone (S27). A third word: what a place in px is a part of.
    'micWell': ('.mic .mlamp', 'background'), 'micLampOff': ('.mic .mlamp i', 'background'), 'micScrewSlot': ('.mic .scr::after', 'background'),
    'micPlug': ('.mic .plug', 'background'), 'micRing': ('.mic .barrel>i', 'background'), 'micKnobCap': ('.mic .knob i', 'background'),
    'micScrew': ('.mic .mbase .scr', 'background'), 'micMesh': ('.mic .mesh', 'background'), 'micSheen': ('.mic .mesh i', 'background'),
    'micBarrel': ('.mic .barrel', 'background', 150), 'micKnob': ('.mic .knob', 'background'), 'micNut': ('.mic .nut', 'background'),
    'micDrop': ('.mic .rig', 'filter'), 'micHeadShade': ('.mic .head', 'box-shadow'), 'micMeshShade': ('.mic .mesh', 'box-shadow'),
    'micSheenShade': ('.mic .mesh i', 'box-shadow'), 'micBandShade': ('.mic .band', 'box-shadow'), 'micLampShade': ('.mic .mlamp', 'box-shadow'),
    'micKnobShade': ('.mic .knob', 'box-shadow'), 'micKnobCapShade': ('.mic .knob i', 'box-shadow'), 'micEdge': ('.mic .plug', 'box-shadow'),
    'micNutShade': ('.mic .nut', 'box-shadow'), 'micSlotShade': ('.mic .mbase>.slot2', 'box-shadow'), 'micScrewShade': ('.mic .mbase .scr', 'box-shadow'),
    # The pairing picture (S32).
    'pairPill': ('.pal .ph .pill', 'background'), 'pairNotch': ('.pal .kb i', 'background'), 'pairDisc': ('.pal .sc .dk', 'background', 33.9411),
    'pairKeyboard': ('.pal .kb', 'background', 13), 'pairPhoneShade': ('.pal .ph', 'box-shadow'), 'pairGlassShade': ('.pal .ph .gl', 'box-shadow'),
    'pairMacShade': ('.pal .mac', 'box-shadow'), 'pairScreenShade': ('.pal .mac .sc', 'box-shadow'), 'pairPageShade': ('.pal .sc .pg', 'box-shadow'),
    'pairDiscShade': ('.pal .sc .dk', 'box-shadow'), 'pairKeyboardShade': ('.pal .kb', 'box-shadow'),
    'ticketSlotShade': ('.ticket .sl', 'box-shadow'), 'ticketPaper': ('.ticket .tp', 'background'), 'ticketShade': ('.ticket .tp', 'box-shadow'),
    'ticketTop': ('.ticket .tp::before', 'background'), 'ticketMark': ('.ticket .ok', 'color'),
    'rimWidth': ('.cap::after', '--b'), 'rimDownWidth': ('.down>.cap::after', '--b'), 'ringWidth': ('.focus::after', '--b'), 'ringKey': ('.focus::after', 'inset'),
    'ringField': ('.field.focus::after', 'inset'), 'badWidth': ('.field.bad::after', '--b'),
}
# Values the boards' drawings have in their logic or markup: token → the words around it there.
DRAWN = {
    'grilleRim': "[['{}', rim]", 'grilleHole': "['{}', hole]", 'stripOff': "['{}', off]", 'laneOff': "off = '{}'",
    'labelLine': 'r="31.500" fill="none" stroke="{}"', 'discRead': "done: ['{}'",
    'micCable': 'stroke="{}" stroke-width="8">', 'micCableLight': '198 640" fill="none" stroke="{}"', 'micCableShade': 'stroke="{}" stroke-width="8" transform',
}
# A literal color in a rule that is a token under another name: rule and property → token.
SAME = {
    ('.field.off::after', 'background'): 'disabledEdge', ('.field.off input', 'color'): 'disabledInk', ('.slot b i', 'background'): 'gc',
    ('.disc .lbl', 'fill'): 'dl', ('.facts::before', 'background'): 'separator', ('.lm-ttl:hover', 'background'): 'hover',
    ('.an-line:not(.sel)>.an-row:hover>.cap::before', 'background'): 'hover', ('.lb-f:not(:disabled):hover::before', 'background'): 'hover',
    ('.lb-r:not(.sel):not(:disabled):hover>.cap::before', 'background'): 'hover', ('.ins .tb:hover', 'background'): 'hover',
    ('.banner', 'box-shadow'): 'disabledEdge', ('.lm-head', 'border-bottom'): 'separator',
    ('.mic.on .mlamp i', 'background'): 'gc', ('.mic .mbase>.slot2', 'background'): 'micWell',
    ('.pal .ph .gl', 'background'): 'glass', ('.pal .ph .lm', 'background'): 'gc', ('.pal .ph .tm', 'color'): 'gi',
}
# Moves: token → the rule and property its time, delay and curve come from. What the logic moves has its numbers here.
MOVES = {
    'keyDown': ('.down>.cap', 'transition-duration'), 'keyUp': ('.cap', 'transition'), 'lamp': ('.dots i', 'transition'), 'rise': ('.mic .rig', 'transition'),
    'drawingIn': ('.mic.in', 'animation'), 'panelIn': ('.f4-in .f4-p', 'animation'), 'printIn': ('.f4-in .f4-f', 'animation'), 'arm': ('.deck .armt .arm', 'transition'),
    'follow': ('.disc svg', 'transition'), 'paperIn': ('.came .paper', 'animation'), 'textIn': ('.came .paper>.txt', 'animation'),
    'machineIn': ('.came .side1>.body', 'animation'), 'speakers': ('.paper', 'transition'), 'spin': ('.lb-spin', 'animation'), 'dashes': ('.pal.ok .ln .go', 'animation'),
}
DRAWN_MOVES = {'discGrow': ('smooth((performance.now() - this.since) / {})', '{} 0 0.3333 0 0.6667 1 at once'), 'frame': ('this.tick(), {})', '{}')}
# Keys: size → its rule and its cap's.
KEYS = {'regular': ('.key', '.cap'), 'large': ('.key.l', '.key.l>.cap'), 'small': ('.key.s', '.key.s>.cap'), 'check': ('.check', '.check>.cap')}
# Presses that are played (`tool.sh motion H-foundation`, in Chrome): step → the key's size. Every row of them is a move.
PLAYED = {'+active:.key.l': 'large', '+active:.cells .key:not(.l)': 'regular', '+active:.cells .key.s': 'small', '+active:.check[aria-checked=false]': 'check',
          'toggleCall': 'regular', 'toggleCall|toggleCall': 'regular'}
# One-off pictures of a later sprint, which adds their tokens with them. Rules no board shows are skipped by themselves.
LATER = {'.f4-gh': 'S28', '.f4-sh': 'S28', '.f4-nm': 'S28', '.f4-ct': 'S28'}
LATER_DRAWN = {}
# In the stylesheet, on no board (a plain `.well`, its `.sleeve` and `.flat` too: boards show `.well.cut`).
UNUSED = ('.paper0', '.plate0', '.steel', '.well', '.gridt')

if sys.argv[1] == '--presses': print('\n'.join(PLAYED)); sys.exit()
found, boards, measures = json.load(open(sys.argv[1])), sys.argv[2], sys.argv[3]

# ---- CSS to the app's words: a color is "r g b a", a fill "line 180 | color at place | …", a shadow "inset x y blur spread color".
def num(x): return '%g' % (round(float(x), 4) + 0)
def split(s, by=','):
    out, deep, word = [], 0, ''
    for ch in s:
        deep += ch == '('; deep -= ch == ')'
        if ch == by and deep == 0: out.append(word.strip()); word = ''
        else: word += ch
    return [w for w in out + [word.strip()] if w]
def rgba(css, value):
    """A CSS color as [r, g, b, a], or None."""
    css = value(css.strip())
    if css == 'transparent': return [0, 0, 0, 0]
    if re.fullmatch(r'#[0-9A-Fa-f]{3}', css): css = '#' + ''.join(2 * c for c in css[1:])
    if re.fullmatch(r'#[0-9A-Fa-f]{6}', css): return [int(css[i:i + 2], 16) for i in (1, 3, 5)] + [1]
    if m := re.fullmatch(r'rgba?\(([^()]*)\)', css): n = [float(x) for x in m[1].split(',')]; return n + [1] * (4 - len(n))
    if m := re.fullmatch(r'color-mix\(in srgb,(.*)\)', css):
        (a, part), b = (split(m[1])[0].rsplit(' ', 1), split(m[1])[1])
        a, b, p = rgba(a, value), rgba(b, value), float(part[:-1]) / 100
        alpha = a[3] * p + b[3] * (1 - p)
        return [(x * a[3] * p + y * b[3] * (1 - p)) / alpha for x, y in zip(a[:3], b[:3])] + [alpha]
def color(c): return '0 0 0 0' if c[3] == 0 else ' '.join([str(math.floor(v + 0.5)) for v in c[:3]] + [num(c[3])])
def stops(words, value, whole, length=None):
    """Colors with their places, 0 to 1. CSS puts those without one evenly between their neighbors. `length`: what a place in px is a part of."""
    out = []
    for w in words:
        m = re.fullmatch(r'(.*?)((?: [\d.]+(?:%|px|deg)?)*)', w.strip())
        places = [float(re.match(r'[\d.]+', p)[0]) / (100 if '%' in p else length if 'px' in p else whole) for p in m[2].split()]
        out += [[rgba(m[1], value), p] for p in places or [None]]
    out[0][1] = out[0][1] or 0
    if out[-1][1] is None: out[-1][1] = 1
    for i, s in enumerate(out):
        if s[1] is None:
            j = next(j for j in range(i, len(out)) if out[j][1] is not None)
            s[1] = out[i - 1][1] + (out[j][1] - out[i - 1][1]) / (j - i + 1)
    return ' | '.join(f'{color(c)} at {num(p)}' for c, p in out)
def fill(css, value, length=None):
    css = value(css)
    # Several backgrounds, the topmost first.
    if len(layers := split(css)) > 1 and 'gradient(' in layers[0]: return ' + '.join(fill(layer, value, length) for layer in layers)
    if m := re.fullmatch(r'radial-gradient\(([\d.]+)(%|px) ([\d.]+)(%|px) at ([\d.]+)% ([\d.]+)%,(.*)\)', css):
        size = ' '.join(num(float(n) / 100) if u == '%' else num(n) + 'px' for n, u in ((m[1], m[2]), (m[3], m[4])))
        return f'ellipse {size} at {num(float(m[5]) / 100)} {num(float(m[6]) / 100)} | ' + stops(split(m[7]), value, 1, length)
    if m := re.fullmatch(r'repeating-linear-gradient\(90deg,(.*)\)', css):
        period = max(float(p) for p in re.findall(r'([\d.]+)px', m[1]))
        return f'stripes 90 {num(period)} | ' + stops(split(m[1]), value, 1, period)
    if m := re.fullmatch(r'repeating-conic-gradient\((.*)\)', css):
        period = max(float(p) for p in re.findall(r'([\d.]+)deg', m[1]))
        return f'spokes {num(period)} | ' + stops(split(m[1]), value, period)
    if m := re.fullmatch(r'linear-gradient\((.*)\)', css):
        words = split(m[1]); angle = words.pop(0)[:-3] if re.fullmatch(r'\d+deg', words[0]) else '180'
        return f'line {angle} | ' + stops(words, value, 1, length)
    if m := re.fullmatch(r'radial-gradient\(circle,(.*)\)', css): return 'round | ' + stops(split(m[1]), value, 1, length)
    if m := re.fullmatch(r'conic-gradient\(from (-?\d+)deg,(.*)\)', css): return f'cone {m[1]} | ' + stops(split(m[2]), value, 360)
    c = rgba(css, value)
    return c and color(c)
def shades(css, value):
    out, css = [], value(css)
    drops = re.findall(r'drop-shadow\(((?:[^()]|\([^()]*\))*)\)', css)
    for w in drops or split(css):
        kind = 'drop' if drops else 'inset' if 'inset' in w else 'box'
        n = re.match(r'((?:-?[\d.]+(?:px)?\s+)+)(.*)', w.replace('inset', '').strip())
        lengths = [float(x.replace('px', '')) for x in n[1].split()]
        out.append(' '.join([kind] + [num(x) for x in lengths + [0] * (4 - len(lengths))] + [color(rgba(n[2], value))]))
    return ', '.join(out)

# ---- The stylesheet.
class Sheet:
    def __init__(self, text):
        css = re.sub(r'/\*.*?\*/', '', re.search(r'<style>(.*?)</style>', text, re.S)[1], flags=re.S)
        self.reduced = [s.strip() for m in re.findall(r'@media \(prefers-reduced-motion:reduce\)\s*\{((?:[^{}]*\{[^{}]*\})*)\s*\}', css) for s in ','.join(re.findall(r'([^{}]+)\{', m)).split(',')]
        css = re.sub(r'@[^{;]+\{(?:[^{}]*\{[^{}]*\})*\s*\}', '', css)
        self.rules = [(' '.join(s.split()), dict((p.strip(), v.strip()) for p, v in (d.split(':', 1) for d in split(b, ';') if ':' in d))) for s, b in re.findall(r'([^{}]+)\{([^{}]*)\}', css)]
        self.custom = {m: {} for m in MODES}
        for m in MODES:
            for who, body in self.rules:
                # y1 to y4 are the microphone's yoke's own.
                if who in ('.ins', '.' + m, '.ins.' + m, '.yk', '.dark .yk' if m == 'dark' else ''):
                    self.custom[m].update((p[2:], v) for p, v in body.items() if p.startswith('--'))
    def value(self, mode):
        def look(css, deep=0):
            while m := re.search(r'var\(--([\w-]+)(?:,[^()]*)?\)', css):
                css = css[:m.start()] + self.custom[mode][m[1]] + css[m.end():]
            return css
        return look
    def rule(self, selector, prop, mode):
        got = None
        for who in ([selector, '.dark ' + selector] if mode == 'dark' else [selector]):
            for names, body in self.rules:
                if who in split(names) and prop in body: got = body[prop]
        return got

def move(css, value):
    """"ms delay curve" of a transition or an animation."""
    first = split(value(css))[0]
    times = [float(n) * (1 if u == 'ms' else 1000) for n, u in re.findall(r'(?<![\w.])([\d.]+)(ms|s)\b', first)]
    bezier = re.search(r'cubic-bezier\(([^)]*)\)', first)
    curve = ' '.join(num(x) for x in bezier[1].split(',')) if bezier else '0 0 1 1' if 'linear' in first else None
    return f'{num(times[0])} {num(times[1] if len(times) > 1 else 0)} {curve}'

def board(name): return open(f'{boards}/{name}.dc.html').read()
def wanted(sheet, settings, logic):
    """Every token and move as the boards have it: {mode: {name: words}}."""
    out = {m: {} for m in MODES}
    for m in MODES:
        value = sheet.value(m)
        for name, css in sheet.custom[m].items():
            css = value(css)
            if name in ('ui', 'rd'): out[m][name] = {'-apple-system': 'default'}.get(css.replace('ui-rounded', '-apple-system').split(',')[0])  # as tool.sh reads it
            elif name == 'out': continue
            elif name == 's': out[m][name] = color([float(x) for x in css.split(',')] + [1])
            elif 'shadow(' in css or re.match(r'(inset )?-?\d', css): out[m][name] = shades(css, value)
            else: out[m][name] = fill(css, value)
        for name, (selector, prop, *length) in RULES.items():
            css = sheet.rule(selector, prop, m)
            if css is None: css = settings.rule(selector, prop, m)
            if css is None: continue
            if prop in ('--b', 'inset'): out[m][name] = num(abs(float(css.replace('px', ''))))
            elif prop in ('box-shadow', 'filter', '--bd', '--groundOver'): out[m][name] = shades(css, value)
            else: out[m][name] = fill(css, value, *(length or [16]))
        for name, words in DRAWN.items():
            got = re.search(re.escape(words).replace(r'\{\}', "([^'\"]+)"), logic)
            if got: out[m][name] = color(rgba(got[1], value))
    value, moves = sheet.value('light'), {}
    for name, (selector, prop) in MOVES.items():
        css = sheet.rule(selector, prop, 'light') or settings.rule(selector, prop, 'light')
        if css is None: continue
        if prop == 'transition-duration': css = sheet.rule('.cap', 'transition', 'light').replace('150ms', css)
        still = any(selector.replace('.armt ', '').endswith(s) for s in sheet.reduced)
        moves[name] = move(css, value) + (' loops' if 'infinite' in css else '') + (' at once' if still else ' stays')
    for name, (words, says) in DRAWN_MOVES.items():
        got = re.search(re.escape(words).replace(r'\{\}', r'(\d+)'), logic)
        if got: moves[name] = says.format(got[1])
    keys = {name: ' '.join(num(re.findall(r'[\d.]+', sheet.rule(s, p, 'light'))[-1]) for s, p in ((rule, '--h'), (rule, '--t'), (rule, '--R'), (cap, 'padding')))
            for name, (rule, cap) in KEYS.items()}
    return out | {'moves': moves, 'keys': keys}

# ---- Type styles: every text of every board.
def types():
    out = {}
    for path in sorted(glob.glob(f'{measures}/[HS]-*-light-measure.json')):
        for e in json.load(open(path)):
            if 'text' not in e: continue
            size, line, weight, family = re.match(r'([\d.]+)px/([\d.]+)px (\d+) (.*)', e['font']).groups()
            design = {'rounded': 'rounded', 'ui-monospace': 'mono'}.get(family, 'default')
            tracking = num(e['tracking'][:-2]) if 'px' in e['tracking'] else '0'
            style = f'{num(size)}/{num(line)} {weight} {design} {tracking}' + (' tabular' if 'tabular' in e['digits'] else '')
            out.setdefault(style, f"{os.path.basename(path)[:-19]} \"{e['text'][:30]}\"")
    return out

# ---- Contrast. A pair: what is seen, on what. "a/b" is a over b. Of a gradient the worst place counts, or its stop n: "a:n".
def parts(words): return [c.split(' at ')[0] for c in words.split(' | ')[1:]] if ' | ' in words else [words]
def flat(name, t):
    """Every color a name can be, opaque: the stops of "a" over those of "b"."""
    top, _, under = name.partition('/')
    top, _, stop = top.partition(':')
    tops = [[float(x) for x in w.split()] for w in parts(t[top])]
    if stop: tops = [tops[int(stop)]]
    if not under: return tops
    return [[u[i] * (1 - c[3]) + c[i] * c[3] for i in range(3)] + [1] for c in tops for u in flat(under, t)]
def light(c): return sum(w * (v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4) for w, v in zip((0.2126, 0.7152, 0.0722), (x / 255 for x in c[:3])))
def ratio(fore, back, t):
    worst = 99
    for b in flat(back, t):
        for c in flat(fore, t):
            c = [b[i] * (1 - c[3]) + c[i] * c[3] for i in range(3)]
            hi, lo = sorted((light(c), light(b)), reverse=True)
            worst = min(worst, (hi + 0.05) / (lo + 0.05))
    return worst
EIGHT = range(8)
TEXT = [  # what is read, and everything it is read on
    ('ink', 'plate sheet face faceHover faceDown bodyFace overFace hi hover/plate hover/sheet hover/bodyFace pressRow/plate pressTab/faceDown hoverTrack/faceDown codeFill/overFace'),
    ('ink2', 'plate sheet bodyFace overFace faceDown hover/plate'), ('quiet', 'plate face faceDown'), ('blue', 'sheet plate'),
    ('onInk', 'inkFace inkHover inkDown ink'), ('onCo', 'coFace coHover coDown'), ('sheet', 'ink'), ('gi', 'glass'), ('gd', 'glass'), ('gc', 'glass'),
    ('idle', 'glass'), ('warn', 'sheet plate bodyFace overFace'), ('lamp', 'overFace'), ('plate', 'ink2'),
    *((f'c{i}', 'sheet') for i in EIGHT), ('one', 'sheet plate'), ('two', 'sheet plate'), ('disabledInk', 'plate sheet bodyFace overFace'),
]
EDGE = [  # what is seen: an edge of something pressed or filled in, a state, a drawing
    ('edge', 'plate sheet bodyFace overFace'), ('blue', 'plate sheet bodyFace overFace face'), ('ink', 'plate sheet'), ('ink2', 'plate sheet bodyFace'),
    # A key's edge: the rim above and beside it, the wall under it.
    ('rim:0/face:0', 'plate bodyFace overFace'), ('rim:1/face:1', 'plate bodyFace overFace'), ('wall:1', 'plate bodyFace overFace'), ('wall:2', 'plate bodyFace overFace'),
    ('rimDown/faceDown', 'plate bodyFace overFace'), ('inkWall', 'plate overFace'), ('coWall', 'plate'), ('inkFace', 'plate overFace faceDown face'), ('coFace', 'plate'),
    ('openRim/sheet', 'plate'), ('disabledEdge', 'plate'), ('lampOff', 'face:1 faceHover:1 bodyFace'), ('lamp', 'face:1 faceHover:1 faceDown:1 sheet plate arm'), ('track', 'plate deckArm'),
    ('tick', 'plate'), ('gt', 'glass'), ('gi', 'glass'), ('gc', 'glass'), ('gb', 'glass'), ('idle', 'discInk'), ('dl', 'discInk'), ('discMinute', 'discInk'), ('laneOff', 'glass'), ('hi', 'sheet'),
    *((f'c{i}', 'bodyFace') for i in EIGHT), *((f'g{i}', 'glass') for i in EIGHT), *((f'g{i}', 'discInk') for i in EIGHT),
]
# Below the limit on the board itself, in which mode, and why (SPEC.md "Contrast"). One that is missing here, or no longer below, fails.
LOW = {
    ('disabledEdge', 'plate'): 'both: disabled', **{('disabledInk', b): 'both: disabled' for b in ('plate', 'sheet', 'bodyFace', 'overFace')},
    **{('rim:1/face:1', b): 'light: beside a key; the rim over it and the wall under it are 3 or more' for b in ('plate', 'bodyFace', 'overFace')},
    **{(w, b): 'dark: the rim is the key\'s edge' for w in ('wall:1', 'wall:2') for b in ('plate', 'bodyFace', 'overFace')},
    **{(w, b): 'dark: the cap itself is the edge' for w, b in (('inkWall', 'plate'), ('inkWall', 'overFace'), ('coWall', 'plate'))},
    **{('rimDown/faceDown', b): 'light: a held key, or a latch that is on; its word and lamp say it' for b in ('plate', 'bodyFace')},
    ('lampOff', 'faceHover:1'): 'dark: only while the pointer is on a latch that is off', ('track', 'plate'): 'both: a strip on H-foundation only',
    ('track', 'deckArm'): 'both: the arm at rest; its place says it', ('laneOff', 'glass'): 'both: silence in a speaker\'s strip',
    ('hi', 'sheet'): 'both: the playing turn; the playhead, the disc and the lamp say it too',
    ('openRim/sheet', 'plate'): 'both: the edge of the vocabulary in Settings; its white, its shade and its words say it, and focus the ring',
}
def contrasts(t):
    for limit, pairs in ((4.5, TEXT), (3, EDGE)):
        for fore, backs in pairs:
            for back in backs.split(): yield limit, fore, back, [ratio(fore, back, t[m]) for m in MODES]

def below(limit, got): return ('both' if max(got) < limit else 'light' if got[0] < limit else 'dark') if min(got) < limit else ''

# ---- What differs.
def problems(sheet_text):
    sheet, settings, logic = Sheet(sheet_text), Sheet(board(SETTINGS)), sheet_text
    want, out = wanted(sheet, settings, logic), []
    for m in (*MODES, 'moves', 'keys'):
        for name in sorted(want[m].keys() | found[m].keys()):
            a, b = want[m].get(name), found[m].get(name)
            if a != b: out.append(f'{m} {name}: the app has {b or "nothing"}, the board has {a or "nothing"}')
    for (selector, prop), name in SAME.items():
        for m in MODES:
            css = sheet.rule(selector, prop, m) or settings.rule(selector, prop, m) or ''
            css = re.sub(r'^(1px solid|0 0 0 1px) ', '', css)
            if not css or fill(css, sheet.value(m)) != found[m].get(name): out.append(f'{m} {name}: {selector} has another {prop}: {css}')
    return out
def played():
    """What Chrome plays when a key is pressed, against the moves and the keys' travel."""
    out = []
    for step, size in PLAYED.items():
        path = f"{measures}/{re.sub('[^A-Za-z0-9-]+', '_', f'{OLD}-{step}-0-light')}-motion.json"
        rows = json.load(open(path)) if os.path.exists(path) else []
        if not rows: out.append(f'motion {step}: nothing plays ({path})')
        for row in rows:
            end = row['frames'][-1].get('transform')
            name = 'lamp' if '.dots' in row['el'] else 'keyUp' if end == 'none' else 'keyDown'
            got = f"{num(row['ms'])} {num(row['delay'])} " + ' '.join(num(x) for x in re.findall(r'-?[\d.]+', row['easing']))
            if not found['moves'].get(name, '').startswith(got + ' '): out.append(f"motion {step}: {row['el']} {row['what']} {got}, the app's {name} is {found['moves'].get(name)}")
            way = max((float(x) for f in row['frames'] for x in re.findall(r'translateY\((-?[\d.]+)px\)', f.get('transform') or '')), default=None)
            if name != 'lamp' and (row['what'] != 'transform' or num(way or 0) != found['keys'][size].split()[1]): out.append(f"motion {step}: {row['el']} {row['what']} moves {way}, the app's {size} key {found['keys'][size].split()[1]}")
    return out
def elsewhere(style):
    """The other boards, the rules that are no token yet, the type."""
    out, first = [], Sheet(board(SHEET)).custom
    colors = {v for m in MODES for v in found[m].values()}
    for path in sorted(glob.glob(f'{boards}/[HS]-*.dc.html')):
        name, text = os.path.basename(path)[:-8], open(path).read()
        for m in MODES:
            mine = Sheet(text).custom[m]
            # The old sheet of kinds lacks what came after it; it may not differ.
            for p in mine.keys() | (first[m].keys() if name != OLD else set()):
                if mine.get(p) != first[m].get(p): out.append(f'{name} {m}: --{p} is {mine.get(p)}, on {SHEET} {first[m].get(p)}')
        drawn = text[text.index('</helmet>'):]
        # The app icon (S-11-welcome): its asset's layers and its tile's shadow, drawn by `AppIconTile`, not the Instrument's.
        drawn = re.sub(r'<span class="ob-ic[^"]*">.*?</span>', '', drawn, flags=re.S)
        for css in set(re.findall(r'#[0-9A-Fa-f]{6}\b|#[0-9A-Fa-f]{3}\b|rgba\([\d., ]+\)', drawn)):
            if color(rgba(css, str)) not in colors and css not in LATER_DRAWN: out.append(f'{name}: {css} is drawn and no token')
    known = {(s, p) for s, p, *_ in [*RULES.values(), *SAME]}
    for name in (SHEET, SETTINGS):
        for selector, body in Sheet(board(name)).rules:
            for prop, css in body.items():
                first_of = split(selector)[0].removeprefix('.dark ')
                if prop.startswith('--') or 'mask' in prop or not re.search(r'#[0-9A-Fa-f]{3}|rgba?\(|color-mix', css): continue
                if (first_of, prop) in known or any(first_of.startswith(k) for k in LATER) or any(u in selector for u in UNUSED): continue
                out.append(f'{name}: {selector} {{{prop}:{css}}} is no token')
    named = set(found['types'].values())
    out += [f'type {s}: no style in the app ({where})' for s, where in style.items() if s not in named]
    out += [f'type {n}: {s} is on no board' for n, s in found['types'].items() if s not in style]
    return out
def read(fails):
    """Text colors on the boards that no pair reads."""
    seen = {}
    for path in sorted(glob.glob(f'{measures}/S-*-light-measure.json')):
        for e in json.load(open(path)):
            if 'text' in e: seen.setdefault(e['color'], f"{os.path.basename(path)[:-19]} \"{e['text'][:30]}\"")
    known = {found[m][f] for f, _ in TEXT for m in MODES}
    def words(css):
        n = [float(x) for x in re.findall(r'[\d.]+', css.replace('srgb', ''))]
        return color([v * 255 for v in n[:3]] + (n[3:] or [1]) if 'srgb' in css else n[:3] + (n[3:] or [1]))
    return [f'contrast: text in {words(css)} ({where}) is in no pair' for css, where in seen.items() if words(css) not in known]

fails = problems(board(SHEET))
if '--selftest' in sys.argv:
    # One digit of the board's stylesheet or logic changed: exactly that token must differ.
    for what, old, new, names in (
        ('a color', '--hi:#FBE3C4', '--hi:#FBE3C5', 'light hi'), ('a dark color', '--hi:#5E4227', '--hi:#5E4228', 'dark hi'),
        ('a gradient\'s color', '#F9F4EA 55%', '#F9F4EB 55%', 'light face'), ('a gradient\'s place', '#5C5247,#4E453B 55%', '#5C5247,#4E453B 56%', 'dark face'),
        ('a rim\'s alpha', 'rgba(var(--s),.64)', 'rgba(var(--s),.65)', 'light rim'), ('a shadow\'s blur', 'drop-shadow(0 5px 5px rgba(var(--s),.20))', 'drop-shadow(0 5px 6px rgba(var(--s),.20))', 'light ground'),
        ('an inset\'s spread', 'inset 0 -6px 6px -2px rgba(0,0,0,.34)', 'inset 0 -6px 6px -3px rgba(0,0,0,.34)', 'dark bevel'), ('a speaker', '--c7:#E0B87A', '--c7:#E0B87B', 'dark c7'),
        ('a rule', 'color-mix(in srgb,var(--ink) 46%,transparent)}', 'color-mix(in srgb,var(--ink) 47%,transparent)}', 'disabledInk'),
        ('a drawing', "'#0B0907', hole", "'#0B0908', hole", 'grilleHole'), ('a move', '240ms 90ms', '240ms 80ms', 'moves panelIn'), ('a curve', 'cubic-bezier(.77,0,.175,1);', 'cubic-bezier(.77,0,.18,1);', 'moves'),
        ('a key\'s travel', '.key.l{--h:50px;--t:6px', '.key.l{--h:50px;--t:5px', 'keys large'),
    ):
        text = board(SHEET)
        assert old in text, old
        got = [f for f in problems(text.replace(old, new)) if f not in fails]
        if got and all(names in f for f in got): print(f'PASS selftest tokens, {what}: found')
        else: print(f'FAIL selftest tokens, {what}: expected {names}, found {got or "nothing"}'); sys.exit(1)
    found['types']['title'] = found['types']['title'].replace('32/38', '32/39')
    got = [f for f in elsewhere(types()) if f.startswith('type')]
    print('PASS selftest tokens, a type style: found' if len(got) == 2 else f'FAIL selftest tokens, a type style: found {got or "nothing"}')
    found['moves']['keyUp'] = found['moves']['keyUp'].replace('150', '151')
    up = [f for f in played() if 'keyUp' in f]
    print('PASS selftest tokens, a played press: found' if up else 'FAIL selftest tokens, a played press: not found')
    found['light']['ink2'] = '135 127 117 1'
    low = [f'{a} on {b}' for limit, a, b, got in contrasts(found) if below(limit, got) != LOW.get((a, b), '').split(':')[0]]
    print('PASS selftest tokens, a low contrast: found' if 'ink2 on plate' in low else 'FAIL selftest tokens, a low contrast: not found')
    sys.exit(len(got) != 2 or 'ink2 on plate' not in low or not up)
style = types()
fails += elsewhere(style) + read(fails) + played()
pairs = list(contrasts(found))
for limit, fore, back, got in pairs:
    if below(limit, got) != LOW.get((fore, back), '').split(':')[0]: fails.append(f'contrast {fore} on {back}: light {got[0]:.2f}, dark {got[1]:.2f}, the limit is {limit}, and LOW says {LOW.get((fore, back), "enough")}')
if '--all' in sys.argv:
    for n in found['light']: print(f"token {n}: light {found['light'][n]}; dark {found['dark'][n]}")
    for k in ('types', 'moves', 'keys'):
        for n, v in found[k].items(): print(f'{k[:-1]} {n}: {v}')
    for limit, fore, back, got in pairs: print(f"contrast {fore} on {back}: light {got[0]:.2f}, dark {got[1]:.2f} (≥ {limit})" + (f' LOW: {LOW[fore, back]}' if (fore, back) in LOW else ''))
for f in fails: print('FAIL ' + f)
if not fails:
    print(f"PASS tokens: {len(found['light'])} equal to the boards in light and dark, {len(found['types'])} type styles, {len(found['moves'])} moves, {len(found['keys'])} keys, {len(PLAYED)} presses played; {len(pairs)} contrast pairs, {len(LOW)} low on the board itself")
sys.exit(bool(fails))
