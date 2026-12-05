"""Lays a one-take voice-over onto the silent demo video, one paragraph per section.

  python3 tools/video/mix_voice.py ~/Movies/devicemesh-voice/vo_full_XXXXXX.mp3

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


def main():
    take = sys.argv[1]
    t0 = starts()
    n = len(t0)
    total = dur(take)
    gaps = [g for g in silences(take) if 0.3 < g[0] and g[1] < total - 0.3]
    # The n-1 longest pauses are the paragraph breaks.
    breaks = sorted(sorted(gaps, key=lambda g: g[1] - g[0], reverse=True)[:n - 1])
    if len(breaks) < n - 1:
        sys.exit(f'Found {len(breaks)} pauses, need {n - 1}: split the take by hand.')
    cuts = [(0.0, breaks[0][0])] + [(breaks[i][1] - LEAD, breaks[i + 1][0]) for i in range(n - 2)] + \
           [(breaks[-1][1] - LEAD, total)]
    shortest_break = min(b[1] - b[0] for b in breaks)
    print(f'take {total:.1f}s, {n} paragraphs, shortest paragraph break {shortest_break:.2f}s')
    filt, labels, prev_end = ['[0:a]asplit=' + str(n) + ''.join(f'[s{i}]' for i in range(n))], [], -1.0
    for i, ((a, b), t) in enumerate(zip(cuts, t0)):
        at = max(t, prev_end + 0.3)
        flag = '' if at == t else f'  <- starts {at - t:.1f}s late (previous line runs over)'
        print(f'{int(at // 60)}:{at % 60:04.1f}  {b - a:4.1f}s{flag}')
        filt.append(f'[s{i}]atrim={a:.3f}:{b:.3f},asetpts=PTS-STARTPTS,adelay={int(at * 1000)}:all=1[p{i}]')
        labels.append(f'[p{i}]')
        prev_end = at + (b - a)
    vlen = dur(VIDEO)
    if prev_end > vlen:
        print(f'warning: voice ends at {prev_end:.1f}s, after the video ({vlen:.1f}s)')
    filt.append(''.join(labels) + f'amix=inputs={n}:normalize=0,loudnorm=I=-16:TP=-1.5:LRA=11,'
                f'apad,atrim=0:{vlen:.3f}[a]')
    track = OUT.replace('.mp4', '.wav')
    subprocess.run(['ffmpeg', '-nostdin', '-hide_banner', '-loglevel', 'error', '-y', '-i', take,
                    '-filter_complex', ';'.join(filt), '-map', '[a]', '-ar', '48000', track], check=True)
    subprocess.run(['ffmpeg', '-nostdin', '-hide_banner', '-loglevel', 'error', '-y', '-i', VIDEO, '-i', track,
                    '-map', '0:v', '-map', '1:a', '-c:v', 'copy', '-c:a', 'aac', '-b:a', '192k',
                    '-movflags', '+faststart', OUT], check=True)
    print(OUT, f'{dur(OUT):.1f}s')


if __name__ == '__main__':
    main()
