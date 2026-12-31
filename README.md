# Sisyphus

Sisyphus is an offline macOS reader for PDFs, DRM-free EPUB, MOBI, and AZW3 ebooks, bundled DjVu documents, HTML files, CBR/CBZ comics, and text files. Markdown opens as source text. The library remembers your place and bookmarks when you quit.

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

## Reading

Press **⌘O** to import books, or drop them onto the window. Search the library by title or author. Opening the same file again returns you to its saved position.

| Action | Shortcut |
| --- | --- |
| Find text in the PDF or current EPUB section | ⌘F |
| Bookmark your position | ⌘D |
| Increase or decrease zoom or text size | ⌘= or ⌘− |
| Move to the previous or next page or section | ⌘← or ⌘→ |
| Return to the library | ⌘[ |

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
