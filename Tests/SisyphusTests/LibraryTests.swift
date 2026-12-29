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
    @Test func testBadImportLeavesNoBookDirectory() throws {
        try write("broken.epub", "broken")
        #expect(throws: (any Error).self) { try Library.read(root.appendingPathComponent("broken.epub"), into: root) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.path) == ["broken.epub"])
        #expect(throws: (any Error).self) { try Epub.resolve("../../outside", from: root.appendingPathComponent("book.opf"), root: root) }
    }
}
