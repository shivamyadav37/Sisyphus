import AppKit
import PDFKit
import CryptoKit
import ArchiveReader

struct ReaderError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

struct Chapter: Codable, Hashable {
    var title: String
    var path: String
}
struct Place: Codable, Equatable {
    var section = 0
    var offset = 0.0
    var character = 0
}
struct Mark: Identifiable, Codable {
    var id = UUID()
    var name: String
    var place: Place
}
struct Book: Identifiable, Codable {
    var id: UUID
    var title: String
    var author: String
    var format: String
    var chapters: [Chapter]
    var count: Int
    var place = Place()
    var marks: [Mark] = []
    var opened = Date()
    var fingerprint: String?
}

enum Epub {
    static func xml(_ url: URL) throws -> XMLDocument {
        try XMLDocument(contentsOf: url, options: [.nodeLoadExternalEntitiesNever])
    }
    static func nodes(_ node: XMLNode, _ query: String) -> [XMLNode] {
        (try? node.nodes(forXPath: query)) ?? []
    }
    static func attr(_ node: XMLNode, _ key: String) -> String {
        (node as? XMLElement)?.attribute(forName: key)?.stringValue ?? ""
    }
    static func resolve(_ href: String, from base: URL, root: URL) throws -> URL {
        guard !href.isEmpty, let url = URL(string: href, relativeTo: base)?.absoluteURL,
              url.isFileURL, url.standardizedFileURL.path.hasPrefix(root.standardizedFileURL.path + "/") else {
            throw ReaderError("The book contains an invalid local path.")
        }
        return url.standardizedFileURL
    }
    static func parse(root: URL, id: UUID, fallback: String) throws -> Book {
        let container = try xml(root.appendingPathComponent("META-INF/container.xml"))
        guard let node = nodes(container, "//*[local-name()='rootfile']").first else { throw ReaderError("Missing EPUB package.") }
        let opf = try resolve(attr(node, "full-path"), from: root.appendingPathComponent("_"), root: root)
        let package = try xml(opf)
        let items = nodes(package, "//*[local-name()='manifest']/*[local-name()='item']")
        let byID = Dictionary(items.map { (attr($0, "id"), $0) }, uniquingKeysWith: { a, _ in a })
        var labels: [String:String] = [:]
        let tocID = nodes(package, "//*[local-name()='spine']").first.map { attr($0, "toc") }
        let nav = items.first { attr($0, "properties").split(separator: " ").contains("nav") }
        if let toc = nav ?? tocID.flatMap({ byID[$0] }), let navURL = try? resolve(attr(toc, "href"), from: opf, root: root), let doc = try? xml(navURL) {
            let links = nav != nil ? nodes(doc, "//*[local-name()='nav']//*[local-name()='a']") : nodes(doc, "//*[local-name()='navPoint']")
            for link in links {
                let content = nodes(link, "./*[local-name()='content']").first
                let href = content.map { attr($0, "src") } ?? attr(link, "href")
                let title = (content == nil ? link.stringValue : nodes(link, "./*[local-name()='navLabel']").first?.stringValue)?.trimmingCharacters(in: .whitespacesAndNewlines)
                if let title, !title.isEmpty, let url = try? resolve(href, from: navURL, root: root), labels[url.path] == nil { labels[url.path] = title }
            }
        }
        var chapters: [Chapter] = []
        for ref in nodes(package, "//*[local-name()='spine']/*[local-name()='itemref']") {
            guard let item = byID[attr(ref, "idref")] else { throw ReaderError("Missing chapter in EPUB manifest.") }
            let file = try resolve(attr(item, "href"), from: opf, root: root)
            guard FileManager.default.fileExists(atPath: file.path) else { throw ReaderError("An EPUB chapter is missing.") }
            let path = String(file.path.dropFirst(root.standardizedFileURL.path.count + 1))
            chapters.append(Chapter(title: labels[file.path] ?? "Section \(chapters.count + 1)", path: path))
        }
        guard !chapters.isEmpty else { throw ReaderError("This EPUB has no readable chapters.") }
        return Book(id: id, title: nodes(package, "//*[local-name()='metadata']/*[local-name()='title']").first?.stringValue ?? fallback,
                    author: nodes(package, "//*[local-name()='creator']").first?.stringValue ?? "", format: "EPUB", chapters: chapters, count: chapters.count)
    }
}

private struct LibraryIndex: Codable {
    var books: [Book]
    var selected: UUID?
}

@MainActor final class Library: ObservableObject {
    @Published var books: [Book] = []
    @Published var selected: UUID?
    @Published var error: String?
    @Published var importing = false
    @Published var jump = UUID()
    @Published var fontSize = UserDefaults.standard.double(forKey: "readerSize").clampedFont {
        didSet { UserDefaults.standard.set(fontSize, forKey: "readerSize") }
    }
    let root: URL
    private var saveTask: Task<Void, Never>?
    private var canSave = true
    private var pending: [URL] = []
    var current: Book? { books.first { $0.id == selected } }
    init(root: URL? = nil) {
        self.root = root ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Sisyphus", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: self.root, withIntermediateDirectories: true)
            let index = self.root.appendingPathComponent("library.json")
            if FileManager.default.fileExists(atPath: index.path) {
                let data = try Data(contentsOf: index), decoder = JSONDecoder()
                if let previous = try? decoder.decode([Book].self, from: data) {
                    books = previous
                } else {
                    let saved = try decoder.decode(LibraryIndex.self, from: data)
                    books = saved.books
                    selected = saved.selected
                }
            }
        } catch { canSave = false; self.error = "Could not load the library. \(error.localizedDescription)" }
    }
    func folder(_ id: UUID) -> URL { root.appendingPathComponent(id.uuidString, isDirectory: true) }
    func save() {
        guard canSave else { return }
        do { try JSONEncoder().encode(LibraryIndex(books: books, selected: selected)).write(to: root.appendingPathComponent("library.json"), options: .atomic) }
        catch { self.error = error.localizedDescription }
    }
    func open(_ book: Book) {
        guard let i = books.firstIndex(where: { $0.id == book.id }) else { return }
        books[i].opened = Date()
        selected = book.id
        save()
    }
    func record(_ place: Place, book id: UUID) {
        guard let i = books.firstIndex(where: { $0.id == id }), books[i].place != place else { return }
        books[i].place = place
        saveTask?.cancel()
        saveTask = Task { try? await Task.sleep(nanoseconds: 250_000_000); if !Task.isCancelled { save() } }
    }
    func go(_ place: Place) {
        guard let selected else { return }
        record(place, book: selected)
        jump = UUID()
    }
    func bookmark() {
        guard let i = books.firstIndex(where: { $0.id == selected }) else { return }
        let b = books[i], name = b.format == "PDF" ? "Page \(b.place.section + 1)" : b.chapters[b.place.section].title
        books[i].marks.append(Mark(name: "\(name) · \(b.marks.count + 1)", place: b.place))
        save()
    }
    func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = ["pdf", "epub", "txt", "md", "markdown"].compactMap { UTType(filenameExtension: $0) }
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK { ingest(panel.urls) }
    }
    func ingest(_ urls: [URL]) {
        guard canSave else { return }
        pending += urls
        guard !importing else { return }
        importing = true
        Task {
            while !pending.isEmpty {
                let url = pending.removeFirst(), root = root
                do {
                    let fingerprint = try await Task.detached { try Self.fingerprint(url) }.value
                    if let existing = books.first(where: { $0.fingerprint == fingerprint }) {
                        open(existing)
                        continue
                    }
                    var book = try await Task.detached { try Self.read(url, into: root) }.value
                    book.fingerprint = fingerprint
                    books.append(book)
                    open(book)
                } catch { self.error = "\(url.lastPathComponent) — \(error.localizedDescription)" }
            }
            importing = false
        }
    }
    nonisolated static func fingerprint(_ source: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: source)
        defer { try? handle.close() }
        var digest = SHA256()
        while let chunk = try handle.read(upToCount: 1024 * 1024), !chunk.isEmpty { digest.update(data: chunk) }
        return Data(digest.finalize()).base64EncodedString()
    }
    nonisolated static func read(_ source: URL, into root: URL) throws -> Book {
        let fm = FileManager.default, id = UUID(), ext = source.pathExtension.lowercased()
        let dir = root.appendingPathComponent(id.uuidString, isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: false)
        do {
            let title = source.deletingPathExtension().lastPathComponent
            switch ext {
            case "epub":
                guard extract_epub(source.path, dir.path) == 0 else { throw ReaderError("Could not unpack this EPUB.") }
                return try Epub.parse(root: dir, id: id, fallback: title)
            case "pdf":
                let file = dir.appendingPathComponent("book.pdf")
                try fm.copyItem(at: source, to: file)
                guard let pdf = PDFDocument(url: file), !pdf.isLocked, pdf.pageCount > 0 else { throw ReaderError("The PDF is locked or unreadable.") }
                return Book(id: id, title: pdf.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String ?? title,
                            author: pdf.documentAttributes?[PDFDocumentAttribute.authorAttribute] as? String ?? "", format: "PDF", chapters: [], count: pdf.pageCount)
            case "txt", "md", "markdown":
                let str = try String(contentsOf: source, encoding: .utf8)
                let escaped = str.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
                let html = "<!doctype html><html><head><meta charset='utf-8'></head><body><article style='white-space:pre-wrap'>\(escaped)</article></body></html>"
                try html.write(to: dir.appendingPathComponent("text.html"), atomically: true, encoding: .utf8)
                return Book(id: id, title: title, author: "", format: ext == "txt" ? "TXT" : "MD", chapters: [Chapter(title: title, path: "text.html")], count: 1)
            default: throw ReaderError("Choose a PDF, EPUB, or UTF-8 text file.")
            }
        } catch { try? fm.removeItem(at: dir); throw error }
    }
}
import UniformTypeIdentifiers
private extension Double {
    var clampedFont: Double { self >= 14 && self <= 32 ? self : 20 }
}
