import SwiftUI
import AppKit
import WebKit
import UniformTypeIdentifiers

// MARK: - Comic Book Reader (CBR / CBZ)

private enum ComicImageCache {
    private static let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 24
        return cache
    }()

    static func image(at url: URL) -> NSImage? {
        let key = url.path as NSString
        if let cached = cache.object(forKey: key) { return cached }
        guard let image = NSImage(contentsOf: url) else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }

    static func prefetch(_ urls: [URL]) {
        for url in urls {
            let key = url.path as NSString
            if cache.object(forKey: key) != nil { continue }
            Task.detached(priority: .utility) {
                guard let image = NSImage(contentsOf: url) else { return }
                cache.setObject(image, forKey: key)
            }
        }
    }
}

struct ComicReader: View {
    let theme: ReadingTheme
    let book: Book
    let library: Library
    let spread: Bool
    let rtl: Bool
    let fitWidth: Bool
    let zoom: Int
    let onStep: (Int) -> Void

    private var scale: CGFloat {
        CGFloat(min(3.0, max(0.5, 1.0 + Double(zoom) * 0.2)))
    }

    private var visibleIndices: [Int] {
        guard !book.chapters.isEmpty else { return [] }
        let current = min(max(0, book.place.section), book.chapters.count - 1)
        guard spread else { return [current] }
        // Keep cover (0) solo, then pair (1,2), (3,4), ...
        let pair = ComicReader.spreadPair(current: current, count: book.chapters.count)
        return rtl && pair.count > 1 ? pair.reversed() : pair
    }

    /// Pages shown for `current` in two-page mode, in ascending index order.
    /// Cover (0) is solo; remaining pages pair as (1,2), (3,4), ...; when the total
    /// count is even the final odd index is an unpaired page returned on its own.
    static func spreadPair(current: Int, count: Int) -> [Int] {
        guard count > 0 else { return [] }
        let c = min(max(0, current), count - 1)
        if c == 0 { return [0] }
        let left = c % 2 == 1 ? c : c - 1
        let right = left + 1
        return right < count ? [left, right] : [left]
    }

    private func pageURL(_ index: Int) -> URL {
        library.folder(book.id).appendingPathComponent(book.chapters[index].path)
    }

    var body: some View {
        GeometryReader { geo in
            let viewportW = max(1, geo.size.width)
            let viewportH = max(1, geo.size.height)
            let indices = visibleIndices
            let images = indices.compactMap { ComicImageCache.image(at: pageURL($0)) }

            ZStack {
                theme.paper.ignoresSafeArea()
                if images.isEmpty {
                    Text("Unable to load page image.").foregroundStyle(.secondary)
                } else {
                    ScrollView([.vertical, .horizontal], showsIndicators: fitWidth || zoom != 0) {
                        HStack(spacing: spread && images.count > 1 ? 6 : 0) {
                            ForEach(Array(images.enumerated()), id: \.offset) { _, image in
                                let size = renderedSize(for: image, pageCount: images.count, viewportW: viewportW, viewportH: viewportH)
                                Image(nsImage: image)
                                    .resizable()
                                    .interpolation(.high)
                                    .frame(width: size.width, height: size.height)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .frame(minWidth: viewportW, minHeight: viewportH, alignment: fitWidth ? .top : .center)
                    }
                }

                // Subtle edge tap zones for effortless page turning.
                HStack(spacing: 0) {
                    Color.clear
                        .contentShape(Rectangle())
                        .frame(width: viewportW * 0.22)
                        .onTapGesture {
                            let direction = rtl ? 1 : -1
                            if ComicReader.canStep(from: book.place.section, by: direction, count: book.count, spread: spread) {
                                onStep(direction)
                            }
                        }
                    Spacer(minLength: 0)
                    Color.clear
                        .contentShape(Rectangle())
                        .frame(width: viewportW * 0.22)
                        .onTapGesture {
                            let direction = rtl ? -1 : 1
                            if ComicReader.canStep(from: book.place.section, by: direction, count: book.count, spread: spread) {
                                onStep(direction)
                            }
                        }
                }
            }
            .onAppear { prefetchAround(book.place.section) }
            .onChange(of: book.place.section) { _, next in prefetchAround(next) }
        }
    }

    private func renderedSize(for image: NSImage, pageCount: Int, viewportW: CGFloat, viewportH: CGFloat) -> CGSize {
        let imgW = max(1, image.size.width)
        let imgH = max(1, image.size.height)
        let horizPadding: CGFloat = 32 + (pageCount > 1 ? 6 : 0)
        let availW = max(100, (viewportW - horizPadding) / CGFloat(pageCount))
        let availH = max(100, viewportH - 24)
        let aspect = imgW / imgH

        if fitWidth {
            let w = availW * scale
            return CGSize(width: w, height: w / aspect)
        } else {
            let fitScale = min(availW / imgW, availH / imgH)
            return CGSize(width: imgW * fitScale * scale, height: imgH * fitScale * scale)
        }
    }

    private func prefetchAround(_ section: Int) {
        var targets: [URL] = []
        for delta in -1...3 {
            let idx = section + delta
            if book.chapters.indices.contains(idx) {
                targets.append(pageURL(idx))
            }
        }
        ComicImageCache.prefetch(targets)
    }

    static func stepTarget(from section: Int, by delta: Int, count: Int, spread: Bool) -> Int {
        guard count > 0 else { return 0 }
        let clamped = min(max(0, section), count - 1)
        if !spread {
            return min(max(0, clamped + delta), count - 1)
        }
        // Keep cover (0) solo, then spreads (1,2), (3,4), ...
        let anchor = clamped == 0 ? 0 : (clamped % 2 == 1 ? clamped : clamped - 1)
        if delta > 0 {
            let next = anchor == 0 ? 1 : anchor + 2
            return next < count ? next : anchor
        } else {
            if anchor <= 1 { return 0 }
            return max(0, anchor - 2)
        }
    }

    static func canStep(from section: Int, by delta: Int, count: Int, spread: Bool) -> Bool {
        guard count > 0 else { return false }
        let clamped = min(max(0, section), count - 1)
        let currentAnchor = (!spread || clamped == 0) ? clamped : (clamped % 2 == 1 ? clamped : clamped - 1)
        return stepTarget(from: section, by: delta, count: count, spread: spread) != currentAnchor
    }

    static func pageLabel(section: Int, count: Int, spread: Bool) -> String {
        guard count > 0 else { return "Page 0 of 0" }
        let current = min(max(0, section), count - 1)
        guard spread else { return "Page \(current + 1) of \(count)" }
        let pair = spreadPair(current: current, count: count)
        if pair.count == 2 {
            return "Pages \(pair[0] + 1)–\(pair[1] + 1) of \(count)"
        }
        return "Page \(pair[0] + 1) of \(count)"
    }
}

// MARK: - DjVu Reader (Offline via bundled djvu.js)

private final class DjVuFiles: NSObject, WKURLSchemeHandler {
    let bookURL: URL
    let viewerHTML: Data

    init(bookURL: URL, viewerHTML: Data) {
        self.bookURL = bookURL
        self.viewerHTML = viewerHTML
    }

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url, url.scheme == "djvu", url.host == "local" else {
            task.didFailWithError(URLError(.badURL))
            return
        }
        do {
            let data: Data
            let mime: String
            switch url.path {
            case "/viewer.html":
                data = viewerHTML
                mime = "text/html"
            case "/djvu.js":
                guard let jsURL = Bundle.main.url(forResource: "djvu", withExtension: "js") else {
                    throw ReaderError("Bundled djvu.js could not be found in the app resources.")
                }
                data = try Data(contentsOf: jsURL, options: .mappedIfSafe)
                mime = "application/javascript"
            case "/book.djvu":
                data = try Data(contentsOf: bookURL, options: .mappedIfSafe)
                mime = "image/vnd.djvu"
            default:
                throw URLError(.fileDoesNotExist)
            }
            task.didReceive(URLResponse(url: url, mimeType: mime, expectedContentLength: data.count, textEncodingName: mime == "text/html" || mime == "application/javascript" ? "utf-8" : nil))
            task.didReceive(data)
            task.didFinish()
        } catch {
            task.didFailWithError(error)
        }
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
}

struct DjVuReader: NSViewRepresentable {
    let theme: ReadingTheme
    let book: Book
    let library: Library
    let jump: UUID
    let zoom: Int
    let find: FindRequest
    let feedback: (String) -> Void

    private static func hex(_ color: Color) -> String {
        let ns = NSColor(color).usingColorSpace(.sRGB)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
        ns?.getRed(&r, green: &g, blue: &b, alpha: nil)
        return String(format: "#%02X%02X%02X", Int(round(r * 255)), Int(round(g * 255)), Int(round(b * 255)))
    }

    private static func canvasFilter(for theme: ReadingTheme) -> String {
        switch theme {
        case .parchment: return "sepia(0.14) brightness(0.96)"
        case .sepia: return "sepia(0.32) brightness(0.95)"
        case .dark: return "invert(0.88) hue-rotate(180deg) contrast(0.94)"
        case .solarized: return "invert(0.86) hue-rotate(185deg) sepia(0.18) brightness(0.92)"
        case .midnight: return "invert(0.92) hue-rotate(180deg) contrast(0.95)"
        case .highContrast: return "invert(0.96) contrast(1.25)"
        case .custom: return theme.scheme == .dark ? "invert(0.88) hue-rotate(180deg)" : "none"
        }
    }

    private static func viewerHTML(theme: ReadingTheme, initialPage: Int, initialOffset: Double) -> Data {
        let page = hex(theme.paper)
        let ink = hex(theme.ink)
        let filter = canvasFilter(for: theme)
        let html = """
        <!doctype html>
        <html>
        <head>
        <meta charset="utf-8">
        <style>
          html, body {
            margin: 0; padding: 0;
            background: \(page); color: \(ink);
            font-family: -apple-system, BlinkMacSystemFont, sans-serif;
            min-height: 100vh;
          }
          #wrap {
            display: flex; flex-direction: column; align-items: center;
            padding: 18px 16px 40px;
            box-sizing: border-box;
          }
          #status {
            padding: 40px 20px; font-size: 14px; opacity: 0.75; text-align: center;
          }
          canvas {
            display: none;
            box-shadow: 0 2px 14px rgba(0,0,0,0.22);
            border-radius: 2px;
            background: #fff;
            filter: \(filter);
            max-width: none;
          }
        </style>
        </head>
        <body>
        <div id="wrap">
          <div id="status">Loading DjVu document…</div>
          <canvas id="page"></canvas>
        </div>
        <script src="/djvu.js"></script>
        <script>
          let doc = null;
          let pageCount = 0;
          let currentPage = \(initialPage + 1);
          let pendingOffset = \(initialOffset);
          let zoomFactor = 1.0;
          let renderSeq = 0;
          const cache = new Map();
          const canvas = document.getElementById('page');
          const statusEl = document.getElementById('status');

          function post(msg) {
            if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.djvu) {
              window.webkit.messageHandlers.djvu.postMessage(msg);
            }
          }

          function applyTheme(bg, fg, flt) {
            document.documentElement.style.background = bg;
            document.body.style.background = bg;
            document.body.style.color = fg;
            canvas.style.filter = flt;
          }

          function setZoom(z) {
            zoomFactor = Math.max(0.5, Math.min(3.5, z));
            layoutCanvas();
          }

          function layoutCanvas() {
            if (!canvas.width || !canvas.height) return;
            const availW = Math.max(200, window.innerWidth - 36);
            const targetW = availW * zoomFactor;
            const targetH = targetW * (canvas.height / canvas.width);
            canvas.style.width = targetW + 'px';
            canvas.style.height = targetH + 'px';
          }

          window.addEventListener('resize', layoutCanvas);

          let scrollTick = false;
          window.addEventListener('scroll', () => {
            if (scrollTick || !doc) return;
            scrollTick = true;
            requestAnimationFrame(() => {
              const max = Math.max(1, document.documentElement.scrollHeight - window.innerHeight);
              post({ type: 'scroll', page: currentPage - 1, offset: Math.max(0, Math.min(1, window.scrollY / max)) });
              scrollTick = false;
            });
          });

          async function renderPage(num, restoreOffset) {
            if (!doc) return;
            const target = Math.max(1, Math.min(pageCount, num));
            currentPage = target;
            const seq = ++renderSeq;
            try {
              let imgData = cache.get(target);
              if (!imgData) {
                if (canvas.style.display === 'none') statusEl.textContent = 'Rendering page ' + target + '…';
                await new Promise(r => setTimeout(r, 0));
                if (seq !== renderSeq) return;
                const page = await doc.getPage(target);
                imgData = page.getImageData();
                cache.set(target, imgData);
                if (cache.size > 5) {
                  const oldest = cache.keys().next().value;
                  cache.delete(oldest);
                }
              }
              if (seq !== renderSeq) return;
              canvas.width = imgData.width;
              canvas.height = imgData.height;
              canvas.getContext('2d').putImageData(imgData, 0, 0);
              canvas.style.display = 'block';
              statusEl.style.display = 'none';
              layoutCanvas();
              if (typeof restoreOffset === 'number') {
                const max = Math.max(0, document.documentElement.scrollHeight - window.innerHeight);
                window.scrollTo(0, Math.max(0, Math.min(1, restoreOffset)) * max);
              } else {
                window.scrollTo(0, 0);
              }
              post({ type: 'rendered', page: target - 1 });
            } catch (err) {
              statusEl.style.display = 'block';
              statusEl.textContent = 'Could not render page ' + target + ': ' + (err && err.message ? err.message : err);
              post({ type: 'error', message: String(err && err.message ? err.message : err) });
            }
          }

          async function findText(query) {
            if (!doc || !query) { post({ type: 'find', found: false }); return; }
            const needle = query.toLowerCase();
            for (let step = 1; step <= pageCount; step++) {
              const p = ((currentPage - 1 + step) % pageCount) + 1;
              try {
                const page = await doc.getPage(p);
                const txt = (page.getText() || '').toLowerCase();
                if (txt.includes(needle)) {
                  await renderPage(p, 0);
                  post({ type: 'find', found: true, page: p - 1 });
                  return;
                }
              } catch (_) {}
            }
            post({ type: 'find', found: false });
          }

          (async () => {
            try {
              if (typeof DjVu === 'undefined' || !DjVu.Document) {
                throw new Error('DjVu decoder library failed to load.');
              }
              const res = await fetch('/book.djvu');
              if (!res.ok) throw new Error('Could not read local DjVu file.');
              const buf = await res.arrayBuffer();
              doc = new DjVu.Document(buf);
              pageCount = doc.getPagesQuantity();
              post({ type: 'ready', count: pageCount });
              await renderPage(currentPage, pendingOffset);
            } catch (err) {
              statusEl.style.display = 'block';
              statusEl.textContent = 'Unable to open DjVu file: ' + (err && err.message ? err.message : err);
              post({ type: 'error', message: String(err && err.message ? err.message : err) });
            }
          })();
        </script>
        </body>
        </html>
        """
        return Data(html.utf8)
    }

    @MainActor final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var parent: DjVuReader
        var section: Int
        var jump: UUID
        var zoom: Int
        var findID: UUID
        var appliedTheme: ReadingTheme
        var ready = false
        weak var webView: WKWebView?

        init(_ parent: DjVuReader) {
            self.parent = parent
            self.section = parent.book.place.section
            self.jump = parent.jump
            self.zoom = parent.zoom
            self.findID = parent.find.id
            self.appliedTheme = parent.theme
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = action.request.url, url.scheme == "djvu", url.host == "local" else {
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
            switch type {
            case "ready":
                ready = true
                if let count = body["count"] as? Int, count > 0 {
                    parent.library.updateCount(count, book: parent.book.id)
                }
            case "scroll":
                if let page = body["page"] as? Int, let offset = body["offset"] as? Double {
                    section = page
                    parent.library.record(Place(section: page, offset: offset), book: parent.book.id)
                }
            case "rendered":
                if let page = body["page"] as? Int {
                    section = page
                }
            case "find":
                let found = (body["found"] as? Bool) ?? false
                if found, let page = body["page"] as? Int {
                    section = page
                    parent.library.record(Place(section: page, offset: 0), book: parent.book.id)
                    parent.feedback("")
                } else {
                    parent.feedback("No match")
                }
            case "error":
                if let msg = body["message"] as? String, !msg.isEmpty {
                    parent.feedback(msg)
                }
            default:
                break
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        let coordinator = context.coordinator
        config.websiteDataStore = .nonPersistent()
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        let bookURL = library.folder(book.id).appendingPathComponent("book.djvu")
        let html = Self.viewerHTML(theme: theme, initialPage: book.place.section, initialOffset: book.place.offset)
        config.setURLSchemeHandler(DjVuFiles(bookURL: bookURL, viewerHTML: html), forURLScheme: "djvu")
        config.userContentController.add(coordinator, name: "djvu")

        let view = WKWebView(frame: .zero, configuration: config)
        view.appearance = theme.appearance
        view.underPageBackgroundColor = NSColor(theme.paper)
        view.navigationDelegate = coordinator
        coordinator.webView = view

        let rules = "[" + ["http", "https", "ws", "wss", "ftp", "file"].map { scheme in
            #"{"trigger":{"url-filter":"^\#(scheme):"},"action":{"type":"block"}}"#
        }.joined(separator: ",") + "]"
        WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "SisyphusDjVuOffline", encodedContentRuleList: rules) { [weak view] list, error in
            guard let view else { return }
            if let list { view.configuration.userContentController.add(list) }
            if let error { coordinator.parent.library.error = error.localizedDescription }
            if let url = URL(string: "djvu://local/viewer.html") {
                view.load(URLRequest(url: url))
            }
        }
        return view
    }

    static func dismantleNSView(_ nsView: WKWebView, coordinator: Coordinator) {
        nsView.configuration.userContentController.removeScriptMessageHandler(forName: "djvu")
    }

    func updateNSView(_ view: WKWebView, context: Context) {
        let c = context.coordinator
        c.parent = self
        if c.appliedTheme != theme {
            c.appliedTheme = theme
            view.appearance = theme.appearance
            view.underPageBackgroundColor = NSColor(theme.paper)
            let bg = Self.hex(theme.paper)
            let fg = Self.hex(theme.ink)
            let flt = Self.canvasFilter(for: theme)
            view.evaluateJavaScript("applyTheme('\(bg)','\(fg)','\(flt)')", completionHandler: nil)
        }
        guard c.ready else { return }
        if c.section != book.place.section || c.jump != jump {
            c.section = book.place.section
            c.jump = jump
            view.evaluateJavaScript("renderPage(\(book.place.section + 1), \(book.place.offset))", completionHandler: nil)
        }
        if c.zoom != zoom {
            c.zoom = zoom
            let factor = min(3.5, max(0.5, 1.0 + Double(zoom) * 0.2))
            view.evaluateJavaScript("setZoom(\(factor))", completionHandler: nil)
        }
        if c.findID != find.id {
            c.findID = find.id
            if let encoded = try? JSONEncoder().encode(find.text),
               let jsonString = String(data: encoded, encoding: .utf8) {
                view.evaluateJavaScript("findText(\(jsonString))", completionHandler: nil)
            }
        }
    }
}
