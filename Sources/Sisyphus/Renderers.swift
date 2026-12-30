import SwiftUI
import PDFKit
import WebKit
import UniformTypeIdentifiers

struct FindRequest: Equatable {
    var id = UUID()
    var text = ""
}

struct PDFReader: NSViewRepresentable {
    let theme: ReadingTheme
    let book: Book
    let library: Library
    let jump: UUID
    let zoom: Int
    let find: FindRequest
    let feedback: (String) -> Void

    @MainActor final class Coordinator: NSObject {
        let parent: PDFReader
        var jump: UUID
        var zoom: Int
        var find: UUID
        var appliedTheme: ReadingTheme?
        var ready = false
        weak var view: PDFView?
        init(_ p: PDFReader) { parent = p; jump = p.jump; zoom = p.zoom; find = p.find.id }
        func restore(_ place: Place) {
            guard let view, let page = view.document?.page(at: place.section) else { return }
            let bounds = page.bounds(for: view.displayBox)
            view.go(to: PDFDestination(page: page, at: CGPoint(x: bounds.minX, y: bounds.maxY - place.offset * bounds.height)))
        }
        @objc func moved() {
            guard ready, let view, let doc = view.document, let destination = view.currentDestination, let page = destination.page else { return }
            let bounds = page.bounds(for: view.displayBox)
            let offset = min(1, max(0, (bounds.maxY - destination.point.y) / max(1, bounds.height)))
            parent.library.record(Place(section: doc.index(for: page), offset: offset), book: parent.book.id)
        }
        deinit { NotificationCenter.default.removeObserver(self) }
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> PDFView {
        let v = PDFView(), c = context.coordinator
        v.wantsLayer = true
        v.appearance = theme.appearance
        v.backgroundColor = NSColor(theme.paper)
        v.displayMode = .singlePageContinuous
        v.autoScales = true
        v.document = PDFDocument(url: library.folder(book.id).appendingPathComponent("book.pdf"))
        c.view = v
        if let clip = v.documentView?.enclosingScrollView?.contentView {
            clip.postsBoundsChangedNotifications = true
            NotificationCenter.default.addObserver(c, selector: #selector(Coordinator.moved), name: NSView.boundsDidChangeNotification, object: clip)
        }
        DispatchQueue.main.async { c.restore(book.place); c.ready = true }
        return v
    }
    func updateNSView(_ v: PDFView, context: Context) {
        let c = context.coordinator
        if c.appliedTheme != theme {
            v.contentFilters = [theme.pdfFilter()]
            v.appearance = theme.appearance
            v.backgroundColor = NSColor(theme.paper)
            c.appliedTheme = theme
        }
        if c.jump != jump { c.jump = jump; c.restore(book.place) }
        if zoom != c.zoom { if zoom > c.zoom { v.zoomIn(nil) } else { v.zoomOut(nil) }; c.zoom = zoom }
        if find.id != c.find {
            c.find = find.id
            let next = v.document?.findString(find.text, fromSelection: v.currentSelection, withOptions: .caseInsensitive)
                ?? v.document?.findString(find.text, fromSelection: nil, withOptions: .caseInsensitive)
            if let next { v.setCurrentSelection(next, animate: false); v.scrollSelectionToVisible(nil) }
            DispatchQueue.main.async { feedback(next == nil ? "No match" : "") }
        }
    }
}

private final class BookFiles: NSObject, WKURLSchemeHandler {
    let root: URL
    init(root: URL) { self.root = root }
    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        do {
            guard let url = task.request.url, url.host == "local" else { throw URLError(.badURL) }
            let file = root.appendingPathComponent(url.path).standardizedFileURL
            guard file.path.hasPrefix(root.standardizedFileURL.path + "/") else { throw URLError(.noPermissionsToReadFile) }
            let data = try Data(contentsOf: file, options: .mappedIfSafe)
            let ext = file.pathExtension.lowercased()
            let mime = [
                "xhtml": "text/html", "html": "text/html", "htm": "text/html",
                "css": "text/css", "svg": "image/svg+xml",
                "jpg": "image/jpeg", "jpeg": "image/jpeg", "png": "image/png",
                "gif": "image/gif", "webp": "image/webp"
            ][ext] ?? UTType(filenameExtension: ext)?.preferredMIMEType ?? "application/octet-stream"
            task.didReceive(URLResponse(url: url, mimeType: mime, expectedContentLength: data.count, textEncodingName: nil))
            task.didReceive(data)
            task.didFinish()
        } catch { task.didFailWithError(error) }
    }
    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
}

struct FlowReader: NSViewRepresentable {
    let theme: ReadingTheme
    let book: Book
    let library: Library
    let jump: UUID
    let size: Double
    let find: FindRequest
    let feedback: (String) -> Void
    static func script(_ theme: ReadingTheme) -> String {
        let page = hex(theme.paper), ink = hex(theme.ink), link = hex(theme.accent)
        let scheme = theme.scheme == .dark ? "dark" : "light"
        return """
    const style=document.createElementNS('http://www.w3.org/1999/xhtml','style');
    function setTheme(page,ink,link){document.documentElement.style.setProperty('--page',page);document.documentElement.style.setProperty('--ink',ink);document.documentElement.style.setProperty('--link',link);document.documentElement.style.setProperty('color-scheme','\(scheme)')}
    style.textContent='html{--page:\(page);--ink:\(ink);--link:\(link);color-scheme:\(scheme)}html,body{background:var(--page)!important;color:var(--ink)!important}body :where(p,div,section,article,span,li,blockquote,h1,h2,h3,h4,h5,h6,pre,code,table,th,td){background-color:transparent!important;color:inherit!important}body a:any-link{color:var(--link)!important}body{box-sizing:border-box!important;max-width:43rem!important;margin:0 auto!important;padding:3rem 2.3rem 45vh!important;line-height:1.65!important;font-family:Georgia,serif}img,svg,video{max-width:100%!important;height:auto}pre{white-space:pre-wrap}';
    document.documentElement.appendChild(style);
    setTheme('\(page)','\(ink)','\(link)');
    function texts(){return document.createTreeWalker(document.body,NodeFilter.SHOW_TEXT,{acceptNode:n=>n.parentElement.closest('script,style')?NodeFilter.FILTER_REJECT:NodeFilter.FILTER_ACCEPT})}
    function locate(){
      let w=texts(),n,i=0;
      while(n=w.nextNode()){
        let r=document.createRange();r.selectNodeContents(n);
        if(n.length && r.getBoundingClientRect().bottom>1 && n.textContent.trim()){
          let lo=0,hi=n.length-1;
          while(lo<hi){let mid=Math.floor((lo+hi)/2);r.setStart(n,mid);r.setEnd(n,mid+1);if(r.getBoundingClientRect().bottom>1)hi=mid;else lo=mid+1}
          return i+lo;
        }
        i+=n.length;
      }return i;
    }
    function restore(i,f){if(i<=0){let max=Math.max(0,document.documentElement.scrollHeight-innerHeight);scrollTo(0,f>0&&max>0?Math.max(0,Math.min(1,f))*max:0);return} let w=texts(),n;while(n=w.nextNode()){if(i<n.length){let r=document.createRange();r.setStart(n,i);r.setEnd(n,i+1);scrollBy(0,r.getBoundingClientRect().top);break}i-=n.length}}
    function scrollToAnchor(a){if(!a)return;var el=document.getElementById(a)||document.getElementsByName(a)[0];if(!el&&window.CSS&&CSS.escape){try{el=document.querySelector('#'+CSS.escape(a))}catch(e){}}if(el){el.scrollIntoView()}}
    function resize(s){document.documentElement.style.fontSize=s+'px';document.body.style.setProperty('font-size',s+'px','important')}
    function report(){window.webkit.messageHandlers.position.postMessage({path:decodeURIComponent(location.pathname.slice(1)),character:locate(),offset:scrollY/Math.max(1,document.documentElement.scrollHeight-innerHeight)})}
    let ticking=false;addEventListener('scroll',()=>{if(!ticking){ticking=true;requestAnimationFrame(()=>{report();ticking=false})}});
    """
    }
    private static func hex(_ color: Color) -> String {
        let ns = NSColor(color).usingColorSpace(.sRGB)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
        ns?.getRed(&r, green: &g, blue: &b, alpha: nil)
        return String(format: "#%02X%02X%02X", Int(round(r * 255)), Int(round(g * 255)), Int(round(b * 255)))
    }
    @MainActor final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var p: FlowReader
        var section = -1
        var token: UUID
        var findID: UUID
        var size: Double
        var ready = false
        var configured = false
        var pending: Place
        var pendingAnchor: String?
        var world = WKContentWorld.world(name: "SisyphusReader")
        init(_ parent: FlowReader) { p = parent; token = p.jump; size = p.size; pending = p.book.place; findID = p.find.id }
        func load(_ v: WKWebView, _ place: Place) {
            let place = p.book.clamped(place)
            pending = place
            section = place.section
            ready = false
            pendingAnchor = nil
            guard p.book.chapters.indices.contains(section) else { return }
            var url = URLComponents()
            url.scheme = "book"; url.host = "local"; url.path = "/" + p.book.chapters[section].path
            if let address = url.url { v.load(URLRequest(url: address)) }
        }
        func run(_ v: WKWebView, _ js: String) { v.evaluateJavaScript(js, in: nil, in: world, completionHandler: nil) }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard p.book.chapters.indices.contains(section), webView.url?.path == "/" + p.book.chapters[section].path else { return }
            ready = true
            var script = "resize(\(size));restore(\(pending.character),\(pending.offset))"
            if let anchor = pendingAnchor,
               let data = try? JSONEncoder().encode(anchor),
               let literal = String(data: data, encoding: .utf8) {
                script += ";scrollToAnchor(\(literal))"
            }
            pendingAnchor = nil
            run(webView, script)
        }
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = action.request.url, url.scheme == "book", url.host == "local", action.targetFrame?.isMainFrame == true else { decisionHandler(.cancel); return }
            if action.navigationType == .linkActivated, let i = p.book.chapters.firstIndex(where: { "/" + $0.path == url.path }), i != section {
                section = i; pending = Place(section: i); ready = false
                pendingAnchor = URLComponents(url: url, resolvingAgainstBaseURL: false)?.fragment
                p.library.record(pending, book: p.book.id)
            }
            decisionHandler(p.book.chapters.contains { "/" + $0.path == url.path } ? .allow : .cancel)
        }
        func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
            guard ready, message.frameInfo.isMainFrame, p.book.chapters.indices.contains(section), let data = message.body as? [String:Any], let path = data["path"] as? String, p.book.chapters[section].path == path, let character = data["character"] as? Int, let offset = data["offset"] as? Double else { return }
            p.library.record(Place(section: section, offset: offset, character: character), book: p.book.id)
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration(), c = context.coordinator
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        config.websiteDataStore = .nonPersistent()
        config.setURLSchemeHandler(BookFiles(root: library.folder(book.id)), forURLScheme: "book")
        config.userContentController.addUserScript(WKUserScript(source: Self.script(theme), injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: c.world))
        config.userContentController.add(c, contentWorld: c.world, name: "position")
        let v = WKWebView(frame: .zero, configuration: config)
        v.appearance = theme.appearance
        v.underPageBackgroundColor = NSColor(theme.paper)
        v.navigationDelegate = c
        let rules = "[" + ["http", "https", "ws", "wss", "ftp", "file"].map { scheme in
            #"{"trigger":{"url-filter":"^\#(scheme):"},"action":{"type":"block"}}"#
        }.joined(separator: ",") + "]"
        WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "SisyphusLocalBooks", encodedContentRuleList: rules) { [weak v] list, error in
            guard let v else { return }
            guard let list else { c.p.library.error = error?.localizedDescription ?? "Could not configure offline reading."; return }
            v.configuration.userContentController.add(list)
            c.configured = true
            c.load(v, c.p.book.place)
        }
        return v
    }
    static func dismantleNSView(_ nsView: WKWebView, coordinator c: Coordinator) {
        nsView.configuration.userContentController.removeScriptMessageHandler(forName: "position", contentWorld: c.world)
    }
    func updateNSView(_ v: WKWebView, context: Context) {
        let c = context.coordinator
        if c.p.theme != theme {
            v.appearance = theme.appearance
            v.underPageBackgroundColor = NSColor(theme.paper)
            let page = Self.hex(theme.paper), ink = Self.hex(theme.ink), link = Self.hex(theme.accent)
            c.run(v, "setTheme('\(page)','\(ink)','\(link)');document.documentElement.style.colorScheme='\(theme.scheme == .dark ? "dark" : "light")'")
        }
        c.p = self
        guard c.configured else { return }
        if c.section != book.place.section { c.load(v, book.place) }
        if c.token != jump {
            c.token = jump; c.pending = book.place
            if c.ready { c.run(v, "restore(\(book.place.character),\(book.place.offset))") }
        }
        if c.size != size {
            c.size = size
            if c.ready { c.run(v, "var anchor=locate();resize(\(size));restore(anchor)") }
        }
        if c.findID != find.id {
            c.findID = find.id
            let config = WKFindConfiguration()
            config.wraps = true
            v.find(find.text, configuration: config) { result in feedback(result.matchFound ? "" : "No match in section") }
        }
    }
}
