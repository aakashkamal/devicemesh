# Submission deck

The 14-slide deck for the SNH'26 submission, in the order the official format asks for
(https://snh.hiringspectov.com/submission/format/): 01 Basic information, 02 Problem and context,
03 Solution overview, 04 App Development, 05 Impact and demo, then the App Development checklist.

The slides are plain HTML and CSS, 16:9 at 1920x1080 each:

- `deck.json`: title, slide order and sections
- `deck.css`: shared look (the app's palette: warm grey, latte `#E8D5BE`, espresso `#2B1A10`, roast `#8B5E3C`)
- `slides/<id>.html`: one `<section>` per slide, speaker notes in the `<aside>`

Screenshots are frames from the real phones' screen recordings, in `docs/screens/` (`real_coordinator.png`,
`real_scene_sentry.png`, `real_security.png`).

## Export to PDF

```
python3 tools/deck_pdf.py --project-id=<registered email>
```

This prints every slide with Chrome to `docs/deck/DeviceMesh-SNH26.pdf`, using the app's bundled fonts. The
Project ID is filled in at export time only, so it is never committed; the PDF itself is git-ignored.
