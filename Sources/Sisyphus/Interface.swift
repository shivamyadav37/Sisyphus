import SwiftUI
import PDFKit

private typealias ViewState<Value> = SwiftUI.State<Value>

private let appLogo: NSImage? = {
    guard let image = Bundle.main.image(forResource: "logo") else { return nil }
    image.isTemplate = true
    return image
}()

struct RootView: View {
    @ObservedObject var library: Library
    let catalog: OnlineCatalog
    @AppStorage("readingTheme") private var theme = ReadingTheme.parchment
    @ViewState private var filter = "All books"
    @ViewState private var query = ""
    @ViewState private var hovering = false
    @ViewState private var section: LibrarySection = .library
    @AppStorage("librarySort") private var sort = LibrarySort.recent
    @ViewState private var pendingRemoval: Book?
    @ViewState private var hovered: UUID?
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
                            .padding(.bottom, 22)
                        Picker("Section", selection: $section) {
                            Text("Library").tag(LibrarySection.library)
                            Text("Discover").tag(LibrarySection.discover)
                        }.pickerStyle(.segmented).labelsHidden().padding(.bottom, 18)
                        if section == .library {
                            Text("LIBRARY").font(.caption2.weight(.semibold)).tracking(1.6).foregroundStyle(.secondary).padding(.bottom, 6)
                            ForEach(["All books","PDF","Ebooks","Comics","DJVU","HTML","Text"], id: \.self) { item in
                                Button { filter = item } label: {
                                    HStack {
                                        Image(systemName: iconName(for: item)).frame(width: 20)
                                        Text(item); Spacer()
                                        Text("\(library.books.filter { matches($0,item) }.count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                    }.padding(.horizontal, 9).padding(.vertical, 7).background(filter == item ? theme.accent.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 6))
                                }.buttonStyle(.plain)
                            }
                        } else {
                            DiscoverSidebarInfo(catalog: catalog, theme: theme)
                        }
                        Spacer()
                        ThemeButton(theme: $theme).buttonStyle(.plain).padding(.bottom, 10)
                        Button { library.choose() } label: { Label("Import books", systemImage: "plus").frame(maxWidth: .infinity).padding(.vertical, 8) }
                            .buttonStyle(.borderedProminent).tint(Color(red: 0.17, green: 0.29, blue: 0.23)).keyboardShortcut("o")
                    }.padding(20).frame(width: 203).background(theme.rail)
                    Divider()
                    VStack(alignment: .leading, spacing: 20) {
                        if section == .library {
                        HStack {
                            Text(filter == "All books" ? "My library" : filter).font(.system(size: 38, design: .serif))
                            Spacer()
                            Menu {
                                Picker("Sort", selection: $sort) {
                                    ForEach(LibrarySort.allCases, id: \.self) { Text($0.name).tag($0) }
                                }
                            } label: { Image(systemName: "arrow.up.arrow.down") }.menuStyle(.borderlessButton).fixedSize().help("Sort library")
                            HStack { Image(systemName: "magnifyingglass"); TextField("Search library", text: $query).textFieldStyle(.plain) }
                                .padding(8).frame(width: 180).background(theme.ink.opacity(0.07), in: RoundedRectangle(cornerRadius: 6))
                        }
                        Divider()
                        let shelf = sort.sorted(library.books.filter { matches($0,filter) && (query.isEmpty || ($0.title + " " + $0.author).localizedCaseInsensitiveContains(query)) })
                        if shelf.isEmpty {
                            VStack(spacing: 14) {
                                Spacer()
                                Image(systemName: "book.pages").font(.system(size: 47, weight: .thin)).foregroundStyle(theme.accent)
                                Text(library.books.isEmpty ? "Open your first book" : "No matching books").font(.system(size: 29, design: .serif))
                                if library.books.isEmpty {
                                    Text("Drop a PDF, EPUB, MOBI, AZW3, DjVu, HTML, CBR/CBZ, or text file here to start reading.").foregroundStyle(.secondary).multilineTextAlignment(.center)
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
                                                        .background(cardColor(for: book.format), in: RoundedRectangle(cornerRadius: 4))
                                                }
                                                Text(book.title).font(.headline).lineLimit(1)
                                                HStack(spacing: 6) {
                                                    Text("\(book.place.section + 1) of \(book.count) \(book.pageUnitPlural)")
                                                    Spacer()
                                                    Text("\(progress(book))%").monospacedDigit()
                                                }.font(.caption).foregroundStyle(.secondary)
                                                GeometryReader { bar in
                                                    ZStack(alignment: .leading) {
                                                        Capsule().fill(theme.ink.opacity(0.12))
                                                        Capsule().fill(theme.accent.opacity(0.85))
                                                            .frame(width: bar.size.width * Double(progress(book)) / 100)
                                                    }
                                                }.frame(height: 3)
                                            }
                                            .offset(y: hovered == book.id ? -2 : 0)
                                            .shadow(color: .black.opacity(hovered == book.id ? 0.16 : 0), radius: 8, y: 3)
                                        }.buttonStyle(.plain).accessibilityLabel("Open \(book.title)")
                                        .onHover { inside in hovered = inside ? book.id : (hovered == book.id ? nil : hovered) }
                                        .animation(.easeOut(duration: 0.14), value: hovered)
                                        .contextMenu {
                                            Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([library.folder(book.id)]) }
                                            Divider()
                                            Button("Remove from Library", role: .destructive) { pendingRemoval = book }
                                        }
                                    }
                                }.padding(2)
                            }
                        }
                        } else {
                            DiscoverView(catalog: catalog, library: library, theme: theme)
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
        .alert("Remove “\(pendingRemoval?.title ?? "")”?", isPresented: Binding(get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } })) {
            Button("Remove", role: .destructive) {
                if let book = pendingRemoval { library.remove(book.id) }
                pendingRemoval = nil
            }
            Button("Cancel", role: .cancel) { pendingRemoval = nil }
        } message: {
            Text("The book and its saved position will be deleted from this Mac.")
        }
        .onAppear { retitle() }
        .onChange(of: library.selected) { _, _ in retitle() }
    }
    private func retitle() {
        guard let window = NSApp.windows.first(where: { $0.isVisible && $0.styleMask.contains(.titled) }) ?? NSApp.windows.first else { return }
        window.title = library.current?.title ?? "Sisyphus"
    }
    private func progress(_ book: Book) -> Int {
        guard book.count > 0 else { return 0 }
        return min(100, max(0, Int((Double(book.place.section + 1) / Double(book.count) * 100).rounded())))
    }
    private func matches(_ b: Book, _ filter: String) -> Bool {
        switch filter {
        case "All books": return true
        case "Ebooks": return ["EPUB", "MOBI", "AZW3"].contains(b.format)
        case "Comics": return ["CBR", "CBZ"].contains(b.format)
        case "Text": return ["TXT", "MD"].contains(b.format)
        default: return filter == b.format
        }
    }
    private func iconName(for filter: String) -> String {
        switch filter {
        case "All books": return "books.vertical"
        case "PDF": return "doc.richtext"
        case "Ebooks": return "book"
        case "Comics": return "photo.on.rectangle.angled"
        case "DJVU": return "doc.viewfinder"
        case "HTML": return "globe"
        default: return "doc.text"
        }
    }
    private func cardColor(for format: String) -> Color {
        switch format {
        case "PDF": return Color(red: 0.45, green: 0.28, blue: 0.23)
        case "DJVU": return Color(red: 0.27, green: 0.25, blue: 0.39)
        case "MOBI", "AZW3": return Color(red: 0.33, green: 0.31, blue: 0.18)
        case "CBR", "CBZ": return Color(red: 0.48, green: 0.22, blue: 0.25)
        case "HTML": return Color(red: 0.17, green: 0.31, blue: 0.38)
        default: return Color(red: 0.17, green: 0.29, blue: 0.23)
        }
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
    @AppStorage("comicSpread") private var comicSpread = false
    @AppStorage("comicRTL") private var comicRTL = false
    @AppStorage("comicFitWidth") private var comicFitWidth = false
    @AppStorage("readerFont") private var readerFont = "georgia"
    @AppStorage("readerLineHeight") private var readerLineHeight = 1.65
    @AppStorage("readerWidth") private var readerWidth = 38.0
    @AppStorage("readerAlign") private var readerAlign = "left"
    @ViewState private var zoom = 0
    @ViewState private var pdfScale = 100
    @ViewState private var find = FindRequest()
    @ViewState private var search = ""
    @ViewState private var feedback = ""
    @ViewState private var searching = false
    @ViewState private var pageText = ""
    @ViewState private var showContents = false
    @ViewState private var outline: [TocEntry] = []
    @ViewState private var keys = KeyWatcher()
    @FocusState private var searchFocus: Bool
    @FocusState private var pageFocus: Bool
    var body: some View {
        HStack(spacing: 0) {
        if showContents { contentsSidebar }
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Button { library.selected = nil; library.save() } label: { Label("Library", systemImage: "chevron.left") }.keyboardShortcut("[")
                Divider().frame(height: 17)
                Text(book.title).font(.system(size: 17, weight: .medium, design: .serif)).lineLimit(1)
                Spacer()
                if book.isComic {
                    Button { comicSpread.toggle() } label: {
                        Image(systemName: comicSpread ? "rectangle.split.2x1.fill" : "rectangle.split.2x1")
                    }.help(comicSpread ? "Single page view" : "Two-page spread").accessibilityLabel("Toggle two-page spread")
                    Button { comicRTL.toggle() } label: {
                        Text(comicRTL ? "RTL" : "LTR").font(.caption.monospaced().weight(.semibold))
                    }.help("Toggle reading direction (LTR / Manga RTL)").accessibilityLabel("Reading direction")
                    Button { comicFitWidth.toggle() } label: {
                        Image(systemName: comicFitWidth ? "arrow.left.and.right.square.fill" : "arrow.up.left.and.arrow.down.right")
                    }.help(comicFitWidth ? "Fit whole page" : "Fit width").accessibilityLabel("Toggle fit width")
                }
                if hasContents {
                    Button { showContents.toggle() } label: { Image(systemName: "sidebar.left") }
                        .help("Table of contents").accessibilityLabel("Table of contents")
                }
                ThemeButton(theme: $theme).labelStyle(.iconOnly)
                if !book.isComic {
                    Button { searching.toggle(); searchFocus = searching } label: { Image(systemName: "magnifyingglass") }.help("Find in \(book.isPaged ? "document" : "section")").accessibilityLabel("Find text")
                }
                Button { library.bookmark() } label: { Image(systemName: "bookmark") }.help("Bookmark position").accessibilityLabel("Bookmark position")
                Menu {
                    if book.marks.isEmpty { Text("No bookmarks") }
                    ForEach(book.marks) { mark in
                        Menu(mark.name) {
                            Button("Go to Bookmark") { library.go(mark.place) }
                            Button("Delete Bookmark", role: .destructive) { library.removeBookmark(mark.id) }
                        }
                    }
                } label: { Image(systemName: "list.bullet") }.fixedSize().accessibilityLabel("Saved bookmarks")
                Button { adjust(-1) } label: { Image(systemName: "minus.magnifyingglass") }.accessibilityLabel("Decrease size")
                Button { adjust(1) } label: { Image(systemName: "plus.magnifyingglass") }.accessibilityLabel("Increase size")
            }.buttonStyle(.borderless).padding(.horizontal, 20).frame(height: 52)
            if searching && !book.isComic {
                HStack(spacing: 10) {
                    TextField(book.isPaged ? "Find in document" : "Find in this section", text: $search)
                        .focused($searchFocus)
                        .onSubmit { submit(forward: true) }
                    Button { submit(forward: false) } label: { Image(systemName: "chevron.up") }
                        .disabled(search.isEmpty).help("Previous match")
                    Button { submit(forward: true) } label: { Image(systemName: "chevron.down") }
                        .disabled(search.isEmpty).help("Next match")
                    Text(feedback).font(.caption).monospacedDigit().foregroundStyle(.secondary)
                    Button("Done") { searching = false }.keyboardShortcut(.escape, modifiers: [])
                }.buttonStyle(.borderless).padding(.horizontal, 20).padding(.bottom, 10)
            }
            Divider()
            if book.isPDF {
                PDFReader(theme: theme, book: book, library: library, jump: library.jump, zoom: zoom, find: find, feedback: { feedback = $0 }, onZoom: { pdfScale = $0 })
            } else if book.isDjVu {
                DjVuReader(theme: theme, book: book, library: library, jump: library.jump, zoom: zoom, find: find) { feedback = $0 }
            } else if book.isComic {
                ComicReader(theme: theme, book: book, library: library, spread: comicSpread, rtl: comicRTL, fitWidth: comicFitWidth, zoom: zoom) { step($0) }
            } else {
                FlowReader(theme: theme, book: book, library: library, jump: library.jump, size: library.fontSize,
                           layout: ReadingLayout(font: readerFont, lineHeight: readerLineHeight, width: readerWidth, align: readerAlign),
                           find: find) { feedback = $0 }
            }
            Divider()
            HStack {
                Text(book.format).font(.caption.monospaced()).tracking(1.5)
                if !book.isPaged {
                    Text(book.place.section < book.chapters.count ? book.chapters[book.place.section].title : "")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                if book.isComic && comicRTL {
                    Button { step(1) } label: { Image(systemName: "chevron.left") }.disabled(!ComicReader.canStep(from: book.place.section, by: 1, count: book.count, spread: comicSpread)).keyboardShortcut(.leftArrow, modifiers: .command).accessibilityLabel("Next page")
                    Text(ComicReader.pageLabel(section: book.place.section, count: book.count, spread: comicSpread)).font(.caption.monospacedDigit())
                    Button { step(-1) } label: { Image(systemName: "chevron.right") }.disabled(!ComicReader.canStep(from: book.place.section, by: -1, count: book.count, spread: comicSpread)).keyboardShortcut(.rightArrow, modifiers: .command).accessibilityLabel("Previous page")
                } else if book.isComic {
                    Button { step(-1) } label: { Image(systemName: "chevron.left") }.disabled(!ComicReader.canStep(from: book.place.section, by: -1, count: book.count, spread: comicSpread)).keyboardShortcut(.leftArrow, modifiers: .command).accessibilityLabel("Previous page")
                    Text(ComicReader.pageLabel(section: book.place.section, count: book.count, spread: comicSpread)).font(.caption.monospacedDigit())
                    Button { step(1) } label: { Image(systemName: "chevron.right") }.disabled(!ComicReader.canStep(from: book.place.section, by: 1, count: book.count, spread: comicSpread)).keyboardShortcut(.rightArrow, modifiers: .command).accessibilityLabel("Next page")
                } else {
                    if book.isPaged {
                        Text("\(zoomPercent)%").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            .help("⌘0 returns to actual size")
                    }
                    Button { step(-1) } label: { Image(systemName: "chevron.left") }.disabled(book.place.section <= 0).keyboardShortcut(.leftArrow, modifiers: .command).accessibilityLabel("Previous \(book.pageUnit)")
                    if book.isPaged {
                        HStack(spacing: 5) {
                            Text("Page").font(.caption).foregroundStyle(.secondary)
                            TextField("", text: $pageText).frame(width: 42).multilineTextAlignment(.trailing)
                                .textFieldStyle(.roundedBorder).font(.caption.monospacedDigit())
                                .focused($pageFocus).onSubmit { goToTypedPage() }
                            Text("of \(book.count)").font(.caption.monospacedDigit())
                        }
                    } else {
                        Text("\(book.pageUnit.capitalized) \(book.place.section + 1) of \(book.count)").font(.caption.monospacedDigit())
                    }
                    Button { step(1) } label: { Image(systemName: "chevron.right") }.disabled(book.place.section + 1 >= book.count).keyboardShortcut(.rightArrow, modifiers: .command).accessibilityLabel("Next \(book.pageUnit)")
                }
            }.padding(.horizontal, 20).frame(height: 42)
        }
        }
        .task { loadOutline() }
        .onAppear { pageText = String(book.place.section + 1); installKeys() }
        .onDisappear { keys.stop() }
        .onChange(of: book.place.section) { _, section in pageText = String(section + 1) }
        .onReceive(NotificationCenter.default.publisher(for: .readerCommand)) { note in
            guard let raw = note.object as? String, let command = ReaderCommand(rawValue: raw) else { return }
            handle(command)
        }
    }

    private var hasContents: Bool { !entries.isEmpty }

    private var entries: [TocEntry] {
        if !outline.isEmpty { return outline }
        return book.chapters.enumerated().map {
            TocEntry(id: $0.offset, title: $0.element.title, section: $0.offset, depth: 0)
        }
    }

    /// PDFs carry a real outline tree; EPUBs come from the spine in `book.chapters`.
    private func loadOutline() {
        guard book.isPDF, outline.isEmpty else { return }
        guard let document = PDFDocument(url: library.folder(book.id).appendingPathComponent("book.pdf")) else { return }
        var collected: [TocEntry] = []
        func walk(_ node: PDFOutline, _ depth: Int) {
            for index in 0..<node.numberOfChildren {
                guard let child = node.child(at: index) else { continue }
                let label = (child.label ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if !label.isEmpty, let page = child.destination?.page {
                    collected.append(TocEntry(id: collected.count, title: label,
                                              section: document.index(for: page), depth: depth))
                }
                walk(child, depth + 1)
            }
        }
        if let root = document.outlineRoot { walk(root, 0) }
        outline = collected
    }

    private var contentsSidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Contents").font(.system(size: 15, weight: .semibold, design: .serif))
                Spacer()
                Button { showContents = false } label: { Image(systemName: "xmark") }
                    .buttonStyle(.borderless).help("Hide contents").accessibilityLabel("Hide contents")
            }.padding(.horizontal, 16).padding(.vertical, 14)
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(entries) { entry in
                            Button { library.go(Place(section: entry.section)) } label: {
                                Text(entry.title)
                                    .font(.system(size: 13, weight: entry.section == book.place.section ? .semibold : .regular))
                                    .foregroundStyle(entry.section == book.place.section ? theme.accent : theme.ink)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.vertical, 6).padding(.horizontal, 10)
                                    .padding(.leading, CGFloat(min(entry.depth, 4)) * 12)
                                    .background(entry.section == book.place.section ? theme.accent.opacity(0.12) : .clear,
                                                in: RoundedRectangle(cornerRadius: 5))
                            }
                            .buttonStyle(.plain)
                            .id(entry.id)
                            .accessibilityLabel("Go to \(entry.title)")
                        }
                    }.padding(.horizontal, 8).padding(.vertical, 10)
                }
                .onChange(of: book.place.section) { _, section in
                    guard let match = entries.first(where: { $0.section == section }) else { return }
                    withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(match.id, anchor: .center) }
                }
            }
        }
        .frame(width: 250)
        .background(theme.rail)
        .overlay(alignment: .trailing) { Divider() }
        .transition(.move(edge: .leading))
    }

    private var zoomPercent: Int {
        book.isPDF ? pdfScale : Int(((1 + Double(zoom) * 0.2) * 100).rounded())
    }

    private func handle(_ command: ReaderCommand) {
        switch command {
        case .find: searching = true; searchFocus = true
        case .bookmark: library.bookmark()
        case .contents: showContents.toggle()
        case .zoomIn: adjust(1)
        case .zoomOut: adjust(-1)
        case .zoomReset: zoom = 0
        case .goToPage: pageFocus = true
        case .nextPage: step(1)
        case .previousPage: step(-1)
        case .settings, .shortcuts: break
        }
    }

    /// Bare arrows and Space turn pages the way every desktop reader does, but only
    /// while no text field has focus.
    private func installKeys() {
        guard keys.token == nil else { return }
        keys.token = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard let window = event.window, window === NSApp.keyWindow,
                  window.identifier?.rawValue != "sisyphus.settings" else { return event }
            if let responder = event.window?.firstResponder, responder is NSText || responder is NSTextField { return event }
            guard event.modifierFlags.intersection([.command, .option, .control]).isEmpty else { return event }
            switch event.keyCode {
            case 123: post(.previousPage); return nil
            case 124: post(.nextPage); return nil
            case 49: post(event.modifierFlags.contains(.shift) ? .previousPage : .nextPage); return nil
            default: return event
            }
        }
    }

    private func goToTypedPage() {
        let typed = pageText.trimmingCharacters(in: .whitespaces)
        guard let number = Int(typed) else { pageText = String(book.place.section + 1); return }
        let target = min(max(1, number), max(1, book.count)) - 1
        library.go(Place(section: target))
        pageText = String(target + 1)
    }
    func step(_ by: Int) {
        if book.isComic {
            let target = ComicReader.stepTarget(from: book.place.section, by: by, count: book.count, spread: comicSpread)
            library.go(Place(section: target))
        } else {
            library.go(Place(section: book.place.section + by))
        }
    }
    func adjust(_ by: Int) { if book.isPaged { zoom = min(12, max(-5, zoom + by)) } else { library.fontSize = min(32, max(14, library.fontSize + Double(by) * 2)) } }
    func submit(forward: Bool) { if !search.isEmpty { find = FindRequest(text: search, forward: forward) } }
}

private struct TocEntry: Identifiable {
    let id: Int
    let title: String
    let section: Int
    let depth: Int
}

private final class KeyWatcher {
    var token: Any?
    func stop() {
        if let token { NSEvent.removeMonitor(token) }
        token = nil
    }
    deinit { stop() }
}
