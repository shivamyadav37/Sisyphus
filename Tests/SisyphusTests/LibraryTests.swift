import Testing
import PDFKit
@testable import Sisyphus

final class LibraryTests {
    let root: URL
    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }
    deinit { try? FileManager.default.removeItem(at: root) }
    func write(_ name: String, _ body: String) throws {
        let url = root.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try body.write(to: url, atomically: true, encoding: .utf8)
    }
    func epub() throws -> URL {
        try write("source/META-INF/container.xml", "<container><rootfiles><rootfile full-path='OPS/book.opf'/></rootfiles></container>")
        try write("source/OPS/book.opf", "<package><metadata><title>Test Book</title><creator>Author</creator></metadata><manifest><item id='a' href='chapter%201.xhtml'/><item id='n' properties='nav' href='nav.xhtml'/></manifest><spine><itemref idref='a'/></spine></package>")
        try write("source/OPS/chapter 1.xhtml", "<html xmlns='http://www.w3.org/1999/xhtml'><body><p>Chapter text</p></body></html>")
        try write("source/OPS/nav.xhtml", "<html><body><nav><a href='chapter%201.xhtml#start'>Opening</a></nav></body></html>")
        let archive = root.appendingPathComponent("test.epub"), zip = Process()
        zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        zip.currentDirectoryURL = root.appendingPathComponent("source")
        zip.arguments = ["-qr", archive.path, "."]
        try zip.run(); zip.waitUntilExit()
        #expect(zip.terminationStatus == 0)
        return archive
    }
    @Test @MainActor func testEPUBImportAndResume() throws {
        let book = try Library.read(epub(), into: root)
        #expect(book.title == "Test Book")
        #expect(book.chapters == [Chapter(title: "Opening", path: "OPS/chapter 1.xhtml")])
        let lib = Library(root: root)
        lib.books = [book]
        lib.open(book)
        let saved = Place(section: 0, offset: 0.4, character: 123)
        lib.go(saved); lib.bookmark(); lib.save()
        let reopened = try #require(Library(root: root).current)
        #expect(reopened.place == saved)
        #expect(reopened.marks.first?.place == saved)
    }
    @Test func testPDFImportCopiesOriginal() throws {
        let file = root.appendingPathComponent("sample.pdf"), pdf = PDFDocument()
        pdf.insert(PDFPage(), at: 0)
        let written = pdf.write(to: file)
        #expect(written)
        let book = try Library.read(file, into: root)
        try FileManager.default.removeItem(at: file)
        #expect(book.count == 1)
        #expect(PDFDocument(url: root.appendingPathComponent(book.id.uuidString + "/book.pdf"))?.pageCount == 1)
    }
    @Test @MainActor func reopeningSourceKeepsTheSameLibraryEntry() async throws {
        try write("notes.txt", "A paragraph with <markup>.")
        let library = Library(root: root), file = root.appendingPathComponent("notes.txt")
        library.ingest([file, file])
        while library.importing { try await Task.sleep(nanoseconds: 10_000_000) }
        #expect(library.error == nil)
        #expect(library.books.count == 1)
        let book = try #require(library.current)
        let html = try String(contentsOf: library.folder(book.id).appendingPathComponent("text.html"))
        #expect(html.contains("&lt;markup&gt;"))
    }
    @Test @MainActor func corruptIndexIsBackedUpAndSavingStillWorks() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let index = dir.appendingPathComponent("library.json")
        try Data("not json".utf8).write(to: index)
        let library = Library(root: dir)
        #expect(library.error != nil)
        #expect(library.books.isEmpty)
        #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent("library.json.corrupt").path))
        library.books = [Book(id: UUID(), title: "Recovered", author: "", format: "PDF", chapters: [], count: 1)]
        library.save()
        #expect(Library(root: dir).books.map(\.title) == ["Recovered"])
    }
    @Test @MainActor func stalePlaceIsClampedOnLoadAndBookmark() throws {
        let book = Book(id: UUID(), title: "Old", author: "", format: "PDF", chapters: [], count: 3,
                        place: Place(section: 99, offset: 2, character: -5),
                        marks: [Mark(name: "Stale", place: Place(section: 99, offset: 0, character: 0))])
        let dir = root.appendingPathComponent("stale", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try JSONEncoder().encode([book]).write(to: dir.appendingPathComponent("library.json"))
        let library = Library(root: dir)
        let loaded = try #require(library.books.first)
        #expect(loaded.place == Place(section: 2, offset: 1, character: 0))
        #expect(loaded.marks.first?.place.section == 2)
        library.books = [loaded]
        library.selected = loaded.id
        library.books[0].place = Place(section: 50)
        library.bookmark()
        #expect(library.books[0].marks.last?.place.section == 2)
        library.removeBookmark(try #require(library.books[0].marks.first?.id))
        #expect(library.books[0].marks.count == 1)
    }
    @Test @MainActor func removingBookDeletesStoredFiles() async throws {
        try write("remove-me.txt", "hello")
        let library = Library(root: root.appendingPathComponent("remove", isDirectory: true))
        library.ingest([root.appendingPathComponent("remove-me.txt")])
        while library.importing { try await Task.sleep(nanoseconds: 10_000_000) }
        let book = try #require(library.current)
        #expect(FileManager.default.fileExists(atPath: library.folder(book.id).path))
        library.remove(book.id)
        #expect(library.books.isEmpty)
        #expect(library.selected == nil)
        #expect(!FileManager.default.fileExists(atPath: library.folder(book.id).path))
    }
    @Test func epub3PrefersTOCNavOverLandmarks() throws {
        let folder = "toc3", source = root.appendingPathComponent(folder, isDirectory: true)
        try write("\(folder)/META-INF/container.xml", "<container><rootfiles><rootfile full-path='OPS/book.opf'/></rootfiles></container>")
        try write("\(folder)/OPS/book.opf", "<package><metadata><title>Nav Book</title></metadata><manifest><item id='a' href='chapter.xhtml'/><item id='n' properties='nav' href='nav.xhtml'/></manifest><spine><itemref idref='a'/></spine></package>")
        try write("\(folder)/OPS/chapter.xhtml", "<html xmlns='http://www.w3.org/1999/xhtml'><body><p>Body</p></body></html>")
        try write("\(folder)/OPS/nav.xhtml", "<html xmlns='http://www.w3.org/1999/xhtml' xmlns:epub='http://www.idpf.org/2007/ops'><body><nav epub:type='landmarks'><ol><li><a href='chapter.xhtml'>Landmark</a></li></ol></nav><nav epub:type='toc'><ol><li><a href='chapter.xhtml'>Real Chapter</a></li></ol></nav></body></html>")
        let archive = root.appendingPathComponent("\(folder).epub"), zip = Process()
        zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        zip.currentDirectoryURL = source
        zip.arguments = ["-qr", archive.path, "."]
        try zip.run(); zip.waitUntilExit()
        #expect(zip.terminationStatus == 0)
        let book = try Library.read(archive, into: root)
        #expect(book.chapters.first?.title == "Real Chapter")
    }
    func makeCoverEpub(_ folder: String, metadata: String, coverItem: String) throws -> Book {
        let source = root.appendingPathComponent(folder, isDirectory: true)
        try write("\(folder)/META-INF/container.xml", "<container><rootfiles><rootfile full-path='OPS/book.opf'/></rootfiles></container>")
        try write("\(folder)/OPS/book.opf", "<package><metadata><title>Cover Book</title>\(metadata)</metadata><manifest><item id='a' href='chapter.xhtml'/>\(coverItem)</manifest><spine><itemref idref='a'/></spine></package>")
        try write("\(folder)/OPS/chapter.xhtml", "<html xmlns='http://www.w3.org/1999/xhtml'><body><p>Body</p></body></html>")
        let png = try #require(Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="))
        let cover = source.appendingPathComponent("OPS/images/cover.png")
        try FileManager.default.createDirectory(at: cover.deletingLastPathComponent(), withIntermediateDirectories: true)
        try png.write(to: cover)
        let archive = root.appendingPathComponent("\(folder).epub"), zip = Process()
        zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        zip.currentDirectoryURL = source
        zip.arguments = ["-qr", archive.path, "."]
        try zip.run(); zip.waitUntilExit()
        #expect(zip.terminationStatus == 0)
        return try Library.read(archive, into: root)
    }
    @Test func epub3CoverImageIsDetected() throws {
        let book = try makeCoverEpub("cover3", metadata: "", coverItem: "<item id='c' properties='cover-image' media-type='image/png' href='images/cover.png'/>")
        #expect(book.cover == "OPS/images/cover.png")
    }
    @Test func epub2MetaCoverIsDetected() throws {
        let book = try makeCoverEpub("cover2", metadata: "<meta name='cover' content='c'/>", coverItem: "<item id='c' media-type='image/png' href='images/cover.png'/>")
        #expect(book.cover == "OPS/images/cover.png")
    }
    @Test @MainActor func existingEpubGetsItsCoverBackfilled() throws {
        var legacy = try makeCoverEpub("backfill", metadata: "", coverItem: "<item id='c' properties='cover-image' media-type='image/png' href='images/cover.png'/>")
        legacy.cover = nil
        try JSONEncoder().encode([legacy]).write(to: root.appendingPathComponent("library.json"))
        let library = Library(root: root)
        #expect(library.books.first?.cover == "OPS/images/cover.png")
    }
    @Test @MainActor func coverPageGetsLabeledCoverOnImportAndBackfill() throws {
        let folder = "coverlabel", source = root.appendingPathComponent(folder, isDirectory: true)
        try write("\(folder)/META-INF/container.xml", "<container><rootfiles><rootfile full-path='OEBPS/content.opf'/></rootfiles></container>")
        try write("\(folder)/OEBPS/content.opf", "<package><metadata><title>Alice</title></metadata><manifest><item id='coverpage' href='wrap0000.xhtml'/><item id='c1' href='ch1.xhtml'/></manifest><spine><itemref idref='coverpage'/><itemref idref='c1'/></spine></package>")
        try write("\(folder)/OEBPS/wrap0000.xhtml", "<html><head><title>\"Cover\"</title></head><body class='x-ebookmaker-coverpage'></body></html>")
        try write("\(folder)/OEBPS/ch1.xhtml", "<html><body><p>Hello</p></body></html>")
        let archive = root.appendingPathComponent("\(folder).epub"), zip = Process()
        zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        zip.currentDirectoryURL = source
        zip.arguments = ["-qr", archive.path, "."]
        try zip.run(); zip.waitUntilExit()
        #expect(zip.terminationStatus == 0)
        var book = try Library.read(archive, into: root)
        #expect(book.chapters.first?.title == "Cover")

        book.chapters[0].title = "Section 1"
        try JSONEncoder().encode([book]).write(to: root.appendingPathComponent("library.json"))
        let reloaded = Library(root: root)
        #expect(reloaded.books.first?.chapters.first?.title == "Cover")
    }
    @Test func testBadImportLeavesNoBookDirectory() throws {
        try write("broken.epub", "broken")
        #expect(throws: (any Error).self) { try Library.read(root.appendingPathComponent("broken.epub"), into: root) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.path) == ["broken.epub"])
        #expect(throws: (any Error).self) { try Epub.resolve("../../outside", from: root.appendingPathComponent("book.opf"), root: root) }
    }
}
