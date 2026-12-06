"""Builds the DeviceMesh demo video from the recorded takes (tools/record_demo.sh).

Freeze spans (when the coordinator's screen is still) come from tools/video/freeze.sh.

  python3 edit.py graphics   # render plates, frames, captions, cards
  python3 edit.py takes [n]  # render each take (or one) to clips/
  python3 edit.py final      # join cards + takes into the final mp4
"""
import json, os, subprocess, sys

RAW = os.path.expanduser('~/Movies/devicemesh-demo')
HERE = os.path.dirname(os.path.abspath(__file__))
ED = os.environ.get('EDIT_DIR', '/tmp/devicemesh-edit')  # rendered graphics and clips
GFX = f'{ED}/gfx'
CLIPS = f'{ED}/clips'
FONTS = os.path.join(HERE, '..', '..', 'app', 'assets', 'fonts')
os.makedirs(GFX, exist_ok=True); os.makedirs(CLIPS, exist_ok=True)

W, H, M = 1920, 1080, 64
BG = '#15110E'; CREAM = '#F4EDE4'; MUTED = '#A79D92'; TAN = '#D6B896'; LINE = '#3A322B'

# Slots (x, y, w, h). The phone being used takes BIG.
BIG = (1173, 100, 394, 880)
S1 = (1595, 100, 261, 418)
S2 = (1595, 562, 261, 418)
ASPECT = {'op': 1080 / 2414, 'tab': 1200 / 1920, 'm13': 720 / 1600}
NAMES = {'op': 'OnePlus Nord CE4 Lite', 'tab': 'Galaxy Tab A8', 'm13': 'Galaxy M13'}
FILES = {'op': 'oneplus', 'tab': 'tablet', 'm13': 'm13'}
LAYOUT = {'op': {'op': BIG, 'tab': S1, 'm13': S2},
          'm13': {'m13': BIG, 'tab': S1, 'op': S2},
          'tab': {'tab': BIG, 'op': S1, 'm13': S2}}


def place(phone, slot):
    x, y, w, h = slot
    a = ASPECT[phone]
    if w / h > a:
        pw, ph = round(h * a / 2) * 2, h
    else:
        pw, ph = w, round(w / a / 2) * 2
    r = max(14, round(pw * 0.085))
    return (x + (w - pw) // 2, y + (h - ph) // 2, pw, ph, r)


CAM = (64, 100, 1053, 592, 18)
CAP_Y = 732

FPS = 30

OP_CALL = 'ON THE ONEPLUS SCREEN'
M13_CALL = 'ON THE GALAXY M13 SCREEN'

# windows: ('cut', a, b) drops source time; ('real', a, b) plays it at 1x;
# ('call', t, hold, phone, (x, y, w, h) native crop, label) zooms into a phone at 1x.
TAKES = {
    '01-start': dict(budget=8, heroes=[], cap=[('SETUP', 'One phone starts the mesh',
        'The OnePlus coordinates. It shows a QR code and a join code you can rotate.')]),
    '02-join': dict(budget=30, heroes=[(17, 68, 'tab'), (94, 222, 'm13')],
        win=[('call', 186, 2.5, 'm13', (60, 250, 600, 520), M13_CALL)],
        cap=[('DISCOVERY  ·  SECURITY', 'Phones find the mesh and pair',
        'The tablet joins by QR. A wrong code is refused. After pairing, every message is encrypted.')]),
    '03-capabilities': dict(budget=16, heroes=[],
        win=[('call', 92, 2.5, 'op', (0, 1300, 1080, 760), OP_CALL)],
        cap=[('CAPABILITY NEGOTIATION', 'Each phone reports what it can do',
        'Cores, benchmark, battery, sensors and models, plus security state and an event log.')]),
    '04-consent': dict(budget=10, heroes=[(20, 100, 'tab'), (100, 150, 'm13')], cap=[('PRIVACY', 'Owners decide what is shared',
        'Camera, microphone and compute are separate switches, enforced on both ends.')]),
    '05-vision': dict(budget=26, heroes=[], segs=[(12, 22), (54, 86), (142, 158), (206, 225), (258, 276)],
        win=[('call', 268, 2.5, 'op', (0, 1440, 1080, 520), OP_CALL)],
        cap=[('DISTRIBUTED EXECUTION', 'One phone sees, the mesh computes',
        'The tablet streams its camera. Detection runs on whichever phone answers first.')]),
    '06-sound': dict(budget=13, heroes=[],
        segs=[(16, 42.9, 0), (55.6, 58.6, 0, 'real'), (65.6, 68.6, 0, 'real'), (79, 87, 0)],
        cap=[('SENSING', 'A microphone on another phone',
        "The M13's microphone streams; the OnePlus labels the sound live.")]),
    '07-scene': dict(budget=74, heroes=[(606, 624, 'm13'), (660, 676, 'm13')],
        segs=[(22, 58, 0), (70, 85, 0), (104, 112, 1), (150, 158, 1), (168, 188, 1),
              (200, 206, 1), (220, 226, 1), (232, 248, 1), (262, 276, 1), (282, 300, 2),
              (588, 600, 3), (608, 628, 3), (655, 661, 3), (661, 676, 3)],
        win=[('call', 178, 2.5, 'op', (0, 120, 1080, 320), OP_CALL),
             ('call', 293, 2.5, 'op', (0, 270, 1080, 240), OP_CALL),
             ('call', 657.9, 2.5, 'op', (40, 1590, 1000, 230), OP_CALL)],
        cap=[('MESH SCENE', 'One app across three devices',
              'Camera on one phone, microphone on another. Each event names both devices.'),
             ('SENTRY', 'An alert when camera and microphone agree',
              'A person on camera plus a voice or a loud noise: one alert, with a snapshot.'),
             ('SENSOR FAILOVER', 'When a sensor goes away, the stream moves',
              "Camera sharing is turned off on the tablet, and the M13's camera takes over."),
             ('INTERMITTENT CONNECTIVITY', 'A phone drops off Wi-Fi',
              'The M13 goes offline and its streams move to the tablet. It rejoins by itself.')],
        notab=True),
    '08-bench': dict(budget=46, heroes=[],
        win=[('cut', 271, 304.8),
             ('call', 226, 2.5, 'op', (0, 800, 1080, 860), OP_CALL),
             ('call', 228.5, 2.5, 'op', (0, 1990, 1080, 140), OP_CALL),
             ('call', 312, 3.0, 'op', (0, 1040, 1080, 740), OP_CALL)],
        cap=[('WORKLOAD DISTRIBUTION  ·  DEVICE FAILURE', '100 frames across three phones',
        'A phone is cut off mid-run. Its frames re-run on the others, and none are lost.')]),
    '09-background': dict(budget=11, heroes=[(4, 83, 'm13')], blur=('m13', 45.0, 51.5, (0, 545, 720, 250)),
        cap=[('BACKGROUND', 'Still in the mesh after Home',
        'A foreground service keeps the M13 connected while other apps are open.')]),
    '10-settings': dict(budget=7, heroes=[], cap=[('SETTINGS', 'Encryption on by default',
        'Device benchmark, network address, mesh id and live encryption metrics.')]),
    '11-takeover': dict(budget=28, heroes=[(34.5, 46, 'm13'), (84, 100, 'm13')],
        win=[('real', 34.5, 42.0), ('call', 85, 2.5, 'op', (0, 330, 1080, 400), OP_CALL)],
        stopwatch=(36.8, 40.0),
        cap=[('COORDINATOR FAILOVER', 'Even the coordinator can fail',
        'The OnePlus app is force-stopped. The M13 takes over; the OnePlus rejoins as a worker.')]),
}


def rect(x, y, w, h, r=0, **kw):
    d = dict(type='rect', x=x, y=y, w=w, h=h, r=r); d.update(kw); return d


def text(x, y, s, font, size, color, w=None, **kw):
    d = dict(type='text', x=x, y=y, text=s, font=font, size=size, color=color)
    if w: d['w'] = w
    d.update(kw); return d


def screen_frame(s, items, hole=True, placeholder=None):
    x, y, w, h, r = s
    items.append(rect(x - 7, y - 7, w + 14, h + 14, r + 7, fill='#050403', stroke=LINE, sw=1.5))
    items.append(rect(x, y, w, h, r, clear=True))
    if not hole:
        # A real still of the phone shows through, dimmed, with a note on top.
        items.append(rect(x, y, w, h, r, fill='#15110ECC'))
        if placeholder:
            items.append(text(x + 18, y + h / 2 - 48, placeholder, 'Inter-500', 16, CREAM, w=w - 36,
                              align='center', lh=1.35))


def frame_spec(file, hero='op', notab=False):
    items = [rect(0, 0, W, H, fill=BG)]
    x, y, w, h, r = CAM
    items.append(rect(x, y, w, h, r, clear=True))
    items.append(rect(x - 0.75, y - 0.75, w + 1.5, h + 1.5, r, stroke=LINE, sw=1.5))
    for ph, slot in LAYOUT[hero].items():
        px, py, pw, phh, pr = place(ph, slot)
        empty = notab and ph == 'tab'
        screen_frame((px, py, pw, phh, pr), items, hole=not empty,
                     placeholder='Propped up as the camera for this scene. Its view is the feed on the OnePlus.'
                     if empty else None)
        big = slot == BIG
        ly = (slot[1] + slot[3] + 20) if (big or slot == S2) else (slot[1] + slot[3] + 12)
        items.append(text(slot[0] - 30, ly, NAMES[ph], 'Inter-600' if big else 'Inter-500', 17,
                          CREAM if big else MUTED, w=slot[2] + 60, align='center'))
    items.append(text(M, 1000, 'DeviceMesh', 'InterTight-800', 22, CREAM))
    items.append(text(M + 142, 1004, 'SNH’26  ·  App Development  ·  SNH-AD-04', 'Inter-500', 16, MUTED))
    return dict(file=file, w=W, h=H, items=items)


BODY = '#B8B0A6'


def caption_spec(file, label, title, body, speed):
    w = CAM[2]
    items = [
        text(0, 0, label, 'Inter-600', 16, TAN, w=w, kern=2.2),
        text(0, 30, title, 'InterTight-600', 44, CREAM, w=w),
        text(0, 98, body, 'Inter-400', 26, BODY, w=w - 40, lh=1.36),
    ]
    if speed and speed > 1.05:
        items.append(text(0, 268, f'Sped up to {speed:.1f}×  ·  results at real speed', 'Inter-500', 16, MUTED, w=w, align='right'))
    return dict(file=file, w=w, h=300, items=items)


def title_spec(file):
    return dict(file=file, w=W, h=H, bg=BG, items=[
        text(0, 360, 'DeviceMesh', 'InterTight-800', 128, CREAM, w=W, align='center'),
        text(0, 528, 'Spare phones. One mesh.', 'InterTight-500', 44, MUTED, w=W, align='center'),
        text(0, 690, 'Three real devices, recorded in one session. Waits are cut and actions sped up;\n'
             'results play at real speed. The cables are for screen capture and power only.',
             'Inter-400', 22, BODY, w=W, align='center', lh=1.45),
        text(0, 960, 'SNH’26  ·  App Development  ·  SNH-AD-04', 'Inter-500', 20, TAN, w=W,
             align='center', kern=1.5),
    ])


def end_spec(file):
    cols = [('17.9 fps', 'on three phones, vs 12.7 on one\n(1.4×, same dataset; best run 20.7)'),
            ('0 lost', 'frames when a phone dropped\nout in the middle of a run'),
            ('~3 s', 'for another phone to take over\nwhen the coordinator dies')]
    items = [text(0, 210, 'DeviceMesh', 'InterTight-800', 72, CREAM, w=W, align='center'),
             text(0, 310, 'Measured on the three devices in this video', 'Inter-500', 22, MUTED, w=W,
                  align='center')]
    cw = 520; x0 = (W - 3 * cw) // 2
    for i, (v, l) in enumerate(cols):
        x = x0 + i * cw
        items.append(text(x, 450, v, 'InterTight-800', 88, CREAM, w=cw, align='center'))
        items.append(text(x, 570, l, 'Inter-400', 24, BODY, w=cw, align='center', lh=1.35))
        if i:
            items.append(rect(x, 470, 1.5, 180, fill=LINE))
    items.append(text(0, 820, 'Spare phones, one mesh. No server, no cloud.', 'InterTight-500', 30, CREAM, w=W,
                      align='center'))
    items.append(text(0, 880, 'github.com/aakashkamal/devicemesh', 'Inter-500', 28, TAN, w=W, align='center'))
    items.append(text(0, 930, 'Flutter  ·  Dart  ·  TFLite  ·  X25519 + AES-256-GCM',
                      'Inter-400', 20, MUTED, w=W, align='center'))
    return dict(file=file, w=W, h=H, bg=BG, items=items)


# Callouts: a crisp crop of one phone's own recording, filling the camera panel.
CALL_TOP, CALL_H, CALL_W = 64, 494, 973


def callout_geom(crop):
    cw, ch = crop[2], crop[3]
    s = min(CALL_W / cw, CALL_H / ch, 1.6)
    w, h = round(cw * s / 2) * 2, round(ch * s / 2) * 2
    return (CAM[2] - w) // 2, CALL_TOP + (CALL_H - h) // 2, w, h


def callout_specs(take, i, win):
    _, t, hold, phone, crop, label = win
    ox, oy, w, h = callout_geom(crop)
    bg = dict(file=f'{GFX}/call_{take}_{i}_bg.png', w=CAM[2], h=CAM[3], items=[
        rect(0, 0, CAM[2], CAM[3], fill='#1D1814'),
        text(40, 26, label, 'Inter-600', 15, TAN, w=CAM[2] - 80, kern=2.0),
        text(40, 26, 'ZOOMED IN', 'Inter-500', 15, MUTED, w=CAM[2] - 80, kern=2.0, align='right')])
    fg = dict(file=f'{GFX}/call_{take}_{i}_fg.png', w=CAM[2], h=CAM[3], items=[
        rect(ox - 1, oy - 1, w + 2, h + 2, 0, stroke=TAN, sw=2)])
    return [bg, fg]


SW_W, SW_H = 360, 118


def stopwatch_specs(take, a, b, t0, t1):
    out = []
    n = int((b - a) * FPS) + 20
    for k in range(n):
        s = a + k / FPS
        items = []
        if s >= t0:
            v = min(s, t1) - t0
            done = s >= t1
            items = [rect(1, 1, SW_W - 2, SW_H - 2, 16, fill='#15110EE8', stroke=TAN if done else LINE, sw=1.5),
                     text(24, 18, 'GALAXY M13 COORDINATING' if done else 'SINCE THE FORCE-STOP', 'Inter-600', 14,
                          TAN, w=SW_W - 40, kern=1.8),
                     text(24, 40, f'{v:.1f} s', 'InterTight-800', 52, CREAM, w=SW_W - 40)]
        out.append(dict(file=f'{GFX}/sw/{take}_{k:04d}.png', w=SW_W, h=SW_H, items=items))
    return out


def dur(path):
    return float(subprocess.check_output(['ffprobe', '-v', 'error', '-show_entries', 'format=duration',
                                          '-of', 'csv=p=0', path]).decode().strip())


def spans(path):
    out, st = [], None
    if not os.path.exists(path): return out
    for line in open(path):
        k, v = line.split(': '); v = float(v)
        if 'start' in k: st = v
        elif st is not None: out.append((st, v)); st = None
    return out


HOLD = 1.0
HOLD_MIN = 6.0


def base_segments(take):
    """[(a, b, kind, cap, win)] with kind 'act' (sped up), 'hold'/'real'/'call' (1x)."""
    cfg = TAKES[take]
    if cfg.get('segs'):
        segs = [(s[0], s[1], s[3] if len(s) > 3 else 'act', s[2] if len(s) > 2 else 0, None)
                for s in cfg['segs']]
    else:
        d = dur(f'{RAW}/{take}/oneplus.mkv')
        fz = [tuple(map(float, l.split())) for l in open(f'{HERE}/freeze/{take}.freeze') if l.strip()]
        out, t = [], 0.0
        for a, b in fz:
            if a > t: out.append((t, a, 'act', 0))
            if b - a >= HOLD_MIN:
                out.append((a, a + HOLD, 'hold', 0))
            else:
                out.append((a, min(b, a + 1.5), 'act', 0))
            t = b
        if t < d: out.append((t, d, 'act', 0))
        segs = []
        for a, b, k, c in out:
            if b - a < 0.15: continue
            if segs and segs[-1][2] == k and segs[-1][3] == c and abs(a - segs[-1][1]) < 0.3:
                segs[-1] = (segs[-1][0], b, k, c, None)
            else:
                segs.append((a, b, k, c, None))
    for wi, w in enumerate(sorted(cfg.get('win', []), key=lambda w: w[1])):
        kind, a = w[0], w[1]
        b = a + w[2] if kind == 'call' else w[2]
        cap = 0
        for s in segs:
            if s[0] <= a: cap = s[3]
        new = []
        for s in segs:
            if s[1] <= a or s[0] >= b:
                new.append(s); continue
            if s[0] < a: new.append((s[0], a) + s[2:])
            if s[1] > b: new.append((b, s[1]) + s[2:])
        if kind != 'cut':
            new.append((a, b, kind, cap, w))
        segs = sorted((s for s in new if s[1] - s[0] >= 0.15 or s[4]), key=lambda s: s[0])
    return segs


def hero_timeline(take):
    """[(a, b, hero)]: the phone in use takes the big slot; the coordinator by default."""
    cfg = TAKES[take]
    d = dur(f'{RAW}/{take}/oneplus.mkv')
    out, t = [], 0.0
    for a, b, h in cfg['heroes']:
        if a > t: out.append((t, a, 'op'))
        out.append((a, b, h)); t = b
    out.append((t, d + 1, 'op'))
    return out


def plan(take):
    cfg = TAKES[take]
    segs = base_segments(take)
    heroes = hero_timeline(take)
    hold_t = sum(b - a for a, b, k, _, _ in segs if k != 'act')
    act_t = sum(b - a for a, b, k, _, _ in segs if k == 'act')
    speed = max(1.0, act_t / max(1.0, cfg['budget'] - hold_t))
    pieces = []
    for a, b, k, c, w in segs:
        sp = 1.0 if k != 'act' else speed
        if k == 'call':
            h = next(h for ha, hb, h in heroes if ha <= a < hb)
            pieces.append((a, b, sp, h, c, k, w)); continue
        for ha, hb, h in heroes:
            lo, hi = max(a, ha), min(b, hb)
            if hi - lo > 0.05:
                pieces.append((lo, hi, sp, h, c, k, w))
    out = sum((p[1] - p[0]) / p[2] for p in pieces)
    return pieces, speed, out


def graphics():
    os.makedirs(f'{GFX}/sw', exist_ok=True)
    if not os.path.exists(f'{ED}/render'):
        subprocess.run(['swiftc', '-O', f'{HERE}/render.swift', '-o', f'{ED}/render'], check=True)
    if not os.path.exists(f'{GFX}/tab_still.png'):
        subprocess.run(['ffmpeg', '-v', 'error', '-y', '-sseof', '-1', '-i', f'{RAW}/06-sound/tablet.mkv',
                        '-frames:v', '1', '-update', '1', f'{GFX}/tab_still.png'], check=True)
    spec = [title_spec(f'{GFX}/title.png'), end_spec(f'{GFX}/end.png')]
    for h in LAYOUT:
        spec.append(frame_spec(f'{GFX}/frame_{h}.png', hero=h))
        spec.append(frame_spec(f'{GFX}/frame_{h}_notab.png', hero=h, notab=True))
    for take, cfg in TAKES.items():
        pieces, speed, out = plan(take)
        for i, (lab, ti, bo) in enumerate(cfg['cap']):
            spec.append(caption_spec(f'{GFX}/cap_{take}_{i}.png', lab, ti, bo, speed))
        for i, w in enumerate(cfg.get('win', [])):
            if w[0] == 'call': spec += callout_specs(take, i, w)
        if cfg.get('stopwatch'):
            p = next(p for p in pieces if p[5] == 'real')
            spec += stopwatch_specs(take, p[0], p[1], *cfg['stopwatch'])
        print(f'{take}: {out:5.1f}s, sped up {speed:.2f}x, {len(pieces)} pieces')
    json.dump(spec, open(f'{GFX}/spec.json', 'w'))
    subprocess.run([f'{ED}/render', f'{GFX}/spec.json', FONTS], check=True)


def render_piece(take, i, piece, fade_in, fade_out, notab):
    a, b, sp, hero, cap, kind, win = piece
    cfg = TAKES[take]
    d = (b - a) / sp
    lay = LAYOUT[hero]
    tl = f'{b - a + 0.5:.3f}'
    ins = ['-f', 'lavfi', '-i', f'color=c={BG}:s={W}x{H}:r={FPS}:d={d:.3f}',
           '-ss', f'{a:.3f}', '-t', tl, '-i', f'{RAW}/{take}/camera.mkv']
    phones = [p for p in ('op', 'm13', 'tab') if os.path.exists(f'{RAW}/{take}/{FILES[p]}.mkv')
              and not (notab and p == 'tab')]
    for p in phones:
        ins += ['-ss', f'{a:.3f}', '-t', tl, '-i', f'{RAW}/{take}/{FILES[p]}.mkv']
    n = 2 + len(phones)
    loop = lambda path: ['-loop', '1', '-framerate', str(FPS), '-i', path]
    ins += loop(f'{GFX}/frame_{hero}{"_notab" if notab else ""}.png') + loop(f'{GFX}/cap_{take}_{cap}.png')
    k_frame, k_cap = n, n + 1
    n += 2
    rt = f'setpts=(PTS-STARTPTS)/{sp:.4f},fps={FPS}'
    cx, cy, cw, ch, _ = CAM
    f = [f'[1:v]crop=2800:1575:70:200,scale={cw}:{ch}:flags=lanczos,{rt}[cam]']
    chain = f'[0:v][cam]overlay={cx}:{cy}:eof_action=repeat[s0]'
    last = 's0'
    if notab:
        ins += loop(f'{GFX}/tab_still.png')
        x, y, w, h, _ = place('tab', lay['tab'])
        f.append(f'[{n}:v]scale={w}:{h}:flags=lanczos,setsar=1[tst]')
        chain += f';[{last}][tst]overlay={x}:{y}:shortest=1[st]'; last = 'st'; n += 1
    blur = cfg.get('blur')
    for j, p in enumerate(phones):
        x, y, w, h, _ = place(p, lay[p])
        pre = ''
        if blur and blur[0] == p and blur[1] < b and blur[2] > a:
            bx, by, bw, bh = blur[3]
            f.append(f'[{2 + j}:v]split[bq{j}][br{j}];[br{j}]crop={bw}:{bh}:{bx}:{by},boxblur=24:3[bb{j}];'
                     f"[bq{j}][bb{j}]overlay={bx}:{by}:enable='between(t,{blur[1] - a:.3f},{blur[2] - a:.3f})'[bl{j}]")
            src_label = f'bl{j}'
        else:
            src_label = f'{2 + j}:v'
        f.append(f'[{src_label}]scale={w}:{h}:flags=lanczos,setsar=1,{rt}[p{j}]')
        chain += f';[{last}][p{j}]overlay={x}:{y}:eof_action=repeat[s{j + 1}]'
        last = f's{j + 1}'
    if kind == 'call':
        ci = cfg['win'].index(win)
        _, t, hold, phone, crop, label = win
        ox, oy, w, h = callout_geom(crop)
        ins += loop(f'{GFX}/call_{take}_{ci}_bg.png') + loop(f'{GFX}/call_{take}_{ci}_fg.png')
        ins += ['-ss', f'{a:.3f}', '-t', tl, '-i', f'{RAW}/{take}/{FILES[phone]}.mkv']
        kb, kf, kp = n, n + 1, n + 2
        n += 3
        f.append(f'[{kp}:v]fps={FPS},trim=end_frame=1,crop={crop[2]}:{crop[3]}:{crop[0]}:{crop[1]},scale={w}:{h}:flags=lanczos,setsar=1,tpad=stop_mode=clone:stop_duration={hold + 1},setpts=PTS-STARTPTS[cz]')
        chain += (f';[{last}][{kb}:v]overlay={cx}:{cy}:shortest=1[cb];[cb][cz]overlay={cx + ox}:{cy + oy}:eof_action=repeat[cc]'
                  f';[cc][{kf}:v]overlay={cx}:{cy}:shortest=1[cl]')
        last = 'cl'
    chain += f';[{last}][{k_frame}:v]overlay=0:0:shortest=1[fr];[fr][{k_cap}:v]overlay={CAM[0]}:{CAP_Y}:shortest=1'
    if kind == 'real' and cfg.get('stopwatch'):
        ins += ['-framerate', str(FPS), '-i', f'{GFX}/sw/{take}_%04d.png']
        chain += f'[sw0];[sw0][{n}:v]overlay={cx + cw - SW_W - 24}:{cy + 24}:eof_action=repeat'
        n += 1
    fades = []
    if fade_in: fades.append('fade=t=in:st=0:d=0.3')
    if fade_out: fades.append(f'fade=t=out:st={max(0, d - 0.35):.3f}:d=0.35')
    chain += (',' + ','.join(fades) if fades else '') + ',format=yuv420p[v]'
    outp = f'{CLIPS}/seg/{take}_{i:03d}.mp4'
    subprocess.run(['ffmpeg', '-hide_banner', '-loglevel', 'error', '-y', *ins,
                    '-filter_complex', ';'.join(f) + ';' + chain, '-map', '[v]', '-t', f'{d:.3f}',
                    '-r', str(FPS), '-c:v', 'libx264', '-preset', 'medium', '-crf', '17',
                    '-pix_fmt', 'yuv420p', outp], check=True)
    return outp


def render_take(take):
    from concurrent.futures import ThreadPoolExecutor
    os.makedirs(f'{CLIPS}/seg', exist_ok=True)
    cfg = TAKES[take]
    pieces, speed, out = plan(take)
    n = len(pieces)
    with ThreadPoolExecutor(4) as ex:
        files = list(ex.map(lambda ip: render_piece(take, ip[0], ip[1], ip[0] == 0, ip[0] == n - 1,
                                                    cfg.get('notab', False)), enumerate(pieces)))
    with open(f'{CLIPS}/seg/{take}.txt', 'w') as fh:
        for fp in files: fh.write(f"file '{fp}'\n")
    subprocess.run(['ffmpeg', '-hide_banner', '-loglevel', 'error', '-y', '-f', 'concat', '-safe', '0',
                    '-i', f'{CLIPS}/seg/{take}.txt', '-c', 'copy', f'{CLIPS}/{take}.mp4'], check=True)
    print(f'{take}: {dur(f"{CLIPS}/{take}.mp4"):.1f}s (planned {out:.1f}s, sped up {speed:.2f}x, {n} pieces)',
          flush=True)


TITLE_S, END_S = 5.0, 8.0


def card(name, seconds):
    subprocess.run(['ffmpeg', '-hide_banner', '-loglevel', 'error', '-y', '-loop', '1', '-framerate', str(FPS),
                    '-i', f'{GFX}/{name}.png', '-vf',
                    f'fade=t=in:st=0:d=0.4,fade=t=out:st={seconds - 0.4}:d=0.4,format=yuv420p',
                    '-t', str(seconds), '-c:v', 'libx264', '-preset', 'medium', '-crf', '17',
                    f'{CLIPS}/_{name}.mp4'], check=True)


def final():
    card('title', TITLE_S); card('end', END_S)
    parts = ['_title'] + list(TAKES) + ['_end']
    t = 0.0
    for p in parts:
        print(f'{int(t // 60)}:{t % 60:05.2f}  {p}')
        t += dur(f'{CLIPS}/{p}.mp4')
    with open(f'{CLIPS}/list.txt', 'w') as fh:
        for p in parts:
            fh.write(f"file '{CLIPS}/{p}.mp4'\n")
    outp = os.path.expanduser('~/Movies/DeviceMesh-demo.mp4')
    subprocess.run(['ffmpeg', '-hide_banner', '-loglevel', 'error', '-y', '-f', 'concat', '-safe', '0',
                    '-i', f'{CLIPS}/list.txt', '-f', 'lavfi', '-i', 'anullsrc=r=48000:cl=stereo',
                    '-map', '0:v', '-map', '1:a', '-shortest', '-c:v', 'copy', '-c:a', 'aac', '-b:a', '128k',
                    '-movflags', '+faststart', outp], check=True)
    print(outp, f'{dur(outp):.1f}s')


if __name__ == '__main__':
    what = sys.argv[1]
    if what == 'graphics': graphics()
    elif what == 'takes':
        for t in (sys.argv[2:] or TAKES):
            render_take(t)
    elif what == 'final': final()
    elif what == 'plan':
        for t in (sys.argv[2:] or TAKES):
            ps, sp, out = plan(t)
            print(t, f'{out:.1f}s', f'{sp:.2f}x')
            for p in ps: print('   ', f'{p[0]:7.2f} {p[1]:7.2f} {p[2]:.2f}x {p[3]:4} cap{p[4]} {p[5]}')
