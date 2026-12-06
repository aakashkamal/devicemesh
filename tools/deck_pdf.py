"""Exports the submission deck (docs/deck) to a PDF with Chrome: one 1920x1080 page per slide.

  python3 tools/deck_pdf.py --project-id=ID --video=URL   # writes docs/deck/DeviceMesh-SNH26.pdf

The Project ID and video link fill the slides' placeholders at export time only, so
personal details (SNH uses the registered email as the Project ID) stay out of git.
"""
import json, os, re, subprocess, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DECK = f'{ROOT}/docs/deck'
FONTS = f'{ROOT}/app/assets/fonts'
BLOBS = {  # asset URLs of the claude.ai deck -> screenshots in this repo
    '/_blob/0a7ca6c686a25b3a5db0e50028c0af83': f'{ROOT}/docs/screens/coordinator_live.png',
    '/_blob/c92583f4c7d7525fbf3fc230546407c0': f'{ROOT}/docs/screens/scene_live.png',
    '/_blob/ca6ff7c76013def17c8c7590595e0719': f'{ROOT}/docs/screens/security_sheet.png',
}
CHROME = '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'


def main():
    order = json.load(open(f'{DECK}/deck.json'))['order']
    faces = ''.join(
        f"@font-face {{ font-family: '{fam}'; font-weight: {w}; src: url('file://{FONTS}/{f}-{w}.ttf'); }}\n"
        for fam, f in (('Inter', 'Inter'), ('Inter Tight', 'InterTight')) for w in (400, 500, 600, 800))
    slides = []
    for sid in order:
        html = open(f'{DECK}/slides/{sid}.html').read()
        html = re.sub(r'<aside>.*?</aside>', '', html, flags=re.S)
        for k, v in BLOBS.items():
            html = html.replace(k, f'file://{v}')
        for flag, hole in (('--project-id=', '[Project ID]'), ('--video=', '[demo video link]')):
            val = next((a[len(flag):] for a in sys.argv if a.startswith(flag)), None)
            if val: html = html.replace(hole, val)
        slides.append(html)
    page = f"""<!DOCTYPE html><html><head><meta charset="utf-8"><style>
{faces}
@page {{ size: 1920px 1080px; margin: 0; }}
html, body {{ margin: 0; padding: 0; }}
{open(f'{DECK}/deck.css').read()}
section {{ width: 1920px; height: 1080px; overflow: hidden; page-break-after: always; break-after: page; }}
.fade-up {{ animation: none !important; }}
* {{ -webkit-print-color-adjust: exact; print-color-adjust: exact; }}
</style></head><body>{''.join(slides)}</body></html>"""
    src = f'{DECK}/print.html'
    open(src, 'w').write(page)
    out = f'{DECK}/DeviceMesh-SNH26.pdf'
    subprocess.run([CHROME, '--headless=new', '--disable-gpu', '--allow-file-access-from-files',
                    '--no-pdf-header-footer', f'--print-to-pdf={out}', f'file://{src}'],
                   check=True, capture_output=True)
    os.remove(src)
    print(out, f'{os.path.getsize(out) / 1024:.0f} KB, {len(order)} slides')


if __name__ == '__main__':
    main()
