# Text by text: what the board measured against the app's layout file. tools/board.sh runs it and reads what it prints.
# board.py <measure.json> <layout.json> <allowed.txt> <board> <mode> <rects.txt to write>
import fnmatch, json, os, re, sys
measure, layout, allowed, board, mode, rects = sys.argv[1:]
# AREA: only these rectangles, "x y w h;x y w h" in points; a text counts where its middle is.
areas = [[float(n) for n in a.split()] for a in os.environ.get('AREA', '').split(';') if a.strip()]
looked = lambda x, y: not areas or any(l <= x <= l + w and t <= y <= t + h for l, t, w, h in areas)
# allowed.txt's rectangles of this board. A picture's text is still compared, unless the reason starts with +text: then no text whose middle
# is in the rectangle is, on either side.
allow = [p[2:] for p in (row.split(None, 6) for row in open(allowed))
         if len(p) == 7 and p[0][0] != '#' and fnmatch.fnmatch(board, p[0]) and p[1] in ('*', mode)]
other = [[float(n) for n in a[:4]] for a in allow if a[4].startswith('+text ')]
looked = lambda x, y, seen=looked: seen(x, y) and not any(l <= x <= l + w and t <= y <= t + h for l, t, w, h in other)
TALL = 1.1777  # SF Pro's ascent and descent, of the size
words = lambda s: ' '.join(s.split())
short = lambda s: s if len(s) < 60 else s[:57] + '…'
number = lambda s: float(re.match(r'-?[\d.]+', s)[0]) if re.match(r'-?[\d.]', s) else 0.0

def color(css):
    n = [float(x) for x in re.findall(r'[\d.]+', css.replace('srgb', ''))]
    rgb = [x * 255 for x in n[:3]] if 'srgb' in css else n[:3]
    return rgb + [n[3] if len(n) > 3 else 1.0]

def board_text(e):
    x, y, w, h = e['textBox']
    size, line, weight, family = re.match(r'([\d.]+)px/(\S+) (\d+) (.*)', e['font']).groups()
    size, zoom = float(size), e.get('zoom', 1)
    line = number(line) or None
    if e.get('field') or not line: lines, high = 1, (line or 0) * zoom
    else: lines = max(1, round((h - TALL * size * zoom) / (line * zoom)) + 1); high = lines * line * zoom
    # A text area's text view is as high as its box.
    box = h if e.get('field') and e['el'].endswith('textarea') else None
    return dict(text=words(e['text']), x=x, box=box, w=w, middle=y + h / 2, h=high, lines=lines, size=size, line=line, weight=int(weight),
                design={'rounded': 'rounded', 'ui-monospace': 'mono'}.get(family, 'default'), tracking=number(e['tracking']), tabular='tabular' in e['digits'], color=color(e['color']),
                zoom=zoom, cut=e.get('cut'), gone=min(e.get('cut', [0, 0, 1, 1])[2:]) < 1)

rows = [e for e in json.load(open(measure)) if 'text' in e]
found = json.load(open(layout))
window, app = found['window'], found['texts']
app = [t for t in app if looked(t['x'] + t['width'] / 2, t['y'] + t['height'] / 2)]
for t in app: t['text'] = words(t['text'])
wanted, gone, skipping = [], set(), False
for e in rows:
    # A text with other styles inside is one text in the app, or one per style: whichever the app has.
    if skipping and e.get('part'): continue
    skipping = 'whole' in e and any(t['text'] == words(e['whole']) for t in app)
    t = board_text(dict(e, text=e['whole'], textBox=e['wholeBox']) if skipping else e)
    # A cut text counts where the part that shows is.
    if not looked(t['cut'][0] + t['cut'][2] / 2 if t['cut'] else t['x'] + t['w'] / 2, t['middle']): continue
    if t['gone']: gone.add(t['text'])
    else: wanted.append(t)

problems = []
def off(a, b, by=1.0): return abs(a - b) > by + 0.01
def point(v): return f'{v:.2f}'.rstrip('0').rstrip('.')
pairs = sorted(((abs(b['x'] - t['x']) + abs(b['middle'] - t['y'] - t['height'] / 2), i, j)
                for i, b in enumerate(wanted) for j, t in enumerate(app) if b['text'] == t['text']))
of, used = {}, set()
for _, i, j in pairs:
    if i not in of and j not in used: of[i] = j; used.add(j)
for i, b in enumerate(wanted):
    at = f'text "{short(b["text"])}" at {point(b["x"])}, {point(b["middle"] - b["h"] / 2)}'
    if i not in of: problems.append(f'{at}: not in the app'); continue
    t, wrong = app[of[i]], []
    def differs(what, want, got): wrong.append(f'{what} is {got}, the board has {want}')
    if b['lines'] > 1:
        # Its own width is where its lines break, and that the picture shows.
        if off(b['x'], t['x']) and off(b['x'] + b['w'] / 2, t['x'] + t['width'] / 2) and off(b['x'] + b['w'], t['x'] + t['width']): differs('x', point(b['x']), point(t['x']))
    else:
        if off(b['x'], t['x']): differs('x', point(b['x']), point(t['x']))
        if off(b['w'], t['width']) and not (b['cut'] and b['cut'][2] < b['w'] - 0.5): differs('width', point(b['w']), point(t['width']))
    if off(b['middle'], t['y'] + t['height'] / 2): differs('y', point(b['middle'] - b['h'] / 2), point(t['y']))
    if b['h'] and off(b['h'], t['height']) and not (b['box'] and not off(b['box'], t['height'])): differs('height', point(b['h']), point(t['height']))
    if b['line'] and min(abs(b['line'] - t['line']), abs(b['line'] * b['zoom'] - t['line'])) > 0.05: differs('line height', point(b['line']), point(t['line']))
    if min(abs(b['size'] - t['size']), abs(b['size'] * b['zoom'] - t['size'])) > 0.05: differs('size', point(b['size']), point(t['size']))
    if b['weight'] != t['weight']: differs('weight', b['weight'], t['weight'])
    if b['design'] != t['design']: differs('design', b['design'], t['design'])
    if off(b['tracking'] * b['zoom'], t['tracking'], 0.02) and off(b['tracking'], t['tracking'], 0.02): differs('tracking', point(b['tracking']), point(t['tracking']))
    if b['tabular'] != t['tabular'] and re.search(r'\d', b['text']): differs('digits', *('tabular' if v else 'proportional' for v in (b['tabular'], t['tabular'])))
    if any(abs(p - q) > 0.6 for p, q in zip(b['color'][:3], t['color'])) or abs(b['color'][3] - t['color'][3]) > 0.005:
        differs('color', *(' '.join(point(v) for v in c) for c in (b['color'], t['color'])))
    if wrong: problems.append(f'{at}: ' + '; '.join(wrong))
for j, t in enumerate(app):
    inside = t['x'] < window['width'] and t['y'] < window['height'] and t['x'] + t['width'] > 0 and t['y'] + t['height'] > 0
    # A list's next group name waits under the pinned one, at its very place (SwiftUI's pinned headers); the picture shows if it is seen.
    under = any(abs(t['x'] - app[k]['x']) < 0.5 and abs(t['y'] - app[k]['y']) < 0.5 for k in used)
    if j not in used and inside and t['text'] and t['text'] not in gone and not under:
        problems.append(f'text "{short(t["text"])}" at {point(t["x"])}, {point(t["y"])}: not on the board')
print('\n'.join(problems), end='\n' if problems else '')

with open(rects, 'w') as f:
    for a in areas: print('only', *a, file=f)
    for b in wanted:
        # What Core Text draws reaches a little outside a text's box.
        x, y, w, h = b['x'], b['middle'] - b['h'] / 2, b['w'], b['h']
        if b['cut']: x, y, w, h = b['cut']
        print('text', x - 2, y - 2, w + 4, h + 4, file=f)
    for a in allow: print('allow', *a[:4], file=f)
