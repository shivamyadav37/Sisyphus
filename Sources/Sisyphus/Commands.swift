import SwiftUI

/// Menu bar items post one of these; the reader and library listen for them.
enum ReaderCommand: String {
    case find, bookmark, contents, zoomIn, zoomOut, zoomReset, goToPage, nextPage, previousPage
    case settings, shortcuts
}

extension Notification.Name {
    static let readerCommand = Notification.Name("app.sisyphus.readerCommand")
}

func post(_ command: ReaderCommand) {
    NotificationCenter.default.post(name: .readerCommand, object: command.rawValue)
}

enum LibrarySort: String, CaseIterable {
    case recent, title, author

    var name: String {
        switch self {
        case .recent: "Recently read"
        case .title: "Title"
        case .author: "Author"
        }
    }

    func sorted(_ books: [Book]) -> [Book] {
        switch self {
        case .recent:
            return books.sorted { $0.opened > $1.opened }
        case .title:
            return books.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        case .author:
            return books.sorted {
                let left = $0.author.isEmpty ? $0.title : $0.author
                let right = $1.author.isEmpty ? $0.title : $1.author
                return left.localizedCaseInsensitiveCompare(right) == .orderedAscending
            }
        }
    }
}

struct SettingsWindow: View {
    enum Focus { case general, shortcuts }

    @ObservedObject var library: Library
    var focus: Focus = .general
    var close: (() -> Void)?
    @AppStorage("readingTheme") private var themeName = ReadingTheme.parchment.rawValue
    @AppStorage("readerFont") private var readerFont = "georgia"
    @AppStorage("readerLineHeight") private var readerLineHeight = 1.65
    @AppStorage("readerWidth") private var readerWidth = 38.0
    @AppStorage("readerAlign") private var readerAlign = "left"
    @AppStorage("librarySort") private var sort = LibrarySort.recent
    @AppStorage("comicSpread") private var comicSpread = false
    @AppStorage("comicRTL") private var comicRTL = false
    @AppStorage("comicFitWidth") private var comicFitWidth = false

    private var theme: Binding<ReadingTheme> {
        Binding(get: { ReadingTheme(rawValue: themeName) ?? .parchment }, set: { themeName = $0.rawValue })
    }

    static let shortcuts: [(String, String)] = [
        ("Next page / section", "→ or Space"),
        ("Previous page / section", "← or ⇧Space"),
        ("Find in book", "⌘F"),
        ("Bookmark position", "⌘D"),
        ("Go to page", "⌘G"),
        ("Zoom in / out", "⌘+ / ⌘−"),
        ("Actual size", "⌘0"),
        ("Back to library", "⌘["),
        ("Import books", "⌘O")
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if close != nil {
                HStack {
                    Text("Settings").font(.system(size: 20, weight: .medium, design: .serif))
                    Spacer()
                    Button("Done") { close?() }.keyboardShortcut(.defaultAction)
                }.padding(.horizontal, 20).padding(.vertical, 14)
                Divider()
            }
            Form {
                Section("Reading") {
                    Picker("Theme", selection: theme) {
                        ForEach(ReadingTheme.allCases, id: \.self) { Text($0.name).tag($0) }
                    }
                    HStack(spacing: 10) {
                        Text("Text size")
                        Slider(value: $library.fontSize, in: 14...32, step: 1)
                        Text("\(Int(library.fontSize)) pt").monospacedDigit().foregroundStyle(.secondary)
                    }
                    Picker("Font", selection: $readerFont) {
                        ForEach(ReadingLayout.families, id: \.key) { Text($0.name).tag($0.key) }
                    }
                    HStack(spacing: 10) {
                        Text("Line spacing")
                        Slider(value: $readerLineHeight, in: 1.3...2.2, step: 0.05)
                        Text(String(format: "%.2f", readerLineHeight)).monospacedDigit().foregroundStyle(.secondary)
                    }
                    HStack(spacing: 10) {
                        Text("Page width")
                        Slider(value: $readerWidth, in: 26...56, step: 2)
                        Text("\(Int(readerWidth)) rem").monospacedDigit().foregroundStyle(.secondary)
                    }
                    Picker("Alignment", selection: $readerAlign) {
                        Text("Left").tag("left")
                        Text("Justified").tag("justify")
                    }
                }
                Section("Comics") {
                    Toggle("Two-page spread", isOn: $comicSpread)
                    Toggle("Manga (right to left)", isOn: $comicRTL)
                    Toggle("Fit width", isOn: $comicFitWidth)
                }
                Section("Library") {
                    Picker("Sort by", selection: $sort) {
                        ForEach(LibrarySort.allCases, id: \.self) { Text($0.name).tag($0) }
                    }
                }
                Section("Keyboard") {
                    ForEach(Self.shortcuts, id: \.0) { shortcut in
                        HStack {
                            Text(shortcut.0)
                            Spacer()
                            Text(shortcut.1).monospaced().foregroundStyle(.secondary)
                        }
                    }
                }
            }.formStyle(.grouped)
        }
        .frame(width: 460, height: focus == .shortcuts ? 620 : 600)
    }
}
