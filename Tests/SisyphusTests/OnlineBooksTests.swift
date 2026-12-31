import Foundation
import Testing
@testable import Sisyphus

struct OnlineBooksTests {
    private let feed = """
    <?xml version="1.0" encoding="utf-8"?>
    <feed xmlns="http://www.w3.org/2005/Atom" xmlns:opds="http://opds-spec.org/2010/catalog">
      <title>Popular books</title>
      <link rel="next" title="Next" href="/ebooks/search.opds/?sort_order=downloads&amp;start_index=26"/>
      <entry>
        <id>https://www.gutenberg.org/ebooks/1342.opds</id>
        <title>Pride and Prejudice</title>
        <content type="text">Jane Austen</content>
        <link type="application/atom+xml;profile=opds-catalog" rel="subsection" href="/ebooks/1342.opds"/>
        <link rel="http://opds-spec.org/image/thumbnail" type="image/jpeg" href="https://example.com/thumb.jpg"/>
      </entry>
      <entry>
        <id>https://www.gutenberg.org/ebooks/11.opds</id>
        <title>Alice&apos;s Adventures in Wonderland</title>
        <author><name>Lewis Carroll</name></author>
        <link type="application/atom+xml;profile=opds-catalog" rel="subsection" href="/ebooks/11.opds"/>
      </entry>
    </feed>
    """

    private let detail = """
    <?xml version="1.0" encoding="utf-8"?>
    <feed xmlns="http://www.w3.org/2005/Atom">
      <entry>
        <link rel="http://opds-spec.org/acquisition" type="application/epub+zip" href="https://www.gutenberg.org/ebooks/1342.epub.noimages"/>
        <link rel="http://opds-spec.org/acquisition" type="application/epub+zip" href="https://www.gutenberg.org/ebooks/1342.epub.images"/>
        <link rel="http://opds-spec.org/acquisition" type="application/epub+zip" href="https://www.gutenberg.org/ebooks/1342.epub3.images"/>
        <link rel="http://opds-spec.org/acquisition" type="application/x-mobipocket-ebook" href="https://www.gutenberg.org/ebooks/1342.kf8.images"/>
      </entry>
    </feed>
    """

    @Test func parsesOPDSFeedEntriesAuthorsCoversAndNextPage() throws {
        let data = try #require(feed.data(using: .utf8))
        let result = try GutenbergOPDS.parseFeed(data, baseURL: GutenbergOPDS.popularURL)

        #expect(result.books.count == 2)
        let first = result.books[0]
        #expect(first.id == "gutenberg:1342")
        #expect(first.source == .gutenberg)
        #expect(first.remoteID == "1342")
        #expect(first.title == "Pride and Prejudice")
        #expect(first.author == "Jane Austen")
        #expect(first.license == "Public domain")
        #expect(first.coverURL?.absoluteString == "https://www.gutenberg.org/cache/epub/1342/pg1342.cover.medium.jpg")

        let second = result.books[1]
        #expect(second.id == "gutenberg:11")
        #expect(second.title == "Alice's Adventures in Wonderland")
        #expect(second.author == "Lewis Carroll")

        #expect(result.next?.absoluteString == "https://www.gutenberg.org/ebooks/search.opds/?sort_order=downloads&start_index=26")
    }

    @Test func picksImageRichEPUB3AcquisitionLink() throws {
        let data = try #require(detail.data(using: .utf8))
        let base = URL(string: "https://www.gutenberg.org/ebooks/1342.opds")!
        let url = GutenbergOPDS.bestEPUBURL(data, baseURL: base)
        #expect(url?.absoluteString == "https://www.gutenberg.org/ebooks/1342.epub3.images")
    }

    @Test func searchURLIsEncodedAndPopularFeedIsStable() {
        let url = GutenbergOPDS.searchURL("sherlock holmes")
        #expect(url?.host == "www.gutenberg.org")
        #expect(url?.path == "/ebooks/search.opds")
        let components = URLComponents(url: url!, resolvingAgainstBaseURL: false)
        #expect(components?.queryItems?.first(where: { $0.name == "query" })?.value == "sherlock holmes")
        #expect(GutenbergOPDS.searchURL("   ") == nil)
        #expect(GutenbergOPDS.popularURL.absoluteString.contains("sort_order=downloads"))
    }

    @Test func openLibraryKeepsOnlyPublicNonAudioScans() throws {
        let json = """
        {
          "numFound": 5,
          "start": 0,
          "docs": [
            {
              "key": "/works/OL1W",
              "title": "Public Novel",
              "author_name": ["Author A", "Author B"],
              "cover_i": 12345,
              "ia": ["audio_librivox", "publicnovel00auth"],
              "public_scan_b": true,
              "ebook_access": "public"
            },
            {
              "key": "/works/OL2W",
              "title": "Borrow Only",
              "ia": ["borrowonly00"],
              "public_scan_b": false,
              "ebook_access": "borrowable"
            },
            {
              "key": "/works/OL3W",
              "title": "Audio Only",
              "ia": ["something_librivox"],
              "public_scan_b": true,
              "ebook_access": "public"
            }
          ]
        }
        """
        let req = OpenLibraryAPI.searchURL("novel")!
        let page = try OpenLibraryAPI.parseSearch(Data(json.utf8), requestURL: req)
        #expect(page.books.count == 1)
        let book = page.books[0]
        #expect(book.id == "openlibrary:OL1W")
        #expect(book.author == "Author A, Author B")
        #expect(book.iaIdentifiers == ["publicnovel00auth"])
        #expect(book.coverURL?.absoluteString == "https://covers.openlibrary.org/b/id/12345-M.jpg")
        #expect(page.next != nil)
    }

    @Test func internetArchiveFiltersOpenItemsAndPicksBestUnencryptedFile() throws {
        let url = try #require(InternetArchiveAPI.searchURL("sherlock \"holmes\""))
        let q = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "q" })?.value)
        #expect(q.contains("-collection:inlibrary"))
        #expect(q.contains("-collection:printdisabled"))
        #expect(q.contains("-access-restricted-item:true"))
        #expect(!q.contains("\""))

        let searchJSON = """
        {
          "response": {
            "numFound": 2,
            "start": 0,
            "docs": [
              {
                "identifier": "item-one",
                "title": "Item One",
                "creator": ["Jane Doe", "John Roe"],
                "licenseurl": "https://creativecommons.org/licenses/by-sa/4.0/",
                "format": ["Text PDF", "EPUB"]
              },
              {
                "identifier": "item-two",
                "title": "Item Two",
                "creator": "Solo Author",
                "licenseurl": "https://creativecommons.org/publicdomain/mark/1.0/",
                "format": ["DjVu"]
              }
            ]
          }
        }
        """
        let page = try InternetArchiveAPI.parseSearch(Data(searchJSON.utf8), requestURL: url)
        #expect(page.books.count == 2)
        #expect(page.books[0].format == "EPUB")
        #expect(page.books[0].license == "CC BY-SA 4.0")
        #expect(page.books[0].author == "Jane Doe, John Roe")
        #expect(page.books[1].format == "DjVu")
        #expect(page.books[1].license == "Public domain")

        let metaJSON = """
        {
          "metadata": { "access-restricted-item": "false" },
          "files": [
            { "name": "book_encrypted.epub", "format": "EPUB" },
            { "name": "book_private.epub", "format": "EPUB", "private": "true" },
            { "name": "book.pdf", "format": "Text PDF" },
            { "name": "book.epub", "format": "EPUB" }
          ]
        }
        """
        let best = try #require(InternetArchiveAPI.bestDownload(fromMetadata: Data(metaJSON.utf8), identifier: "item-one"))
        #expect(best.ext == "epub")
        #expect(best.url.absoluteString == "https://archive.org/download/item-one/book.epub")

        let restrictedJSON = """
        {
          "metadata": { "access-restricted-item": true },
          "files": [{ "name": "book.epub", "format": "EPUB" }]
        }
        """
        #expect(InternetArchiveAPI.bestDownload(fromMetadata: Data(restrictedJSON.utf8), identifier: "locked") == nil)
    }

    @Test func unglueItParsesOpenAccessLinksLicensesAndSearchURL() throws {
        let search = try #require(UnglueItOPDS.searchURL("alice wonderland"))
        #expect(search.absoluteString.contains("/api/opds/s.alice%20wonderland/"))

        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <feed xmlns="http://www.w3.org/2005/Atom" xmlns:dcterms="http://purl.org/dc/terms/">
          <entry>
            <title>Open Book</title>
            <id>https://unglue.it/api/id/work/76348/</id>
            <author><name>Lauren Pressley</name></author>
            <link dcterms:rights="CC BY-SA" href="https://unglue.it/download_ebook/249663/?feed=opds" rel="http://opds-spec.org/acquisition/open-access" type="application/epub+zip"/>
            <link href="https://files.unglue.it/thumb.jpg" rel="http://opds-spec.org/image/thumbnail" type="image/jpeg"/>
          </entry>
          <entry>
            <title>Commercial Only</title>
            <id>https://unglue.it/api/id/work/999/</id>
            <link href="https://example.com/buy" rel="http://opds-spec.org/acquisition/buy" type="application/epub+zip"/>
          </entry>
        </feed>
        """
        let page = try UnglueItOPDS.parseFeed(Data(xml.utf8), baseURL: UnglueItOPDS.popularURL)
        #expect(page.books.count == 1)
        let book = page.books[0]
        #expect(book.id == "unglueit:76348")
        #expect(book.license == "CC BY-SA")
        #expect(book.format == "EPUB")
        #expect(book.downloadURL?.absoluteString == "https://unglue.it/download_ebook/249663/?feed=opds")
        #expect(book.coverURL?.absoluteString == "https://files.unglue.it/thumb.jpg")
    }

    @Test func arXivParsesAtomFeedAndUpgradesPDFToHTTPS() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <feed xmlns="http://www.w3.org/2005/Atom" xmlns:opensearch="http://a9.com/-/spec/opensearch/1.1/">
          <opensearch:totalResults>40</opensearch:totalResults>
          <opensearch:startIndex>0</opensearch:startIndex>
          <opensearch:itemsPerPage>20</opensearch:itemsPerPage>
          <entry>
            <id>http://arxiv.org/abs/1802.08117v2</id>
            <title>Topological spaces\n  of persistence modules</title>
            <author><name>Alice Smith</name></author>
            <author><name>Bob Jones</name></author>
            <link href="http://arxiv.org/pdf/1802.08117v2" rel="related" type="application/pdf" title="pdf"/>
          </entry>
        </feed>
        """
        let req = ArXivAPI.searchURL("topology")!
        let page = try ArXivAPI.parseFeed(Data(xml.utf8), requestURL: req)
        #expect(page.books.count == 1)
        let book = page.books[0]
        #expect(book.id == "arxiv:1802.08117v2")
        #expect(book.title == "Topological spaces of persistence modules")
        #expect(book.author == "Alice Smith, Bob Jones")
        #expect(book.format == "PDF")
        #expect(book.license == "Open access")
        #expect(book.downloadURL?.absoluteString == "https://arxiv.org/pdf/1802.08117v2")
        #expect(page.next?.absoluteString.contains("start=20") == true)
    }

    @Test func interleavesSourcesAndValidatesDownloadMagicBytes() {
        let a1 = OnlineBook(id: "g:1", source: .gutenberg, title: "G1", author: "")
        let a2 = OnlineBook(id: "g:2", source: .gutenberg, title: "G2", author: "")
        let b1 = OnlineBook(id: "a:1", source: .arxiv, title: "A1", author: "")
        let merged = OnlineCatalog.interleave([[a1, a2], [b1]])
        #expect(merged.map(\.id) == ["g:1", "a:1", "g:2"])

        #expect(OnlineCatalog.magicMatches(Data([0x50, 0x4B, 0x03, 0x04]), fileExtension: "epub"))
        #expect(OnlineCatalog.magicMatches(Data("%PDF".utf8), fileExtension: "pdf"))
        #expect(OnlineCatalog.magicMatches(Data("AT&T".utf8), fileExtension: "djvu"))
        #expect(!OnlineCatalog.magicMatches(Data("<htm".utf8), fileExtension: "pdf"))
        #expect(!OnlineCatalog.magicMatches(Data("<htm".utf8), fileExtension: "epub"))
    }
}
