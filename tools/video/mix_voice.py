"""Lays a one-take voice-over onto the silent demo video, one paragraph per section.

  python3 tools/video/mix_voice.py ~/Movies/devicemesh-voice/vo_full_XXXXXX.mp3 [--line=10:vo_line10.mp3]

--line puts a separately generated paragraph (1-based) in its place; the take then
holds every other paragraph.

Finds the pauses between paragraphs, cuts the take there, and starts each
paragraph at its time in docs/voiceover.md. Writes ~/Movies/DeviceMesh-demo-vo.mp4
and reports any paragraph that runs into the next one.
"""
import os, re, subprocess, sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
VIDEO = os.path.expanduser('~/Movies/DeviceMesh-demo.mp4')
OUT = os.path.expanduser('~/Movies/DeviceMesh-demo-vo.mp4')
LEAD = 0.25  # seconds of breath kept before each paragraph


def starts():
    out = []
    for line in open(f'{ROOT}/docs/voiceover.md'):
        m = re.match(r'\| (\d+):(\d\d) \|', line)
        if m: out.append(int(m[1]) * 60 + int(m[2]))
    return out


def dur(path):
    return float(subprocess.check_output(['ffprobe', '-v', 'error', '-show_entries', 'format=duration',
                                          '-of', 'csv=p=0', path]).decode())


def silences(path):
    log = subprocess.run(['ffmpeg', '-nostdin', '-hide_banner', '-i', path, '-af', 'silencedetect=noise=-38dB:d=0.35',
                          '-f', 'null', '-'], capture_output=True, text=True).stderr
    s = [float(x) for x in re.findall(r'silence_start: ([\d.]+)', log)]
    e = [float(x) for x in re.findall(r'silence_end: ([\d.]+)', log)]
    return list(zip(s, e))


def paragraphs():
    return open(f'{ROOT}/docs/voiceover_tts.txt').read().strip().split('\n\n')


def align(gaps, total, paras):
    """Picks one pause per paragraph break so that every paragraph's length is as close as
    possible to its share of the take (by characters); longer pauses are slightly preferred."""
    import math
    m, K = len(paras), len(gaps)
    if K < m - 1:
        sys.exit(f'Found {K} pauses, need {m - 1}: split the take by hand.')
    speech = total - sum(b - a for a, b in gaps)
    want = [speech * len(p) / sum(len(q) for q in paras) for p in paras]

    def seg_cost(start, end, j):
        d = end - start
        return INF if d <= 0.3 else math.log(d / want[j]) ** 2

    INF = float('inf')
    # cost[j][k]: paragraphs 0..j placed, break j at pause k.
    cost = [[INF] * K for _ in range(m - 1)]
    back = [[-1] * K for _ in range(m - 1)]
    for k in range(K):
        cost[0][k] = seg_cost(0.0, gaps[k][0], 0) - 0.3 * (gaps[k][1] - gaps[k][0])
    for j in range(1, m - 1):
        for k in range(j, K):
            for kp in range(j - 1, k):
                if cost[j - 1][kp] == INF: continue
                c = cost[j - 1][kp] + seg_cost(gaps[kp][1], gaps[k][0], j) - 0.3 * (gaps[k][1] - gaps[k][0])
                if c < cost[j][k]:
                    cost[j][k], back[j][k] = c, kp
    k = min(range(K), key=lambda k: cost[m - 2][k] + seg_cost(gaps[k][1], total, m - 1))
    picks = []
    for j in range(m - 2, -1, -1):
        picks.append(k); k = back[j][k]
    picks.reverse()
    out = [gaps[k] for k in picks]
    starts_ = [0.0] + [g[1] for g in out]; ends_ = [g[0] for g in out] + [total]
    for j, (st, en) in enumerate(zip(starts_, ends_)):
        r = (en - st) / want[j]
        if not 0.6 < r < 1.6:
            print(f'  check paragraph {j + 1}: {en - st:.1f}s for an expected {want[j]:.1f}s')
    return out


def mean_db(path):
    log = subprocess.run(['ffmpeg', '-nostdin', '-hide_banner', '-i', path, '-af', 'volumedetect', '-f', 'null', '-'],
                         capture_output=True, text=True).stderr
    return float(re.search(r'mean_volume: ([-\d.]+) dB', log)[1])


def main():
    take = sys.argv[1]
    extra = {int(x.split('=', 1)[1].split(':', 1)[0]): os.path.expanduser(x.split(':', 1)[1])
             for x in sys.argv[2:] if x.startswith('--line=')}
    t0 = starts()
    n = len(t0)
    m = n - len(extra)  # paragraphs in the take
    total = dur(take)
    gaps = [g for g in silences(take) if 0.3 < g[0] and g[1] < total - 0.3]
    breaks = align(gaps, total, [p for i, p in enumerate(paragraphs(), 1) if i not in extra])
    cuts = [(0.0, breaks[0][0])] + [(breaks[i][1] - LEAD, breaks[i + 1][0]) for i in range(m - 2)] + \
           [(breaks[-1][1] - LEAD, total)]
    shortest_break = min(b[1] - b[0] for b in breaks)
    print(f'take {total:.1f}s, {m} paragraphs (+{len(extra)} separate), shortest paragraph break {shortest_break:.2f}s')
    # Separately made lines are matched to the take's loudness before the mix.
    ref = mean_db(take)
    inputs = [take] + list(extra.values())
    segs, it = [], iter(cuts)
    for i in range(1, n + 1):
        if i in extra:
            k = 1 + list(extra).index(i)
            segs.append((k, 0.0, dur(extra[i]), ref - mean_db(extra[i])))
        else:
            a, b = next(it)
            segs.append((0, a, b, 0.0))
    filt = ['[0:a]asplit=' + str(m) + ''.join(f'[s{i}]' for i in range(m))]
    labels, prev_end, si = [], -1.0, 0
    for i, ((k, a, b, gain), t) in enumerate(zip(segs, t0)):
        at = max(t, prev_end + 0.3)
        flag = '' if at == t else f'  <- starts {at - t:.1f}s late (previous line runs over)'
        print(f'{int(at // 60)}:{at % 60:04.1f}  {b - a:4.1f}s{"  (separate line)" if k else ""}{flag}')
        src = f'[s{si}]' if k == 0 else f'[{k}:a]'
        if k == 0: si += 1
        filt.append(f'{src}atrim={a:.3f}:{b:.3f},asetpts=PTS-STARTPTS,aresample=44100,'
                    f'aformat=channel_layouts=mono,volume={gain:.2f}dB,adelay={int(at * 1000)}:all=1[p{i}]')
        labels.append(f'[p{i}]')
        prev_end = at + (b - a)
    vlen = dur(VIDEO)
    if prev_end > vlen:
        print(f'warning: voice ends at {prev_end:.1f}s, after the video ({vlen:.1f}s)')
    filt.append(''.join(labels) + f'amix=inputs={n}:normalize=0,loudnorm=I=-16:TP=-1.5:LRA=11,'
                f'apad,atrim=0:{vlen:.3f}[a]')
    track = OUT.replace('.mp4', '.wav')
    subprocess.run(['ffmpeg', '-nostdin', '-hide_banner', '-loglevel', 'error', '-y',
                    *sum((['-i', x] for x in inputs), []), '-filter_complex', ';'.join(filt), '-map', '[a]', '-ar', '48000', track], check=True)
    subprocess.run(['ffmpeg', '-nostdin', '-hide_banner', '-loglevel', 'error', '-y', '-i', VIDEO, '-i', track,
                    '-map', '0:v', '-map', '1:a', '-c:v', 'copy', '-c:a', 'aac', '-b:a', '192k',
                    '-movflags', '+faststart', OUT], check=True)
    print(OUT, f'{dur(OUT):.1f}s')


if __name__ == '__main__':
    main()
