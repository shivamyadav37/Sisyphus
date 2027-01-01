# Sisyphus polish audit

A review of the reader as it stands, compared with Apple Books, Kindle for Mac,
Calibre's viewer, Thorium, Skim, and Foliate. Ordered by impact per unit of work.

> **Status:** section A (A1–A10) is implemented — see the View menu, Settings (⌘,),
the Find bar counter, the go-to-page field, the library progress bars, and the sort
button. Sections B and C are still open.

## Already solid

- Fetching, parsing, and rendering are format-correct: EPUB 2/3, MOBI/AZW3 with
  PDB tables, DjVu, CBR/CBZ, PDF.
- Position restore is real (`Place.section/offset/character`), and it survives launches.
- Comic handling is better than most desktop readers (spreads, RTL, fit modes).
- Themes recolor paginated PDFs through `contentFilters`, which is rare.
- Discover is genuinely differentiated — no other macOS reader searches five open catalogs.
- Offline posture: scripts blocked, non-persistent data store, custom `book://` scheme handler.

## A. Quick wins (small diffs, high visibility)

| # | Gap | How the others do it | Where |
| --- | --- | --- | --- |
| A1 | Page turn only on ⌘←/⌘→ | Apple Books, Kindle and Skim use bare ← / → and Space | `Interface.swift` toolbar buttons |
| A2 | Window title is always "Sisyphus" | Every macOS document app shows the book name (and the proxy icon) | `App.swift:37` |
| A3 | "Remove from Library" deletes files instantly, no confirm or undo | Apple Books asks; Finder moves to Trash | `Library.swift:434` |
| A4 | No "Go to page" field | Kindle has a page slider; Skim has ⌘G | reader footer |
| A5 | Library shows "3 of 15 sections" but no percentage or bar | Apple Books puts a bar under every cover, Kindle shows "% read" | `Interface.swift` cover cell |
| A6 | No sort control (implicitly sorted by `opened` descending) | Books/Kindle sort by Recent, Title, Author, Manual | `Interface.swift` `shelf` |
| A7 | No hover feedback on cover cards or toolbar icons | macOS convention: 4–8% overlay + pointer | `.buttonStyle(.plain)` usages |
| A8 | No ⌘, preferences or Help menu | Standard macOS app menu items; View menu for zoom/theme | `App.swift` menu construction |
| A9 | Zoom is stateless (no %, no reset, no fit) | ⌘0 to reset, current zoom shown | `Reader.adjust` |
| A10 | "Find" is one match at a time with plain text feedback | Books: results list, "3 of 17", matched text highlighted | `Reader.submit` |

## B. Medium (a day or two each, changes how the app feels)

| # | Gap | How the others do it |
| --- | --- | --- |
| B1 | **Table of contents is a `Picker` capped at 280pt** | Apple Books/Kindle: collapsible sidebar listing chapters, current chapter highlighted, nesting for EPUB 3 nav |
| B2 | Read-only typography: only font size (14–32) | Kindle: font family, line spacing, margins, alignment, publisher override. Books: same plus bold/justify |
| B3 | PDF has no outline, no thumbnails, no fit-width/fit-page, no rotate | Skim: outline + thumbnails + fit modes; Preview: rotate and crop |
| B4 | Progress is text only | Kindle: scrubber with chapter ticks; Books: slider at chapter granularity |
| B5 | Discover has no skeleton/failed-source state per catalog | Show per-source status ("arXiv: no results", retry) rather than one spinner |
| B6 | Bookmarks are a `Menu`, unnamed, uneditable | Books: list with excerpt + date; allow rename, note, delete |
| B7 | No reader-mode history (internal link → no Back) | Foliate: history stack with Cmd+[ / Cmd+]... note Cmd+[ is already the Library shortcut |
| B8 | Markdown opens as raw source | Render it (MarkdownUI-style), keep raw view behind a toggle |

## C. Larger features worth considering (differentiation)

| # | Feature | Reference |
| --- | --- | --- |
| C1 | Highlights + notes with 4 colors and export to Markdown | Apple Books, Kindle, Skim annotations |
| C2 | Library-wide full-text search ("find in my books") | Calibre, Readdle Spark |
| C3 | Collections / smart shelves (read, unread, authors) | Apple Books collections, Calibre tags |
| C4 | Read-aloud via `AVSpeechSynthesizer` | Kindle, Books |
| C5 | iCloud progress sync (opt-in) | Books/Kindle default behavior |
| C6 | Fine-grained keyboard map + ⌘/ shortcut sheet | Kindle and Skim both ship a cheat sheet |

## Notes on things that are not polish

- Notarizing and Developer ID signing matter for the DMG, not for the UI.
- MOBI/AZW3 and DjVu rows in the library could carry a "converted" note; not a defect.
