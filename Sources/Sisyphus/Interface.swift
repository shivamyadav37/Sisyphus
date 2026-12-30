import SwiftUI

private typealias ViewState<Value> = SwiftUI.State<Value>

private let appLogo: NSImage? = {
    guard let image = Bundle.main.image(forResource: "logo") else { return nil }
    image.isTemplate = true
    return image
}()

struct RootView: View {
    @ObservedObject var library: Library
    @AppStorage("readingTheme") private var theme = ReadingTheme.parchment
    @ViewState private var filter = "All books"
    @ViewState private var query = ""
    @ViewState private var hovering = false
    var body: some View {
        Group {
            if let book = library.current {
                Reader(book: book, library: library, theme: $theme).id(book.id)
            } else {
                HStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 9) {
                            if let appLogo {
                                Image(nsImage: appLogo).renderingMode(.template).resizable().scaledToFit().frame(width: 30, height: 30).accessibilityHidden(true)
                            } else {
                                Image(systemName: "mountain.2.fill")
                            }
                            Text("Sisyphus").font(.system(size: 23, weight: .medium, design: .serif))
                        }.foregroundStyle(theme.accent)
                            .padding(.bottom, 35)
                        Text("LIBRARY").font(.caption2.weight(.semibold)).tracking(1.6).foregroundStyle(.secondary).padding(.bottom, 6)
                        ForEach(["All books","PDF","EPUB","Text"], id: \.self) { item in
                            Button { filter = item } label: {
                                HStack {
                                    Image(systemName: item == "All books" ? "books.vertical" : item == "EPUB" ? "book" : "doc.text").frame(width: 20)
                                    Text(item); Spacer()
                                    Text("\(library.books.filter { matches($0,item) }.count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                }.padding(9).background(filter == item ? theme.accent.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 6))
                            }.buttonStyle(.plain)
                        }
                        Spacer()
                        ThemeButton(theme: $theme).buttonStyle(.plain).padding(.bottom, 10)
                        Button { library.choose() } label: { Label("Import books", systemImage: "plus").frame(maxWidth: .infinity).padding(.vertical, 8) }
                            .buttonStyle(.borderedProminent).tint(Color(red: 0.17, green: 0.29, blue: 0.23)).keyboardShortcut("o")
                    }.padding(20).frame(width: 203).background(theme.rail)
                    Divider()
                    VStack(alignment: .leading, spacing: 20) {
                        HStack {
                            Text(filter == "All books" ? "My library" : filter).font(.system(size: 38, design: .serif))
                            Spacer()
                            HStack { Image(systemName: "magnifyingglass"); TextField("Search library", text: $query).textFieldStyle(.plain) }
                                .padding(8).frame(width: 180).background(theme.ink.opacity(0.07), in: RoundedRectangle(cornerRadius: 6))
                        }
                        Divider()
                        let shelf = library.books.filter { matches($0,filter) && (query.isEmpty || ($0.title + " " + $0.author).localizedCaseInsensitiveContains(query)) }.sorted { $0.opened > $1.opened }
                        if shelf.isEmpty {
                            VStack(spacing: 14) {
                                Spacer()
                                Image(systemName: "book.pages").font(.system(size: 47, weight: .thin)).foregroundStyle(theme.accent)
                                Text(library.books.isEmpty ? "Open your first book" : "No matching books").font(.system(size: 29, design: .serif))
                                if library.books.isEmpty {
                                    Text("Drop a PDF, EPUB, or text file here to start reading.").foregroundStyle(.secondary)
                                    Button("Choose files…") { library.choose() }.controlSize(.large)
                                }
                                Spacer()
                            }.frame(maxWidth: .infinity)
                        } else {
                            ScrollView {
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 155, maximum: 210), spacing: 24)], alignment: .leading, spacing: 24) {
                                    ForEach(shelf) { book in
                                        Button { library.open(book) } label: {
                                            VStack(alignment: .leading, spacing: 7) {
                                                if let image = cover(for: book) {
                                                    Image(nsImage: image)
                                                        .resizable()
                                                        .aspectRatio(contentMode: .fill)
                                                        .frame(maxWidth: .infinity)
                                                        .frame(height: 200)
                                                        .clipped()
                                                        .clipShape(RoundedRectangle(cornerRadius: 4))
                                                        .overlay(alignment: .topLeading) {
                                                            Text(book.format).font(.caption2.monospaced()).tracking(1.5)
                                                                .foregroundStyle(.white)
                                                                .padding(.horizontal, 6).padding(.vertical, 3)
                                                                .background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 4))
                                                                .padding(8)
                                                        }
                                                        .accessibilityHidden(true)
                                                } else {
                                                    VStack(alignment: .leading) {
                                                        Text(book.format).font(.caption.monospaced()).tracking(2)
                                                        Divider().overlay(.white.opacity(0.5))
                                                        Text(book.title).font(.system(size: 22, design: .serif)).lineLimit(5)
                                                        Spacer()
                                                        Text(book.author).font(.caption).lineLimit(2)
                                                    }.foregroundStyle(.white).padding(16).frame(maxWidth: .infinity, alignment: .leading).frame(height: 200)
                                                        .background(book.format == "PDF" ? Color(red: 0.45, green: 0.28, blue: 0.23) : Color(red: 0.17, green: 0.29, blue: 0.23), in: RoundedRectangle(cornerRadius: 4))
                                                }
                                                Text(book.title).font(.headline).lineLimit(1)
                                                Text("\(book.place.section + 1) of \(book.count) \(book.format == "PDF" ? "pages" : "sections")").font(.caption).foregroundStyle(.secondary)
                                            }
                                        }.buttonStyle(.plain).accessibilityLabel("Open \(book.title)")
                                        .contextMenu {
                                            Button("Remove from Library", role: .destructive) { library.remove(book.id) }
                                        }
                                    }
                                }.padding(2)
                            }
                        }
                    }.padding(30)
                }
            }
        }.frame(minWidth: 760, minHeight: 480).foregroundStyle(theme.ink).background(theme.paper).preferredColorScheme(theme.scheme)
        .onDrop(of: [.fileURL], isTargeted: $hovering) { providers in
            for provider in providers {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    if let url { DispatchQueue.main.async { library.ingest([url]) } }
                }
            }
            return true
        }
        .overlay { if hovering { RoundedRectangle(cornerRadius: 8).stroke(theme.accent, lineWidth: 3).allowsHitTesting(false) } }
        .overlay(alignment: .bottomTrailing) { if library.importing { ProgressView("Importing…").padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8)).padding() } }
        .alert("Sisyphus", isPresented: Binding(get: { library.error != nil }, set: { if !$0 { library.error = nil } })) { Button("OK") { library.error = nil } } message: { Text(library.error ?? "") }
    }
    private func matches(_ b: Book, _ filter: String) -> Bool {
        filter == "All books" || filter == b.format || (filter == "Text" && ["TXT","MD"].contains(b.format))
    }
    private func cover(for book: Book) -> NSImage? {
        guard let path = book.cover else { return nil }
        return CoverCache.image(library.folder(book.id).appendingPathComponent(path))
    }
}

private enum CoverCache {
    private static let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 64
        return cache
    }()
    static func image(_ url: URL) -> NSImage? {
        let key = url.path as NSString
        if let image = cache.object(forKey: key) { return image }
        guard let image = NSImage(contentsOf: url) else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }
}

private struct Reader: View {
    let book: Book
    @ObservedObject var library: Library
    @Binding var theme: ReadingTheme
    @ViewState private var zoom = 0
    @ViewState private var find = FindRequest()
    @ViewState private var search = ""
    @ViewState private var feedback = ""
    @ViewState private var searching = false
    @FocusState private var searchFocus: Bool
    var pdf: Bool { book.format == "PDF" }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Button { library.selected = nil; library.save() } label: { Label("Library", systemImage: "chevron.left") }.keyboardShortcut("[")
                Divider().frame(height: 17)
                Text(book.title).font(.system(size: 17, weight: .medium, design: .serif)).lineLimit(1)
                Spacer()
                ThemeButton(theme: $theme).labelStyle(.iconOnly)
                Button { searching.toggle(); searchFocus = searching } label: { Image(systemName: "magnifyingglass") }.keyboardShortcut("f").help("Find in \(pdf ? "document" : "section")").accessibilityLabel("Find text")
                Button { library.bookmark() } label: { Image(systemName: "bookmark") }.keyboardShortcut("d").help("Bookmark position").accessibilityLabel("Bookmark position")
                Menu {
                    if book.marks.isEmpty { Text("No bookmarks") }
                    ForEach(book.marks) { mark in
                        Menu(mark.name) {
                            Button("Go to Bookmark") { library.go(mark.place) }
                            Button("Delete Bookmark", role: .destructive) { library.removeBookmark(mark.id) }
                        }
                    }
                } label: { Image(systemName: "list.bullet") }.fixedSize().accessibilityLabel("Saved bookmarks")
                Button { adjust(-1) } label: { Image(systemName: "minus.magnifyingglass") }.keyboardShortcut("-").accessibilityLabel("Decrease size")
                Button { adjust(1) } label: { Image(systemName: "plus.magnifyingglass") }.keyboardShortcut("=").accessibilityLabel("Increase size")
            }.buttonStyle(.borderless).padding(.horizontal, 20).frame(height: 52)
            if searching {
                HStack {
                    TextField(pdf ? "Find in document" : "Find in this section", text: $search).focused($searchFocus).onSubmit { submit() }
                    Button("Find next") { submit() }.disabled(search.isEmpty)
                    Text(feedback).font(.caption)
                    Button("Done") { searching = false }.keyboardShortcut(.escape, modifiers: [])
                }.padding(.horizontal, 20).padding(.bottom, 10)
            }
            Divider()
            if pdf { PDFReader(theme: theme, book: book, library: library, jump: library.jump, zoom: zoom, find: find) { feedback = $0 } }
            else { FlowReader(theme: theme, book: book, library: library, jump: library.jump, size: library.fontSize, find: find) { feedback = $0 } }
            Divider()
            HStack {
                Text(book.format).font(.caption.monospaced()).tracking(1.5)
                if !pdf {
                    Picker("Contents", selection: Binding(get: { book.place.section }, set: { library.go(Place(section: $0)) })) {
                        ForEach(book.chapters.indices, id: \.self) { i in Text(book.chapters[i].title).tag(i) }
                    }.labelsHidden().fixedSize().frame(maxWidth: 280, alignment: .leading).accessibilityLabel("Table of contents")
                }
                Spacer()
                Button { step(-1) } label: { Image(systemName: "chevron.left") }.disabled(book.place.section <= 0).keyboardShortcut(.leftArrow, modifiers: .command).accessibilityLabel("Previous \(pdf ? "page" : "section")")
                Text("\(pdf ? "Page" : "Section") \(book.place.section + 1) of \(book.count)").font(.caption.monospacedDigit())
                Button { step(1) } label: { Image(systemName: "chevron.right") }.disabled(book.place.section + 1 >= book.count).keyboardShortcut(.rightArrow, modifiers: .command).accessibilityLabel("Next \(pdf ? "page" : "section")")
            }.padding(.horizontal, 20).frame(height: 42)
        }
    }
    func step(_ by: Int) { library.go(Place(section: book.place.section + by)) }
    func adjust(_ by: Int) { if pdf { zoom += by } else { library.fontSize = min(32, max(14, library.fontSize + Double(by) * 2)) } }
    func submit() { if !search.isEmpty { find = FindRequest(text: search) } }
}
