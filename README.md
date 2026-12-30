# Sisyphus

Sisyphus is an offline macOS reader for PDFs, DRM-free EPUBs, and text files. Markdown opens as source text. The library remembers your place and bookmarks when you quit.

## Supported formats

| Format | Extensions | Details |
| --- | --- | --- |
| PDF | `.pdf` | Unlocked PDFs, with continuous page scrolling, text search, zoom, and themes (including scanned pages). |
| EPUB | `.epub` | DRM-free EPUB 2 and EPUB 3, with table of contents, chapter navigation, internal links, local images, and covers. |
| Plain text | `.txt` | UTF-8, or UTF-16 with a byte-order mark; displayed as formatted text. |
| Markdown | `.md`, `.markdown` | Opens as source text, with the same themes and text sizing. |

Not supported: DRM-protected EPUBs, password-protected PDFs, and other ebook or document formats such as a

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

## Acknowledgements

Sisyphus was developed with the help of AI coding assistants, used for code review, bug fixing, tests, and feature implementation.
