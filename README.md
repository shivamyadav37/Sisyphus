# Sisyphus

Sisyphus is an offline macOS reader for PDFs, DRM-free EPUB, MOBI, and AZW3 ebooks, bundled DjVu documents, HTML files, CBR/CBZ comics, and text files. Markdown opens as source text. The library remembers your place and bookmarks when you quit.

## Features

- **One library for every format** — PDF, DRM-free EPUB 2/3, MOBI, AZW3/KF8, DjVu, HTML, CBR/CBZ comics, plain text, and Markdown source, all imported by ⌘O or drag-and-drop.
- **Library that remembers** — cover thumbnails, format filters, title/author search, per-book progress ("3 of 15 sections", "132 of 550 pages"), bookmarks, and reopening a file returns you to your saved position.
- **Real reading tools** — text search, bookmarking with ⌘D, zoom and text sizing, previous/next page or section navigation, and a table-of-contents picker for EPUB chapter jumps.
- **Seven reading themes** — Parchment, Dark, Sepia, Solarized, Midnight, High Contrast, and a Custom theme built from macOS color pickers for page, sidebar, text, and accent colors. Themes also recolour PDFs, including scanned pages.
- **Comic smarts** — natural page ordering, `ComicInfo.xml` metadata, single-page or two-page spreads, LTR/manga RTL direction, and fit-window or fit-width zoom.
- **Discover built in** — parallel search across Project Gutenberg, Open Library, Internet Archive, Unglue.it, and arXiv, with cover art, license tags, and one-click download into the library.
- **Fully offline and private** — everything you import lives in `~/Library/Application Support/Sisyphus/`; reading and rendering never phone home.
- **Native and tiny** — a single Swift/AppKit + SwiftUI window with no Electron, no account, and no network requirement.

## Screenshots

**Library.** Cover grid, format filters, title/author search, and saved progress for every book.

![Sisyphus library showing the EPUB and PDF cover cards, format filters, and search field](assets/screenshots/library.png)

**Read.** Reflowable EPUB with a chapter picker and themed Georgia typography, or PDF with continuous scrolling, in-document search, zoom, and color filters.

| EPUB · chapter navigation | PDF · continuous pages |
| --- | --- |
| ![Alice in Wonderland open in the EPUB reader with the chapter picker and section navigation](assets/screenshots/reader-epub.png) | ![Site Reliability Engineering open in the PDF reader with the parchment filter and page indicator](assets/screenshots/reader-pdf.png) |

**Themes.** Parchment, Dark, Sepia, Solarized, Midnight, High Contrast, and a fully custom page/sidebar/text/accent palette — applied to EPUB, text, and PDFs alike.

![Alice in Wonderland in the Midnight reading theme](assets/screenshots/reader-dark.png)

**Discover.** Search Project Gutenberg, Open Library, Internet Archive, Unglue.it, and arXiv in parallel, browse covers and licenses, and download DRM-free books directly into your library.

![Discover tab searching all five open book catalogs, with source filters, cover grid, license tags, and Get buttons](assets/screenshots/discover.png)

## Supported formats

| Format | Extensions | Details |
| --- | --- | --- |
| PDF | `.pdf` | Unlocked PDFs, with continuous page scrolling, text search, zoom, and themes (including scanned pages). |
| EPUB | `.epub` | DRM-free EPUB 2 and EPUB 3, with table of contents, chapter navigation, internal links, local images, and covers. |
| MOBI / AZW | `.mobi`, `.azw` | DRM-free PalmDOC and MOBI ebooks (uncompressed, PalmDOC LZ77, and HUFF/CDIC), with metadata, embedded images, covers, and section navigation. |
| AZW3 / KF8 | `.azw3`, `.kf8` | DRM-free KF8 and dual MOBI+KF8 ebooks, with FDST stylesheet flows, embedded images, covers, and section navigation. |
| DjVu | `.djvu`, `.djv` | Single-page and bundled multi-page DjVu documents rendered offline via bundled DjVu.js, with zoom, themes, and embedded text search. |
| HTML | `.html`, `.htm`, `.xhtml` | Standalone HTML documents opened offline with scripts disabled, metadata extraction, themes, text sizing, and search. |
| Comics | `.cbr`, `.cbz` | Unencrypted RAR4/RAR5 and ZIP comic archives with natural page ordering, `ComicInfo.xml` metadata, cover thumbnails, single/two-page spreads, LTR/manga RTL direction, and fit-window/fit-width zoom modes. |
| Plain text | `.txt` | UTF-8, or UTF-16 with a byte-order mark; displayed as formatted text. |
| Markdown | `.md`, `.markdown` | Opens as source text, with the same themes and text sizing. |

Not supported: DRM-protected ebooks (EPUB/MOBI/AZW3), password-protected PDFs, encrypted comic archives, and indirect multi-file DjVu documents.

DjVu decoding is powered offline by [DjVu.js](assets/djvujs-LICENSE.md) (GPL v2 or later).

## Build and run

Use macOS 14 or later with Xcode or the Xcode Command Line Tools installed. The build uses Swift, PDFKit, WebKit, and the system archive library.

```sh
./build.sh
open dist/Sisyphus.app
```

The script builds and signs a local app for your Mac. Run the automated tests with a Swift toolchain that includes Swift Testing.

```sh
./test.sh
```

## Package a DMG

`package.sh` turns the built app into a versioned drag-to-install disk image. It only uses tools that ship with macOS — `hdiutil`, `PlistBuddy`, and Finder scripting — so there is nothing to install.

```sh
./package.sh                # package the version currently in Info.plist
./package.sh --version 0.2.0 --tag   # bump, build, package, and tag v0.2.0
```

The version lives in `Info.plist` (`CFBundleShortVersionString` / `CFBundleVersion`) and becomes part of the file name:

```sh
dist/Sisyphus-0.2.0.dmg
dist/Sisyphus-0.2.0.dmg.sha256
```

| Flag | Effect |
| --- | --- |
| `--version x.y.z` | Writes the version into `Info.plist` before building |
| `--no-build` | Packages the existing `dist/Sisyphus.app` without rebuilding |
| `--no-layout` | Skips the Finder window arrangement |
| `--tag` | Creates an annotated `v<version>` git tag |

The image opens as a 660×420 window with the parchment backdrop from `assets/dmg-background.png`, the app icon on the left, an `Applications` drop target on the right, and an arrow between them. Regenerate the backdrop with:

```sh
swift Tools/make_dmg_background.swift assets/dmg-background.png
```

Arranging the window needs Finder Automation permission for your terminal. If that is refused, the script prints a warning and the image is still built, just with the default icon layout.

## Reading

Press **⌘O** to import books, or drop them onto the window. Search the library by title or author. Opening the same file again returns you to its saved position.

| Action | Shortcut |
| --- | --- |
| Next page or section | →, Space, or ⌘→ |
| Previous page or section | ←, ⇧Space, or ⌘← |
| Find text in the PDF or current EPUB section | ⌘F |
| Table of contents | ⌘T |
| Bookmark your position | ⌘D |
| Go to a page | ⌘G |
| Increase or decrease zoom or text size | ⌘+ or ⌘− |
| Back to actual size | ⌘0 |
| Return to the library | ⌘[ |
| Settings / keyboard shortcuts | ⌘, / ⌘/ |

Pages turn on the bare arrow keys and Space, the way they do in Apple Books and Kindle — the keys are ignored while you are typing in a search or page-number field. The library card for each book shows a progress bar and percentage, and the sort button beside the search field switches between Recently read, Title, and Author. Removing a book asks first, and Reveal in Finder shows its stored copy.

The **Contents** sidebar (⌘T) lists EPUB chapters and, for PDFs, the document's own outline, indented by depth, with the section you are reading highlighted and scrolled into view. Click a row to jump.

Reflowable books also take typography settings from **Settings** (⌘,): font family (Georgia, Charter, Palatino, or System Sans), line spacing, page width, and left or justified alignment. Changes apply instantly without reloading the chapter.

Use the theme menu in the reader toolbar or library sidebar to choose Parchment, Dark, Sepia, Solarized, Midnight, or High Contrast. A Custom theme also lets you choose page, sidebar, text, and accent colors with macOS color pickers. Themes apply to PDFs, including scanned pages, and EPUB/text content. Sisyphus remembers the theme and custom colors across launches.

Imported content, bookmarks, and reading positions are stored locally in `~/Library/Application Support/Sisyphus/`.

## Discover

Switch to **Discover** in the sidebar to search and download free, open-licensed books directly into your library. All sources are public domain, Creative Commons, or open access (no DRM, borrowing-only collections, or pirated sources):

| Source | License | Formats |
| --- | --- | --- |
| Project Gutenberg | Public domain | EPUB |
| Open Library | Public scans via Internet Archive | EPUB, PDF, DjVu |
| Internet Archive | Public domain & Creative Commons (excludes lending-only items) | EPUB, PDF, DjVu |
| Unglue.it | Creative Commons & public domain | EPUB, PDF |
| arXiv | Open access | PDF |

Select **All sources** to search across all five catalogs in parallel, or pick a single source in the sidebar for focused browsing and pagination.

## Acknowledgements

Sisyphus was developed with the help of AI coding assistants, used for code review, bug fixing, tests, and feature implementation.
