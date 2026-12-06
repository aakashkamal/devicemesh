# Submission deck source

The 14-slide deck for the SNH'26 submission, in the format the form asks for
(https://snh.hiringspectov.com/submission/format/): 01 Basic information, 02 Problem and context,
03 Solution overview, 04 App Development, 05 Impact and demo, then the App Development checklist.

It was built as a claude.ai "Slides" artifact (16:9, 1920x1080 per slide). These are its files:

- `deck.json`: title, slide order, sections, fonts (Inter Tight + Inter from Google Fonts)
- `deck.css`: shared look (the app's palette: warm grey, latte `#E8D5BE`, espresso `#2B1A10`, roast `#8B5E3C`)
- `slides/<id>.html`: one `<section>` per slide, speaker notes in the `<aside>`

## Rebuilding it on another claude.ai account

1. Ask Claude to create a new deck from the Slides artifact type, then publish these files to it under
   `project/` (`project/deck.json`, `project/deck.css`, `project/slides/*.html`).
2. Upload the screenshots below as assets of that new deck and replace each `/_blob/<id>` in the
   slides with the new asset URL:

| Old asset URL in slides | File in this repo | Used on |
|---|---|---|
| `/_blob/0a7ca6c686a25b3a5db0e50028c0af83` | `docs/screens/coordinator_live.png` | cover |
| `/_blob/c92583f4c7d7525fbf3fc230546407c0` | `docs/screens/scene_live.png` | solution |
| `/_blob/ca6ff7c76013def17c8c7590595e0719` | `docs/screens/security_sheet.png` | security |

(`bench_done.png`, `worker_camera.png`, `invite_sheet.png` and `role.png` were uploaded too but are not used yet.)

3. Fill the placeholders before exporting: `[Project ID]` (cover) and `[demo video link]` (closing).
4. Export as PDF, upload it to Google Drive, share as "Anyone with the link: Viewer", and paste that link in
   the form.

**PDF export:** `python3 tools/deck_pdf.py` prints every slide (1920x1080) to `docs/deck/DeviceMesh-SNH26.pdf` with Chrome, using the screenshots in `docs/screens/` and the app's fonts.

Without Claude: the slides are plain HTML/CSS. Put `deck.css` and the slide sections into one HTML page
(each `section` 1920x1080) and print it to PDF from Chrome, or rebuild them by hand in Google Slides or
PowerPoint from the text.

## Still to update after the phone re-test
- Results slide (`slides/results.html`) and the README table: replace with the new numbers if the re-test
  differs (the scheduler changed, so live Vision may now use both phones).
- Mesh Scene: done (card on `slides/solution.html`, screenshot `docs/screens/scene_live.png`).
