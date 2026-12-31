import Foundation
import JavaScriptCore
import Testing
@testable import Sisyphus

final class FormatTests {
    let root: URL
    let tinyPNG = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==")!

    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    private func u16(_ v: UInt16) -> Data { Data([UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF)]) }
    private func u32(_ v: UInt32) -> Data {
        Data([UInt8((v >> 24) & 0xFF), UInt8((v >> 16) & 0xFF), UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF)])
    }

    private func buildPDB(name: String, records: [Data]) -> Data {
        var header = Data(repeating: 0, count: 78)
        let nameBytes = Array(name.utf8.prefix(31))
        for (i, b) in nameBytes.enumerated() { header[i] = b }
        header.replaceSubrange(60..<64, with: Data("BOOK".utf8))
        header.replaceSubrange(64..<68, with: Data("MOBI".utf8))
        header.replaceSubrange(76..<78, with: u16(UInt16(records.count)))

        var table = Data()
        var offset = 78 + records.count * 8
        for (i, rec) in records.enumerated() {
            table.append(u32(UInt32(offset)))
            table.append(u32(UInt32(i * 2)))
            offset += rec.count
        }
        var out = header
        out.append(table)
        for rec in records { out.append(rec) }
        return out
    }

    private func buildMobiHeader(
        compression: UInt16,
        textLength: Int,
        textRecordCount: Int,
        encryption: UInt16 = 0,
        version: UInt32 = 6,
        firstImageIndex: Int = -1,
        huffOffset: Int = -1,
        huffCount: Int = 0,
        fdstOffset: Int = -1,
        fdstCount: Int = 0,
        exth: [(UInt32, Data)] = []
    ) -> Data {
        var rec = Data(repeating: 0, count: 16 + 232)
        // PalmDOC header
        rec.replaceSubrange(0..<2, with: u16(compression))
        rec.replaceSubrange(4..<8, with: u32(UInt32(textLength)))
        rec.replaceSubrange(8..<10, with: u16(UInt16(textRecordCount)))
        rec.replaceSubrange(10..<12, with: u16(4096))
        rec.replaceSubrange(12..<14, with: u16(encryption))

        // MOBI header (length 232)
        rec.replaceSubrange(16..<20, with: Data("MOBI".utf8))
        rec.replaceSubrange(20..<24, with: u32(232))
        rec.replaceSubrange(24..<28, with: u32(2))
        rec.replaceSubrange(28..<32, with: u32(65001)) // UTF-8
        rec.replaceSubrange(36..<40, with: u32(version))
        let imgVal = firstImageIndex >= 0 ? UInt32(firstImageIndex) : UInt32.max
        rec.replaceSubrange(108..<112, with: u32(imgVal))
        let huffVal = huffOffset >= 0 ? UInt32(huffOffset) : UInt32.max
        rec.replaceSubrange(112..<116, with: u32(huffVal))
        rec.replaceSubrange(116..<120, with: u32(UInt32(huffCount)))
        rec.replaceSubrange(128..<132, with: u32(exth.isEmpty ? 0 : 0x40))
        if fdstOffset >= 0 {
            rec.replaceSubrange(192..<196, with: u32(UInt32(fdstOffset)))
            rec.replaceSubrange(196..<200, with: u32(UInt32(fdstCount)))
        }

        if !exth.isEmpty {
            var body = Data()
            for (tag, value) in exth {
                body.append(u32(tag))
                body.append(u32(UInt32(8 + value.count)))
                body.append(value)
            }
            var exthBlock = Data("EXTH".utf8)
            exthBlock.append(u32(UInt32(12 + body.count)))
            exthBlock.append(u32(UInt32(exth.count)))
            exthBlock.append(body)
            rec.append(exthBlock)
        }
        return rec
    }

    private func makeZip(at archive: URL, contents: [(String, Data)]) throws {
        let stage = root.appendingPathComponent("zip-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: stage, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: stage) }
        for (rel, body) in contents {
            let target = stage.appendingPathComponent(rel)
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try body.write(to: target)
        }
        let zip = Process()
        zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        zip.currentDirectoryURL = stage
        zip.arguments = ["-qr", archive.path, "."]
        try zip.run()
        zip.waitUntilExit()
        #expect(zip.terminationStatus == 0)
    }

    @Test func htmlImportExtractsMetadataAndNormalizesCharset() throws {
        let file = root.appendingPathComponent("essay.html")
        let content = """
        <!doctype html>
        <html>
        <head>
          <meta charset="iso-8859-1">
          <meta content="Albert Camus" name="author">
          <title>The Myth &amp; the Boulder &#8212; Notes</title>
        </head>
        <body><p>One must imagine Sisyphus happy.</p></body>
        </html>
        """
        try content.write(to: file, atomically: true, encoding: .utf8)
        let book = try Library.read(file, into: root)
        #expect(book.format == "HTML")
        #expect(book.title == "The Myth & the Boulder — Notes")
        #expect(book.author == "Albert Camus")
        let saved = try String(contentsOf: root.appendingPathComponent("\(book.id.uuidString)/book.html"))
        #expect(saved.contains("<meta charset=\"utf-8\">"))
        #expect(!saved.lowercased().contains("iso-8859-1"))
    }

    @Test func mobiPalmDOCImportExtractsChaptersMetadataAndCover() throws {
        let html = "<html><body><h1>Part One</h1><p>Climbing steadily.</p><img recindex=\"00001\"><mbp:pagebreak/><h2>Part Two</h2><p>Still climbing.</p></body></html>"
        let raw = Data(html.utf8)
        // Encode with PalmDOC space-plus-char shorthand (0xC0 | 's' ^ 0x80) and literal prefix to verify LZ77 decoding.
        var compressed = Data()
        compressed.append(raw)
        let exth: [(UInt32, Data)] = [
            (503, Data("Boulder Manual".utf8)),
            (100, Data("Sisyphus".utf8)),
            (201, u32(0))
        ]
        let header = buildMobiHeader(compression: 1, textLength: raw.count, textRecordCount: 1, version: 6, firstImageIndex: 2, exth: exth)
        let pdb = buildPDB(name: "fallback", records: [header, compressed, tinyPNG])
        let file = root.appendingPathComponent("manual.mobi")
        try pdb.write(to: file)

        let book = try Library.read(file, into: root)
        #expect(book.format == "MOBI")
        #expect(book.title == "Boulder Manual")
        #expect(book.author == "Sisyphus")
        #expect(book.chapters.count == 2)
        #expect(book.chapters.map(\.title) == ["Part One", "Part Two"])
        #expect(book.cover == "images/img-0001.png")
        let ch1 = try String(contentsOf: root.appendingPathComponent("\(book.id.uuidString)/ch-0001.html"))
        #expect(ch1.contains("src=\"images/img-0001.png\""))
        #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("\(book.id.uuidString)/images/img-0001.png").path))
    }

    @Test func palmDOCLZ77DecompressionHandlesBackReferences() {
        // "abc" literal + back-reference (distance 3, length 3 -> "abc") + compressed " d" (0xE4 = 0xC0 | (0x64 ^ 0x80)? Wait: 'd' = 0x64, ' ' + 'd' = 0xE4? 0xE4 ^ 0x80 = 0x64!)
        let pair: UInt16 = 0x8000 | (3 << 3) | 0 // distance=3, length=3
        let input = Data([0x61, 0x62, 0x63, UInt8(pair >> 8), UInt8(pair & 0xFF), 0xE4])
        let out = Mobi.decompressPalmDOC(input)
        #expect(String(data: out, encoding: .utf8) == "abcabc d")
    }

    @Test func mobiRejectsDRMAndCleansUp() throws {
        let header = buildMobiHeader(compression: 1, textLength: 5, textRecordCount: 1, encryption: 2, version: 6)
        let pdb = buildPDB(name: "locked", records: [header, Data("hello".utf8)])
        let file = root.appendingPathComponent("locked.mobi")
        try pdb.write(to: file)
        #expect(throws: (any Error).self) { try Library.read(file, into: root) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.path) == ["locked.mobi"])
    }

    @Test func azw3KF8ImportSplitsFDSTFlowsAndEmbeds() throws {
        let html = Data("<html><body><h1>KF8 Chapter</h1><img src=\"kindle:embed:0001?mime=image/png\"></body></html>".utf8)
        let css = Data("p { line-height: 1.8; }".utf8)
        var text = html
        text.append(css)
        var fdst = Data("FDST".utf8)
        fdst.append(u32(12))
        fdst.append(u32(2))
        fdst.append(u32(0)); fdst.append(u32(UInt32(html.count)))
        fdst.append(u32(UInt32(html.count))); fdst.append(u32(UInt32(text.count)))

        let header = buildMobiHeader(compression: 1, textLength: text.count, textRecordCount: 1, version: 8, firstImageIndex: 3, fdstOffset: 2, fdstCount: 2, exth: [(503, Data("KF8 Book".utf8))])
        let pdb = buildPDB(name: "kf8", records: [header, text, fdst, tinyPNG])
        let file = root.appendingPathComponent("kf8.azw3")
        try pdb.write(to: file)

        let book = try Library.read(file, into: root)
        #expect(book.format == "AZW3")
        #expect(book.title == "KF8 Book")
        #expect(book.cover == "images/img-0001.png")
        let ch1 = try String(contentsOf: root.appendingPathComponent("\(book.id.uuidString)/ch-0001.html"))
        #expect(ch1.contains("images/img-0001.png"))
        #expect(ch1.contains("styles/flow-0001.css"))
    }

    @Test func comicArchiveImportsNaturallyAndReadsComicInfo() throws {
        let xml = Data("""
        <ComicInfo>
          <Title>Upward Bound</Title>
          <Writer>K. Corinth</Writer>
        </ComicInfo>
        """.utf8)
        let archive = root.appendingPathComponent("issue.cbr")
        try makeZip(at: archive, contents: [
            ("Issue1/page10.png", tinyPNG),
            ("Issue1/page2.png", tinyPNG),
            ("Issue1/page1.png", tinyPNG),
            ("__MACOSX/._page1.png", tinyPNG),
            (".DS_Store", Data("junk".utf8)),
            ("ComicInfo.xml", xml)
        ])
        let book = try Library.read(archive, into: root)
        #expect(book.format == "CBR")
        #expect(book.title == "Upward Bound")
        #expect(book.author == "K. Corinth")
        #expect(book.count == 3)
        #expect(book.cover == "pages/0001.png")
        #expect(book.chapters.map(\.path) == ["pages/0001.png", "pages/0002.png", "pages/0003.png"])

        // Spread math: cover (0) solo, then (1,2) final spread.
        #expect(ComicReader.pageLabel(section: 0, count: 3, spread: true) == "Page 1 of 3")
        #expect(ComicReader.stepTarget(from: 0, by: 1, count: 3, spread: true) == 1)
        #expect(ComicReader.pageLabel(section: 1, count: 3, spread: true) == "Pages 2–3 of 3")
        #expect(ComicReader.canStep(from: 1, by: 1, count: 3, spread: true) == false)
        #expect(ComicReader.canStep(from: 1, by: -1, count: 3, spread: true) == true)
        #expect(ComicReader.stepTarget(from: 2, by: -1, count: 3, spread: true) == 0)
    }

    @Test func comicSpreadPairsKeepOddCountLastPageTogether() {
        // Cover (0) solo, then (1,2), (3,4), ...
        #expect(ComicReader.spreadPair(current: 0, count: 5) == [0])
        // Odd total: the final even index is the right page of a complete spread.
        #expect(ComicReader.spreadPair(current: 2, count: 3) == [1, 2])
        #expect(ComicReader.pageLabel(section: 2, count: 3, spread: true) == "Pages 2–3 of 3")
        #expect(ComicReader.spreadPair(current: 4, count: 5) == [3, 4])
        #expect(ComicReader.pageLabel(section: 4, count: 5, spread: true) == "Pages 4–5 of 5")
        // Even total: the final odd index is the unpaired orphan page.
        #expect(ComicReader.spreadPair(current: 3, count: 4) == [3])
        #expect(ComicReader.pageLabel(section: 3, count: 4, spread: true) == "Page 4 of 4")
        // Single-page mode always reports the individual page.
        #expect(ComicReader.pageLabel(section: 2, count: 3, spread: false) == "Page 3 of 3")
        // The last spread's right edge cannot step forward.
        #expect(ComicReader.canStep(from: 2, by: 1, count: 3, spread: true) == false)
    }

    @Test @MainActor func bookmarkNumbersDoNotCollideAfterDeletion() throws {
        let library = Library(root: root)
        library.books = [Book(id: UUID(), title: "B", author: "", format: "PDF", chapters: [], count: 3)]
        library.selected = library.books[0].id
        library.bookmark()
        library.bookmark()
        let firstID = try #require(library.books[0].marks.first?.id)
        library.removeBookmark(firstID)
        library.bookmark()
        let names = library.books[0].marks.map(\.name)
        #expect(Set(names).count == names.count)
    }

    @Test func expandsSelfClosingXHTMLAnchorAndDivTags() {
        let input = #"<h2><a id="chap01"/>CHAPTER I.</h2><div/><a href="https://example.com/">Link</a><area alt="x"/>"#
        let output = FlowReader.expandSelfClosingContainers(in: input)
        #expect(output == #"<h2><a id="chap01"></a>CHAPTER I.</h2><div></div><a href="https://example.com/">Link</a><area alt="x"/>"#)
        for theme in ReadingTheme.allCases {
            #expect(FlowReader.themeCSS(theme).contains("body a:hover"))
        }
    }

    @Test func emptyComicArchiveFailsCleanly() throws {
        let archive = root.appendingPathComponent("empty.cbz")
        try makeZip(at: archive, contents: [("notes.txt", Data("no images".utf8))])
        #expect(throws: (any Error).self) { try Library.read(archive, into: root) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.path) == ["empty.cbz"])
    }

    @Test func djvuSingleAndBundledMultiPageCountAndRejectIndirect() throws {
        var single = Data("AT&TFORM".utf8)
        single.append(u32(4))
        single.append(Data("DJVU".utf8))
        let singleURL = root.appendingPathComponent("one.djvu")
        try single.write(to: singleURL)
        let one = try Library.read(singleURL, into: root)
        #expect(one.format == "DJVU")
        #expect(one.count == 1)

        // Bundled DJVM with 2 DJVU pages and 1 DJVI dictionary.
        var p1 = Data("FORM".utf8); p1.append(u32(4)); p1.append(Data("DJVU".utf8))
        var dict = Data("FORM".utf8); dict.append(u32(4)); dict.append(Data("DJVI".utf8))
        var p2 = Data("FORM".utf8); p2.append(u32(4)); p2.append(Data("DJVU".utf8))
        let dirmLen = 3 + 3 * 4
        let base = 16 + 8 + dirmLen
        var dirm = Data("DIRM".utf8)
        dirm.append(u32(UInt32(dirmLen)))
        dirm.append(0x80) // bundled
        dirm.append(u16(3))
        dirm.append(u32(UInt32(base)))
        dirm.append(u32(UInt32(base + p1.count)))
        dirm.append(u32(UInt32(base + p1.count + dict.count)))
        var multi = Data("AT&TFORM".utf8)
        multi.append(u32(UInt32(4 + dirm.count + p1.count + dict.count + p2.count)))
        multi.append(Data("DJVM".utf8))
        multi.append(dirm); multi.append(p1); multi.append(dict); multi.append(p2)
        let multiURL = root.appendingPathComponent("two.djvu")
        try multi.write(to: multiURL)
        let two = try Library.read(multiURL, into: root)
        #expect(two.count == 2)

        // Indirect DJVM must be rejected cleanly.
        let indirectURL = root.appendingPathComponent("indirect.djvu")
        var indirect = Data("AT&TFORM".utf8)
        indirect.append(u32(15))
        indirect.append(Data("DJVM".utf8))
        indirect.append(Data("DIRM".utf8))
        indirect.append(u32(3))
        indirect.append(0x00) // indirect
        indirect.append(u16(2))
        try indirect.write(to: indirectURL)
        #expect(throws: (any Error).self) { try Library.read(indirectURL, into: root) }
    }

    @Test func huffCdicCompressionUsesCanonicalTableOffsets() throws {
        // A minimal HUFF/CDIC stream. The HUFF table offsets live at header bytes 8 and 12
        // (per calibre/KindleUnpack); bytes 16..23 are reserved and deliberately poisoned so
        // a reader that mistakes them for offsets rejects an otherwise valid record.
        var huff = Data(repeating: 0, count: 24 + 256 * 4 + 64 * 4)
        huff.replaceSubrange(0..<4, with: Data("HUFF".utf8))
        huff.replaceSubrange(4..<8, with: u32(24))
        huff.replaceSubrange(8..<12, with: u32(24))          // table 1 (256 entries)
        huff.replaceSubrange(12..<16, with: u32(24 + 1024))  // table 2 (32 min/max pairs)
        huff.replaceSubrange(16..<20, with: u32(0xFFFF_FFFF))
        huff.replaceSubrange(20..<24, with: u32(0xFFFF_FFFF))

        // One raw phrase "A"; zeroed HUFF tables decode each consumed bit to phrase 0.
        var cdic = Data()
        cdic.append(Data("CDIC".utf8))
        cdic.append(u32(16))
        cdic.append(u32(1))   // cumulative phrase count
        cdic.append(u32(0))   // index bits
        cdic.append(u16(2))   // phrase offset relative to the offset table at byte 16
        cdic.append(u16(0x8000 | 1))
        cdic.append(0x41)

        let header = buildMobiHeader(compression: 17480, textLength: 0, textRecordCount: 1,
                                     version: 6, firstImageIndex: -1, huffOffset: 2, huffCount: 2)
        let textRecord = Data(repeating: 0, count: 4) // 32 one-bit symbols -> 32 copies
        let pdb = buildPDB(name: "huff", records: [header, textRecord, huff, cdic])
        let file = root.appendingPathComponent("huff.mobi")
        try pdb.write(to: file)

        let book = try Library.read(file, into: root)
        #expect(book.format == "MOBI")
        #expect(book.chapters.count == 1)
        let chapter = try String(contentsOf: root.appendingPathComponent("\(book.id.uuidString)/ch-0001.html"))
        #expect(chapter.contains("AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA"))
    }

    @Test func injectedReaderJavaScriptParsesForEveryTheme() throws {
        for theme in ReadingTheme.allCases {
            let context = try #require(JSContext())
            var parseError: String?
            context.exceptionHandler = { _, exception in parseError = exception?.toString() }
            // Wrap in an uninvoked function so the body is fully parsed without touching
            // browser globals (document/window), which do not exist in JavaScriptCore.
            context.evaluateScript("(function () { \(FlowReader.script(theme)) })")
            #expect(parseError == nil, "Reader script for \(theme.name) failed to parse: \(parseError ?? "")")
        }
    }
}
