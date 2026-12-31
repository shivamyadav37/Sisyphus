import SwiftUI

// MARK: - Discover tab

enum LibrarySection: String, CaseIterable {
    case library
    case discover
}

// MARK: - Open-access / public-domain sources

enum CatalogSource: String, CaseIterable, Identifiable {
    case all
    case gutenberg
    case openLibrary
    case internetArchive
    case unglueIt
    case arxiv

    static let providers: [CatalogSource] = [.gutenberg, .openLibrary, .internetArchive, .unglueIt, .arxiv]

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .all: "All sources"
        case .gutenberg: "Project Gutenberg"
        case .openLibrary: "Open Library"
        case .internetArchive: "Internet Archive"
        case .unglueIt: "Unglue.it"
        case .arxiv: "arXiv"
        }
    }

    var badgeName: String {
        switch self {
        case .all: "All"
        case .gutenberg: "Gutenberg"
        case .openLibrary: "Open Lib"
        case .internetArchive: "Archive"
        case .unglueIt: "Unglue.it"
        case .arxiv: "arXiv"
        }
    }

    var licenseSummary: String {
        switch self {
        case .all: "Public domain & open access"
        case .gutenberg: "Public domain · EPUB"
        case .openLibrary: "Public scans · EPUB/PDF/DjVu"
        case .internetArchive: "PD & CC texts · EPUB/PDF/DjVu"
        case .unglueIt: "Creative Commons · EPUB/PDF"
        case .arxiv: "Open access · PDF"
        }
    }

    var description: String {
        switch self {
        case .all: "Searches 5 free, open-licensed catalogs in parallel. Every book is public domain, Creative Commons, or open access."
        case .gutenberg: "70,000+ free public-domain classics, delivered as DRM-free EPUBs."
        case .openLibrary: "Open Library editions flagged as public scans on the Internet Archive (no borrowing or DRM)."
        case .internetArchive: "Public-domain and Creative Commons texts from archive.org, excluding lending-only collections."
        case .unglueIt: "Community-freed ebooks published under Creative Commons and public-domain licenses."
        case .arxiv: "Open-access scientific, math, and computer science monographs, surveys, and preprints (PDF)."
        }
    }

    var homeURL: URL? {
        switch self {
        case .all: nil
        case .gutenberg: URL(string: "https://www.gutenberg.org")
        case .openLibrary: URL(string: "https://openlibrary.org")
        case .internetArchive: URL(string: "https://archive.org/details/texts")
        case .unglueIt: URL(string: "https://unglue.it")
        case .arxiv: URL(string: "https://arxiv.org")
        }
    }

    var iconName: String {
        switch self {
        case .all: "sparkles"
        case .gutenberg: "book.closed"
        case .openLibrary: "building.columns"
        case .internetArchive: "archivebox"
        case .unglueIt: "lock.open"
        case .arxiv: "function"
        }
    }

    var cardColor: Color {
        switch self {
        case .all, .gutenberg: Color(red: 0.17, green: 0.29, blue: 0.23)
        case .openLibrary: Color(red: 0.20, green: 0.31, blue: 0.38)
        case .internetArchive: Color(red: 0.36, green: 0.29, blue: 0.21)
        case .unglueIt: Color(red: 0.31, green: 0.24, blue: 0.36)
        case .arxiv: Color(red: 0.43, green: 0.22, blue: 0.22)
        }
    }
}

// MARK: - Catalog model

struct OnlineBook: Identifiable, Equatable {
    let id: String
    let source: CatalogSource
    let remoteID: String
    let title: String
    let author: String
    let format: String
    let license: String
    let coverURL: URL?
    let downloadURL: URL?
    let iaIdentifiers: [String]

    init(
        id: String,
        source: CatalogSource = .gutenberg,
        remoteID: String? = nil,
        title: String,
        author: String,
        format: String = "EPUB",
        license: String = "Public domain",
        coverURL: URL? = nil,
        downloadURL: URL? = nil,
        iaIdentifiers: [String] = []
    ) {
        self.id = id
        self.source = source
        self.remoteID = remoteID ?? id
        self.title = title
        self.author = author
        self.format = format
        self.license = license
        self.coverURL = coverURL
        self.downloadURL = downloadURL
        self.iaIdentifiers = iaIdentifiers
    }
}

struct CatalogPage {
    let books: [OnlineBook]
    let next: URL?
}

// MARK: - Project Gutenberg OPDS (public domain)

enum GutenbergOPDS {
    static let host = "https://www.gutenberg.org"
    static let popularURL = URL(string: "\(host)/ebooks/search.opds/?sort_order=downloads")!

    static func searchURL(_ query: String) -> URL? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var components = URLComponents(string: "\(host)/ebooks/search.opds/")
        components?.queryItems = [URLQueryItem(name: "query", value: trimmed)]
        return components?.url
    }

    static func coverURL(for id: Int) -> URL? {
        URL(string: "\(host)/cache/epub/\(id)/pg\(id).cover.medium.jpg")
    }

    static func parseFeed(_ data: Data, baseURL: URL) throws -> CatalogPage {
        let document = try XMLDocument(data: data, options: [.nodeLoadExternalEntitiesNever])
        let entries = Epub.nodes(document, "//*[local-name()='entry']")
        let books = entries.compactMap { entry -> OnlineBook? in
            let title = Epub.nodes(entry, ".//*[local-name()='title']").first?.stringValue?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let author = Epub.nodes(entry, ".//*[local-name()='author']/*[local-name()='name']").first?.stringValue?
                .trimmingCharacters(in: .whitespacesAndNewlines)
                ?? Epub.nodes(entry, ".//*[local-name()='content']").first?.stringValue?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                ?? ""
            let links = Epub.nodes(entry, ".//*[local-name()='link']")
            let subsection = links.first { Epub.attr($0, "rel") == "subsection" }
            let identifierSource = subsection.map { Epub.attr($0, "href") }
                ?? Epub.nodes(entry, ".//*[local-name()='id']").first?.stringValue
                ?? ""
            guard let id = firstInteger(in: identifierSource), let title, !title.isEmpty else { return nil }
            return OnlineBook(
                id: "gutenberg:\(id)",
                source: .gutenberg,
                remoteID: String(id),
                title: title,
                author: author,
                format: "EPUB",
                license: "Public domain",
                coverURL: coverURL(for: id)
            )
        }
        let nextHref = Epub.nodes(document, "//*[local-name()='link' and @rel='next']").first
            .map { Epub.attr($0, "href") }
        let next = nextHref.flatMap { URL(string: $0, relativeTo: baseURL)?.absoluteURL }
        return CatalogPage(books: books, next: next)
    }

    /// Picks the best EPUB acquisition link from a single-book OPDS document.
    static func bestEPUBURL(_ data: Data, baseURL: URL) -> URL? {
        guard let document = try? XMLDocument(data: data, options: [.nodeLoadExternalEntitiesNever]) else { return nil }
        var best: (score: Int, url: URL)?
        for link in Epub.nodes(document, "//*[local-name()='link']") {
            let rel = Epub.attr(link, "rel")
            let type = Epub.attr(link, "type")
            let href = Epub.attr(link, "href")
            guard rel.contains("acquisition"), type.lowercased().contains("epub+zip"),
                  let url = URL(string: href, relativeTo: baseURL)?.absoluteURL else { continue }
            let candidate = (score: epubScore(href), url: url)
            if best == nil || candidate.score > best!.score { best = candidate }
        }
        return best?.url
    }

    private static func epubScore(_ href: String) -> Int {
        let h = href.lowercased()
        var score = 10
        if h.contains("epub3") { score += 40 }
        if h.contains("noimages") { score -= 20 }
        else if h.contains("images") { score += 20 }
        if h.contains("epub") { score += 5 }
        return score
    }

    private static func firstInteger(in text: String) -> Int? {
        guard let range = text.range(of: #"\d+"#, options: .regularExpression) else { return nil }
        return Int(text[range])
    }
}

// MARK: - Open Library (public-domain full-text scans via Internet Archive)

enum OpenLibraryAPI {
    static let host = "https://openlibrary.org"
    static let pageSize = 20

    static func popularURL(offset: Int = 0) -> URL {
        searchURL("classic literature", offset: offset)!
    }

    static func searchURL(_ query: String, offset: Int = 0) -> URL? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var components = URLComponents(string: "\(host)/search.json")
        components?.queryItems = [
            URLQueryItem(name: "q", value: trimmed),
            URLQueryItem(name: "has_fulltext", value: "true"),
            URLQueryItem(name: "public_scan_b", value: "true"),
            URLQueryItem(name: "sort", value: "readinglog"),
            URLQueryItem(name: "limit", value: String(pageSize)),
            URLQueryItem(name: "offset", value: String(max(0, offset))),
            URLQueryItem(name: "fields", value: "key,title,author_name,cover_i,ia,public_scan_b,ebook_access")
        ]
        return components?.url
    }

    static func parseSearch(_ data: Data, requestURL: URL) throws -> CatalogPage {
        struct Response: Decodable {
            struct Doc: Decodable {
                let key: String?
                let title: String?
                let author_name: [String]?
                let cover_i: Int?
                let ia: [String]?
                let public_scan_b: Bool?
                let ebook_access: String?
            }
            let numFound: Int?
            let start: Int?
            let docs: [Doc]
        }
        let decoded = try JSONDecoder().decode(Response.self, from: data)
        let books = decoded.docs.compactMap { doc -> OnlineBook? in
            // Strictly allow open, non-borrowing public scans only.
            guard doc.public_scan_b == true,
                  doc.ebook_access == "public",
                  let key = doc.key, !key.isEmpty,
                  let title = doc.title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else {
                return nil
            }
            let iaIDs = (doc.ia ?? []).filter { id in
                let lower = id.lowercased()
                return !id.isEmpty && !lower.contains("librivox") && !lower.contains("audio")
            }
            guard !iaIDs.isEmpty else { return nil }
            let coverURL = doc.cover_i.flatMap { URL(string: "https://covers.openlibrary.org/b/id/\($0)-M.jpg") }
            let author = (doc.author_name ?? []).joined(separator: ", ")
            let remoteID = key.replacingOccurrences(of: "/works/", with: "")
            return OnlineBook(
                id: "openlibrary:\(remoteID)",
                source: .openLibrary,
                remoteID: remoteID,
                title: title,
                author: author,
                format: "EPUB / PDF",
                license: "Public domain",
                coverURL: coverURL,
                iaIdentifiers: Array(iaIDs.prefix(5))
            )
        }
        var next: URL?
        let start = decoded.start ?? 0
        let total = decoded.numFound ?? 0
        if start + decoded.docs.count < total, !decoded.docs.isEmpty,
           var components = URLComponents(url: requestURL, resolvingAgainstBaseURL: false) {
            var items = components.queryItems ?? []
            items.removeAll { $0.name == "offset" }
            items.append(URLQueryItem(name: "offset", value: String(start + decoded.docs.count)))
            components.queryItems = items
            next = components.url
        }
        return CatalogPage(books: books, next: next)
    }
}

// MARK: - Internet Archive (public-domain & Creative Commons texts)

enum InternetArchiveAPI {
    static let host = "https://archive.org"
    static let pageSize = 20
    static let baseFilter = "mediatype:texts AND -collection:inlibrary AND -collection:printdisabled AND -access-restricted-item:true AND (format:EPUB OR format:PDF OR format:DjVu) AND (licenseurl:*creativecommons* OR licenseurl:*publicdomain* OR collection:americana OR collection:gutenberg OR collection:opensource)"

    static func popularURL(page: Int = 1) -> URL {
        buildSearchURL(queryClause: nil, page: page)!
    }

    static func searchURL(_ query: String, page: Int = 1) -> URL? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let safe = sanitizedLuceneTerm(trimmed)
        guard !safe.isEmpty else { return nil }
        return buildSearchURL(queryClause: "(title:(\(safe)) OR creator:(\(safe)) OR (\(safe)))", page: page)
    }

    static func metadataURL(for identifier: String) -> URL? {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/")
        guard let encoded = identifier.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        return URL(string: "\(host)/metadata/\(encoded)")
    }

    static func coverURL(for identifier: String) -> URL? {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/")
        guard let encoded = identifier.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        return URL(string: "\(host)/services/img/\(encoded)")
    }

    static func parseSearch(_ data: Data, requestURL: URL) throws -> CatalogPage {
        struct Response: Decodable {
            struct Inner: Decodable {
                struct Doc: Decodable {
                    let identifier: String?
                    let title: String?
                    let creator: StringOrArray?
                    let licenseurl: String?
                    let format: [String]?
                }
                let numFound: Int?
                let start: Int?
                let docs: [Doc]
            }
            let response: Inner
        }
        let decoded = try JSONDecoder().decode(Response.self, from: data)
        let books = decoded.response.docs.compactMap { doc -> OnlineBook? in
            guard let id = doc.identifier, !id.isEmpty,
                  let title = doc.title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else {
                return nil
            }
            let formats = Set((doc.format ?? []).map { $0.lowercased() })
            let labelFormat: String
            if formats.contains("epub") { labelFormat = "EPUB" }
            else if formats.contains(where: { $0.contains("pdf") }) { labelFormat = "PDF" }
            else if formats.contains("djvu") { labelFormat = "DjVu" }
            else { return nil }

            return OnlineBook(
                id: "archive:\(id)",
                source: .internetArchive,
                remoteID: id,
                title: title,
                author: doc.creator?.joined ?? "",
                format: labelFormat,
                license: formatLicense(doc.licenseurl),
                coverURL: coverURL(for: id),
                iaIdentifiers: [id]
            )
        }
        var next: URL?
        let start = decoded.response.start ?? 0
        let total = decoded.response.numFound ?? 0
        if start + decoded.response.docs.count < total, !decoded.response.docs.isEmpty,
           var components = URLComponents(url: requestURL, resolvingAgainstBaseURL: false) {
            var items = components.queryItems ?? []
            let currentPage = items.first(where: { $0.name == "page" }).flatMap { Int($0.value ?? "") } ?? 1
            items.removeAll { $0.name == "page" }
            items.append(URLQueryItem(name: "page", value: String(currentPage + 1)))
            components.queryItems = items
            next = components.url
        }
        return CatalogPage(books: books, next: next)
    }

    /// Selects the best open, unencrypted downloadable file (EPUB > PDF > DjVu) from `/metadata/{id}`.
    static func bestDownload(fromMetadata data: Data, identifier: String) -> (url: URL, ext: String)? {
        struct MetaResponse: Decodable {
            struct Metadata: Decodable {
                let accessRestricted: StringOrBool?
                enum CodingKeys: String, CodingKey {
                    case accessRestricted = "access-restricted-item"
                }
            }
            struct FileEntry: Decodable {
                let name: String?
                let format: String?
                let `private`: StringOrBool?
            }
            let metadata: Metadata?
            let files: [FileEntry]?
        }
        guard let decoded = try? JSONDecoder().decode(MetaResponse.self, from: data),
              decoded.metadata?.accessRestricted?.isTrue != true,
              let files = decoded.files else { return nil }

        var best: (score: Int, name: String, ext: String)?
        for file in files {
            guard file.private?.isTrue != true,
                  let name = file.name, !name.isEmpty else { continue }
            let lower = name.lowercased()
            let fmt = (file.format ?? "").lowercased()
            // Skip encrypted, DRM, lending, or non-book derivative files.
            if lower.contains("_encrypted") || lower.contains("lcp") || lower.hasSuffix(".acsm") ||
                lower.contains("_daisy") || fmt.contains("encrypted") || fmt.contains("lcp") {
                continue
            }
            let candidate: (score: Int, ext: String)?
            if lower.hasSuffix(".epub") || fmt == "epub" {
                let bonus = lower.contains("images") ? 5 : 0
                candidate = (100 + bonus, "epub")
            } else if lower.hasSuffix(".pdf") {
                let bonus = fmt.contains("text pdf") ? 10 : 0
                candidate = (70 + bonus, "pdf")
            } else if lower.hasSuffix(".djvu") || fmt == "djvu" {
                candidate = (40, "djvu")
            } else {
                candidate = nil
            }
            if let candidate, best == nil || candidate.score > best!.score {
                best = (candidate.score, name, candidate.ext)
            }
        }
        guard let best else { return nil }
        var idAllowed = CharacterSet.urlPathAllowed
        idAllowed.remove(charactersIn: "/")
        let encodedID = identifier.addingPercentEncoding(withAllowedCharacters: idAllowed) ?? identifier
        let encodedName = best.name.split(separator: "/").map { segment in
            var allowed = CharacterSet.urlPathAllowed
            allowed.remove(charactersIn: "/")
            return String(segment).addingPercentEncoding(withAllowedCharacters: allowed) ?? String(segment)
        }.joined(separator: "/")
        guard let url = URL(string: "\(host)/download/\(encodedID)/\(encodedName)") else { return nil }
        return (url, best.ext)
    }

    static func formatLicense(_ url: String?) -> String {
        guard let raw = url?.lowercased(), !raw.isEmpty else { return "Public / open" }
        if raw.contains("publicdomain/zero") || raw.contains("cc0") { return "CC0" }
        if raw.contains("publicdomain") { return "Public domain" }
        if raw.contains("creativecommons.org/licenses/") {
            let tail = raw.components(separatedBy: "creativecommons.org/licenses/").last ?? ""
            let parts = tail.split(separator: "/").prefix(2)
            if !parts.isEmpty {
                return "CC " + parts.joined(separator: " ").uppercased()
            }
            return "Creative Commons"
        }
        return "Open license"
    }

    private static func buildSearchURL(queryClause: String?, page: Int) -> URL? {
        let q = queryClause.map { "(\($0)) AND \(baseFilter)" } ?? baseFilter
        var components = URLComponents(string: "\(host)/advancedsearch.php")
        components?.queryItems = [
            URLQueryItem(name: "q", value: q),
            URLQueryItem(name: "fl[]", value: "identifier"),
            URLQueryItem(name: "fl[]", value: "title"),
            URLQueryItem(name: "fl[]", value: "creator"),
            URLQueryItem(name: "fl[]", value: "licenseurl"),
            URLQueryItem(name: "fl[]", value: "format"),
            URLQueryItem(name: "sort[]", value: "downloads desc"),
            URLQueryItem(name: "rows", value: String(pageSize)),
            URLQueryItem(name: "page", value: String(max(1, page))),
            URLQueryItem(name: "output", value: "json")
        ]
        return components?.url
    }

    private static func sanitizedLuceneTerm(_ input: String) -> String {
        let blocked = CharacterSet(charactersIn: "()[]{}\"+-~^\\:!&|/*?")
        return input
            .components(separatedBy: blocked)
            .joined(separator: " ")
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}

// MARK: - Unglue.it OPDS (Creative Commons & public domain)

enum UnglueItOPDS {
    static let host = "https://unglue.it"
    static let popularURL = URL(string: "\(host)/api/opds/epub/?order_by=popular")!

    static func searchURL(_ query: String) -> URL? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/?#")
        guard let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        return URL(string: "\(host)/api/opds/s.\(encoded)/?order_by=popular")
    }

    static func parseFeed(_ data: Data, baseURL: URL) throws -> CatalogPage {
        let document = try XMLDocument(data: data, options: [.nodeLoadExternalEntitiesNever])
        let entries = Epub.nodes(document, "//*[local-name()='entry']")
        let books = entries.compactMap { entry -> OnlineBook? in
            let title = Epub.nodes(entry, ".//*[local-name()='title']").first?.stringValue?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard let title, !title.isEmpty else { return nil }
            let authors = Epub.nodes(entry, ".//*[local-name()='author']/*[local-name()='name']")
                .compactMap { $0.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            let links = Epub.nodes(entry, ".//*[local-name()='link']")

            // Pick best open-access EPUB or PDF acquisition link.
            var bestLink: (score: Int, url: URL, format: String, license: String)?
            for link in links {
                let rel = Epub.attr(link, "rel").lowercased()
                let type = Epub.attr(link, "type").lowercased()
                let href = Epub.attr(link, "href")
                guard rel.contains("acquisition"), !rel.contains("borrow"), !rel.contains("buy"),
                      let url = URL(string: href, relativeTo: baseURL)?.absoluteURL else { continue }
                let rights = ((link as? XMLElement)?.attribute(forName: "dcterms:rights")
                    ?? (link as? XMLElement)?.attribute(forName: "rights"))?.stringValue?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let candidate: (Int, String)?
                if type.contains("epub+zip") {
                    candidate = (rel.contains("open-access") ? 30 : 20, "EPUB")
                } else if type.contains("application/pdf") {
                    candidate = (rel.contains("open-access") ? 15 : 10, "PDF")
                } else {
                    candidate = nil
                }
                if let candidate, bestLink == nil || candidate.0 > bestLink!.score {
                    bestLink = (candidate.0, url, candidate.1, rights.isEmpty ? "Creative Commons" : rights)
                }
            }
            guard let bestLink else { return nil }

            let coverHref = links.first { Epub.attr($0, "rel").lowercased().contains("image/thumbnail") }
                .map { Epub.attr($0, "href") }
                ?? links.first { Epub.attr($0, "rel").lowercased() == "http://opds-spec.org/image" }
                    .map { Epub.attr($0, "href") }
            let coverURL = coverHref.flatMap { URL(string: $0, relativeTo: baseURL)?.absoluteURL }
            let rawID = Epub.nodes(entry, ".//*[local-name()='id']").first?.stringValue?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? title
            let remoteID = rawID.split(separator: "/").last.map(String.init) ?? rawID

            return OnlineBook(
                id: "unglueit:\(remoteID)",
                source: .unglueIt,
                remoteID: remoteID,
                title: title,
                author: authors.joined(separator: ", "),
                format: bestLink.format,
                license: bestLink.license,
                coverURL: coverURL,
                downloadURL: bestLink.url
            )
        }
        let nextHref = Epub.nodes(document, "//*[local-name()='link' and @rel='next']").first
            .map { Epub.attr($0, "href") }
        let next = nextHref.flatMap { URL(string: $0, relativeTo: baseURL)?.absoluteURL }
        return CatalogPage(books: books, next: next)
    }
}

// MARK: - arXiv (open-access science & math PDFs)

enum ArXivAPI {
    static let endpoint = "https://export.arxiv.org/api/query"
    static let pageSize = 20

    static func popularURL(start: Int = 0) -> URL {
        var components = URLComponents(string: endpoint)!
        components.queryItems = [
            URLQueryItem(name: "search_query", value: "all:\"lecture notes\" OR all:textbook"),
            URLQueryItem(name: "sortBy", value: "submittedDate"),
            URLQueryItem(name: "sortOrder", value: "descending"),
            URLQueryItem(name: "start", value: String(max(0, start))),
            URLQueryItem(name: "max_results", value: String(pageSize))
        ]
        return components.url!
    }

    static func searchURL(_ query: String, start: Int = 0) -> URL? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var components = URLComponents(string: endpoint)
        components?.queryItems = [
            URLQueryItem(name: "search_query", value: "all:\(trimmed)"),
            URLQueryItem(name: "sortBy", value: "relevance"),
            URLQueryItem(name: "sortOrder", value: "descending"),
            URLQueryItem(name: "start", value: String(max(0, start))),
            URLQueryItem(name: "max_results", value: String(pageSize))
        ]
        return components?.url
    }

    static func parseFeed(_ data: Data, requestURL: URL) throws -> CatalogPage {
        let document = try XMLDocument(data: data, options: [.nodeLoadExternalEntitiesNever])
        let entries = Epub.nodes(document, "//*[local-name()='entry']")
        let books = entries.compactMap { entry -> OnlineBook? in
            let rawTitle = Epub.nodes(entry, ".//*[local-name()='title']").first?.stringValue ?? ""
            let title = rawTitle.components(separatedBy: .whitespacesAndNewlines)
                .filter { !$0.isEmpty }
                .joined(separator: " ")
            guard !title.isEmpty else { return nil }
            let authors = Epub.nodes(entry, ".//*[local-name()='author']/*[local-name()='name']")
                .compactMap { $0.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            let rawID = Epub.nodes(entry, ".//*[local-name()='id']").first?.stringValue?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let shortID = rawID.components(separatedBy: "/abs/").last ?? rawID
            guard !shortID.isEmpty else { return nil }
            let pdfLink = Epub.nodes(entry, ".//*[local-name()='link']").first {
                Epub.attr($0, "type") == "application/pdf" || Epub.attr($0, "title").lowercased() == "pdf"
            }.map { Epub.attr($0, "href") }
            guard let pdfString = pdfLink, let pdfURL = upgradedHTTPS(pdfString) else { return nil }
            return OnlineBook(
                id: "arxiv:\(shortID)",
                source: .arxiv,
                remoteID: shortID,
                title: title,
                author: authors.joined(separator: ", "),
                format: "PDF",
                license: "Open access",
                coverURL: nil,
                downloadURL: pdfURL
            )
        }
        let total = Int(Epub.nodes(document, "//*[local-name()='totalResults']").first?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "") ?? 0
        let start = Int(Epub.nodes(document, "//*[local-name()='startIndex']").first?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "") ?? 0
        let perPage = Int(Epub.nodes(document, "//*[local-name()='itemsPerPage']").first?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "") ?? pageSize
        var next: URL?
        if start + books.count < total, !books.isEmpty,
           var components = URLComponents(url: requestURL, resolvingAgainstBaseURL: false) {
            var items = components.queryItems ?? []
            items.removeAll { $0.name == "start" }
            items.append(URLQueryItem(name: "start", value: String(start + perPage)))
            components.queryItems = items
            next = components.url
        }
        return CatalogPage(books: books, next: next)
    }

    private static func upgradedHTTPS(_ raw: String) -> URL? {
        guard var components = URLComponents(string: raw) else { return nil }
        if components.scheme == "http" { components.scheme = "https" }
        return components.url
    }
}

// MARK: - Decoding helpers

private enum StringOrArray: Decodable {
    case string(String)
    case array([String])

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let str = try? container.decode(String.self) {
            self = .string(str)
        } else if let arr = try? container.decode([String].self) {
            self = .array(arr)
        } else {
            self = .string("")
        }
    }

    var joined: String {
        switch self {
        case .string(let s): return s.trimmingCharacters(in: .whitespacesAndNewlines)
        case .array(let a): return a.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: ", ")
        }
    }
}

private enum StringOrBool: Decodable {
    case bool(Bool)
    case string(String)

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let b = try? container.decode(Bool.self) {
            self = .bool(b)
        } else if let s = try? container.decode(String.self) {
            self = .string(s)
        } else {
            self = .bool(false)
        }
    }

    var isTrue: Bool {
        switch self {
        case .bool(let b): return b
        case .string(let s): return s.lowercased() == "true" || s == "1"
        }
    }
}

// MARK: - Catalog state + networking

@MainActor
final class OnlineCatalog: ObservableObject {
    enum Phase: Equatable {
        case idle, loading, loaded, failed(String)
        var isLoading: Bool { self == .loading }
        var error: String? { if case let .failed(message) = self { return message }; return nil }
    }
    enum Status: Equatable {
        case idle, working, done, failed(String)
    }

    @Published var query = ""
    @Published var source: CatalogSource = .all
    @Published private(set) var books: [OnlineBook] = []
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var loadingMore = false
    @Published private(set) var canLoadMore = false
    @Published private(set) var status: [String: Status] = [:]
    @Published private(set) var partialWarnings: [String] = []

    private let session: URLSession
    private var nextURL: URL?
    private var searchTask: Task<Void, Never>?
    private var didLoadInitial = false

    init() {
        let configuration = URLSessionConfiguration.default
        configuration.httpAdditionalHeaders = ["User-Agent": "SisyphusReader/1.0 (macOS; open-source ebook reader)"]
        configuration.timeoutIntervalForRequest = 25
        session = URLSession(configuration: configuration)
    }

    func onAppear() {
        guard !didLoadInitial else { return }
        didLoadInitial = true
        searchNow()
    }

    func selectSource(_ next: CatalogSource) {
        guard source != next else { return }
        source = next
        searchNow()
    }

    func searchNow() {
        searchTask?.cancel()
        searchTask = Task { await runSearch() }
    }

    func scheduleSearch() {
        searchTask?.cancel()
        searchTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 420_000_000)
            guard !Task.isCancelled else { return }
            await self?.runSearch()
        }
    }

    func retry() { searchNow() }

    func loadMore() {
        guard source != .all, let url = nextURL, !loadingMore, phase != .loading else { return }
        Task { await loadSingle(source: source, url: url, reset: false) }
    }

    private func runSearch() async {
        partialWarnings = []
        if source == .all {
            await loadAllSources(query: query)
        } else if let url = Self.initialURL(for: source, query: query) {
            await loadSingle(source: source, url: url, reset: true)
        }
    }

    private func loadAllSources(query: String) async {
        phase = .loading
        nextURL = nil
        canLoadMore = false
        let currentQuery = query
        let session = self.session

        let results: [(CatalogSource, Result<[OnlineBook], Error>)] = await withTaskGroup(of: (CatalogSource, Result<[OnlineBook], Error>).self) { group in
            for provider in CatalogSource.providers {
                guard let url = Self.initialURL(for: provider, query: currentQuery) else { continue }
                group.addTask {
                    do {
                        let (data, response) = try await session.data(from: url)
                        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                            throw ReaderError("HTTP \(http.statusCode)")
                        }
                        let page = try Self.parse(provider, data: data, requestURL: url)
                        return (provider, .success(Array(page.books.prefix(12))))
                    } catch {
                        return (provider, .failure(error))
                    }
                }
            }
            var collected: [(CatalogSource, Result<[OnlineBook], Error>)] = []
            for await item in group { collected.append(item) }
            return collected
        }

        guard !Task.isCancelled else { return }
        let ordered = CatalogSource.providers.compactMap { provider in
            results.first { $0.0 == provider }
        }
        var buckets: [[OnlineBook]] = []
        var warnings: [String] = []
        for (provider, result) in ordered {
            switch result {
            case .success(let items):
                if !items.isEmpty { buckets.append(items) }
            case .failure(let error):
                warnings.append("\(provider.badgeName): \(error.localizedDescription)")
            }
        }
        let merged = Self.interleave(buckets)
        partialWarnings = warnings
        if merged.isEmpty && !warnings.isEmpty {
            books = []
            phase = .failed(warnings.joined(separator: " · "))
        } else {
            books = merged
            phase = .loaded
        }
    }

    private func loadSingle(source: CatalogSource, url: URL, reset: Bool) async {
        if reset { phase = .loading } else { loadingMore = true }
        do {
            let (data, response) = try await session.data(from: url)
            try Task.checkCancellation()
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                throw ReaderError("\(source.displayName) returned an error (\(http.statusCode)).")
            }
            let page = try Self.parse(source, data: data, requestURL: url)
            if reset { books = page.books } else { books.append(contentsOf: page.books) }
            nextURL = page.next
            canLoadMore = page.next != nil
            phase = .loaded
        } catch is CancellationError {
            // A newer search superseded this one; leave visible results intact.
        } catch {
            if reset { phase = .failed(error.localizedDescription) }
        }
        loadingMore = false
    }

    nonisolated static func initialURL(for source: CatalogSource, query: String) -> URL? {
        switch source {
        case .all: return nil
        case .gutenberg: return GutenbergOPDS.searchURL(query) ?? GutenbergOPDS.popularURL
        case .openLibrary: return OpenLibraryAPI.searchURL(query) ?? OpenLibraryAPI.popularURL()
        case .internetArchive: return InternetArchiveAPI.searchURL(query) ?? InternetArchiveAPI.popularURL()
        case .unglueIt: return UnglueItOPDS.searchURL(query) ?? UnglueItOPDS.popularURL
        case .arxiv: return ArXivAPI.searchURL(query) ?? ArXivAPI.popularURL()
        }
    }

    nonisolated static func parse(_ source: CatalogSource, data: Data, requestURL: URL) throws -> CatalogPage {
        switch source {
        case .all: return CatalogPage(books: [], next: nil)
        case .gutenberg: return try GutenbergOPDS.parseFeed(data, baseURL: requestURL)
        case .openLibrary: return try OpenLibraryAPI.parseSearch(data, requestURL: requestURL)
        case .internetArchive: return try InternetArchiveAPI.parseSearch(data, requestURL: requestURL)
        case .unglueIt: return try UnglueItOPDS.parseFeed(data, baseURL: requestURL)
        case .arxiv: return try ArXivAPI.parseFeed(data, requestURL: requestURL)
        }
    }

    /// Round-robin merges provider lists so every open source appears near the top.
    nonisolated static func interleave(_ buckets: [[OnlineBook]]) -> [OnlineBook] {
        var result: [OnlineBook] = []
        let maxCount = buckets.map(\.count).max() ?? 0
        for idx in 0..<maxCount {
            for bucket in buckets where idx < bucket.count {
                result.append(bucket[idx])
            }
        }
        return result
    }

    nonisolated static func magicMatches(_ magic: Data, fileExtension ext: String) -> Bool {
        switch ext.lowercased() {
        case "epub": return magic.starts(with: [0x50, 0x4B])
        case "pdf": return magic.starts(with: [0x25, 0x50, 0x44, 0x46])
        case "djvu": return magic.starts(with: [0x41, 0x54, 0x26, 0x54])
        default: return false
        }
    }

    // MARK: Download

    func get(_ book: OnlineBook, library: Library) {
        guard status[book.id] != .working else { return }
        status[book.id] = .working
        Task {
            do {
                let (downloadURL, ext) = try await resolveDownload(for: book)
                let (temporary, response) = try await session.download(from: downloadURL)
                if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                    throw ReaderError("The download failed (HTTP \(http.statusCode)).")
                }
                let magic = try Self.firstBytes(of: temporary, count: 4)
                guard Self.magicMatches(magic, fileExtension: ext) else {
                    throw ReaderError("The source returned an invalid or non-\(ext.uppercased()) file.")
                }
                let safeName = book.id.map { ($0.isLetter || $0.isNumber || $0 == "-") ? $0 : "-" }
                let destination = FileManager.default.temporaryDirectory
                    .appendingPathComponent("sisyphus-\(String(safeName.prefix(48)))-\(UUID().uuidString).\(ext)")
                try? FileManager.default.removeItem(at: destination)
                try FileManager.default.moveItem(at: temporary, to: destination)
                status[book.id] = .done
                library.ingest([destination])
            } catch is CancellationError {
                status[book.id] = .idle
            } catch {
                status[book.id] = .failed(error.localizedDescription)
            }
        }
    }

    private func resolveDownload(for book: OnlineBook) async throws -> (URL, String) {
        switch book.source {
        case .gutenberg:
            guard let id = Int(book.remoteID) else { throw ReaderError("Invalid Project Gutenberg ID.") }
            let detail = URL(string: "\(GutenbergOPDS.host)/ebooks/\(id).opds")!
            if let (data, _) = try? await session.data(from: detail),
               let url = GutenbergOPDS.bestEPUBURL(data, baseURL: detail) {
                return (url, "epub")
            }
            return (URL(string: "\(GutenbergOPDS.host)/ebooks/\(id).epub3.images")!, "epub")

        case .openLibrary, .internetArchive:
            let candidates = book.iaIdentifiers.isEmpty ? [book.remoteID] : book.iaIdentifiers
            for identifier in candidates {
                guard let metaURL = InternetArchiveAPI.metadataURL(for: identifier),
                      let (data, response) = try? await session.data(from: metaURL),
                      (response as? HTTPURLResponse).map({ (200...299).contains($0.statusCode) }) ?? true,
                      let resolved = InternetArchiveAPI.bestDownload(fromMetadata: data, identifier: identifier) else {
                    continue
                }
                return resolved
            }
            throw ReaderError("No open, DRM-free EPUB, PDF, or DjVu file was found for this item.")

        case .unglueIt:
            guard let url = book.downloadURL else { throw ReaderError("Missing Unglue.it download link.") }
            let ext = book.format.lowercased().contains("pdf") ? "pdf" : "epub"
            return (url, ext)

        case .arxiv:
            guard let url = book.downloadURL else { throw ReaderError("Missing arXiv PDF link.") }
            return (url, "pdf")

        case .all:
            throw ReaderError("Unknown catalog source.")
        }
    }

    private static func firstBytes(of url: URL, count: Int) throws -> Data {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        return try handle.read(upToCount: count) ?? Data()
    }
}

// MARK: - Sidebar source selector

struct DiscoverSidebarInfo: View {
    @ObservedObject var catalog: OnlineCatalog
    let theme: ReadingTheme

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("OPEN SOURCES").font(.caption2.weight(.semibold)).tracking(1.6).foregroundStyle(.secondary).padding(.bottom, 4)
            ForEach(CatalogSource.allCases) { item in
                Button { catalog.selectSource(item) } label: {
                    HStack(spacing: 8) {
                        Image(systemName: item.iconName).frame(width: 18)
                        Text(item.displayName).lineLimit(1)
                        Spacer()
                    }
                    .font(.callout)
                    .padding(.horizontal, 9).padding(.vertical, 5)
                    .background(catalog.source == item ? theme.accent.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 6))
                }.buttonStyle(.plain)
            }
            Divider().padding(.vertical, 6)
            Text(catalog.source.description)
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let home = catalog.source.homeURL {
                Link(destination: home) {
                    Label(home.host ?? catalog.source.displayName, systemImage: "arrow.up.right").font(.caption)
                }.padding(.top, 2)
            }
        }
    }
}

// MARK: - Discover pane

struct DiscoverView: View {
    @ObservedObject var catalog: OnlineCatalog
    @ObservedObject var library: Library
    let theme: ReadingTheme

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            header
            Divider()
            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear { catalog.onAppear() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Discover").font(.system(size: 38, design: .serif))
                Spacer()
                Text("\(catalog.source.displayName) · \(catalog.source.licenseSummary)")
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search title, author, or topic — e.g. relativity", text: $catalog.query)
                    .textFieldStyle(.plain)
                    .onSubmit { catalog.searchNow() }
                if catalog.phase.isLoading {
                    ProgressView().controlSize(.small)
                }
                if !catalog.query.isEmpty {
                    Button { catalog.query = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }.buttonStyle(.plain).accessibilityLabel("Clear search")
                }
            }
            .padding(11)
            .frame(maxWidth: 520)
            .background(theme.ink.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
            .onChange(of: catalog.query) { _, _ in catalog.scheduleSearch() }
        }
    }

    @ViewBuilder private var content: some View {
        if catalog.books.isEmpty && catalog.phase.isLoading {
            VStack(spacing: 14) {
                Spacer()
                ProgressView().controlSize(.large)
                Text("Searching open catalogs…").font(.system(size: 22, design: .serif)).foregroundStyle(.secondary)
                Spacer()
            }.frame(maxWidth: .infinity)
        } else if catalog.books.isEmpty, let message = catalog.phase.error {
            VStack(spacing: 14) {
                Spacer()
                Image(systemName: "wifi.exclamationmark").font(.system(size: 44, weight: .thin)).foregroundStyle(theme.accent)
                Text("Couldn’t load books").font(.system(size: 27, design: .serif))
                Text(message).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Button("Try Again") { catalog.retry() }.controlSize(.large)
                Spacer()
            }.frame(maxWidth: .infinity).padding(.horizontal, 40)
        } else if catalog.books.isEmpty {
            VStack(spacing: 12) {
                Spacer()
                Image(systemName: "books.vertical").font(.system(size: 46, weight: .thin)).foregroundStyle(theme.accent)
                Text("No books match that search").font(.system(size: 27, design: .serif))
                Text("Try another title, author, or open source from the sidebar.").foregroundStyle(.secondary)
                Button("Show featured books") { catalog.query = ""; catalog.searchNow() }.controlSize(.large)
                Spacer()
            }.frame(maxWidth: .infinity)
        } else {
            if !catalog.partialWarnings.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "info.circle").foregroundStyle(.secondary)
                    Text("Some sources didn’t respond: \(catalog.partialWarnings.joined(separator: " · "))")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    Spacer()
                }
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(theme.ink.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
            } else if let message = catalog.phase.error {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text(message).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    Spacer()
                    Button("Retry") { catalog.retry() }.font(.caption)
                }
                .padding(10)
                .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            }
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 160, maximum: 220), spacing: 22)], alignment: .leading, spacing: 22) {
                    ForEach(catalog.books) { book in
                        OnlineBookCard(
                            book: book,
                            showSourceBadge: catalog.source == .all,
                            theme: theme,
                            status: catalog.status[book.id] ?? .idle,
                            onGet: { catalog.get(book, library: library) }
                        )
                    }
                }
                .padding(.vertical, 4)
                if catalog.canLoadMore {
                    Button { catalog.loadMore() } label: {
                        HStack(spacing: 8) {
                            if catalog.loadingMore { ProgressView().controlSize(.small) }
                            Text(catalog.loadingMore ? "Loading…" : "Load more books")
                        }.frame(maxWidth: .infinity).padding(.vertical, 8)
                    }
                    .buttonStyle(.bordered).padding(.top, 6)
                }
            }
        }
    }
}

// MARK: - Result card

private struct OnlineBookCard: View {
    let book: OnlineBook
    let showSourceBadge: Bool
    let theme: ReadingTheme
    let status: OnlineCatalog.Status
    let onGet: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .top) {
                Group {
                    if let coverURL = book.coverURL {
                        AsyncImage(url: coverURL) { phase in
                            switch phase {
                            case .success(let image):
                                image.resizable().aspectRatio(contentMode: .fill)
                            case .failure:
                                coverPlaceholder
                            default:
                                ZStack {
                                    book.source.cardColor.opacity(0.14)
                                    ProgressView().controlSize(.small)
                                }
                            }
                        }
                    } else {
                        coverPlaceholder
                    }
                }
                .frame(height: 200).frame(maxWidth: .infinity)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 6))

                HStack {
                    Text(book.format).font(.caption2.monospaced()).tracking(1.2)
                        .foregroundStyle(.white).padding(.horizontal, 6).padding(.vertical, 3)
                        .background(.black.opacity(0.48), in: RoundedRectangle(cornerRadius: 4))
                    Spacer()
                    if showSourceBadge {
                        Text(book.source.badgeName).font(.caption2.weight(.medium))
                            .foregroundStyle(.white).padding(.horizontal, 6).padding(.vertical, 3)
                            .background(.black.opacity(0.48), in: RoundedRectangle(cornerRadius: 4))
                    }
                }
                .padding(8)
                .allowsHitTesting(false)
            }

            Text(book.title).font(.headline).lineLimit(2)
                .frame(minHeight: 38, alignment: .topLeading)
            Text(book.author.isEmpty ? book.source.displayName : book.author)
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)

            HStack(spacing: 6) {
                Image(systemName: book.source.iconName).font(.caption2)
                Text(book.license).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                action
            }
            if case .failed(let message) = status {
                Text(message).font(.caption2).foregroundStyle(.red).lineLimit(3)
            }
        }
    }

    @ViewBuilder private var action: some View {
        switch status {
        case .idle:
            Button(action: onGet) {
                Label("Get", systemImage: "arrow.down.to.line").font(.caption.weight(.semibold))
            }
            .buttonStyle(.borderedProminent).tint(book.source.cardColor).controlSize(.small)
        case .working:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Getting").font(.caption2).foregroundStyle(.secondary)
            }
        case .done:
            Label("Added", systemImage: "checkmark.circle.fill")
                .font(.caption.weight(.semibold)).foregroundStyle(.green)
        case .failed:
            Button(action: onGet) {
                Label("Retry", systemImage: "arrow.clockwise").font(.caption.weight(.semibold))
            }.buttonStyle(.bordered).tint(theme.accent).controlSize(.small)
        }
    }

    private var coverPlaceholder: some View {
        ZStack {
            LinearGradient(colors: [book.source.cardColor.opacity(0.84), book.source.cardColor], startPoint: .top, endPoint: .bottom)
            VStack(spacing: 8) {
                Image(systemName: book.source.iconName).font(.title3).foregroundStyle(.white.opacity(0.85))
                Text(book.title).font(.caption.weight(.semibold)).foregroundStyle(.white)
                    .multilineTextAlignment(.center).lineLimit(4).padding(.horizontal, 10)
            }
        }
    }
}
