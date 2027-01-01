import SwiftUI
import PDFKit
import WebKit
import UniformTypeIdentifiers

struct FindRequest: Equatable {
    var id = UUID()
    var text = ""
    var forward = true
}

/// Reader typography for reflowable books. Persisted in UserDefaults, applied to the
/// page through CSS custom properties so it can change without reloading the document.
struct ReadingLayout: Equatable {
    var font = "georgia"
    var lineHeight = 1.65
    var width = 38.0
    var align = "left"

    static let families: [(key: String, name: String)] = [
        ("georgia", "Georgia"),
        ("charter", "Charter"),
        ("palatino", "Palatino"),
        ("system", "System Sans")
    ]

    var cssFamily: String {
        switch font {
        case "charter": "Charter,'Iowan Old Style',Georgia,serif"
        case "palatino": "'Palatino','Palatino Linotype',Georgia,serif"
        case "system": "-apple-system,BlinkMacSystemFont,'Helvetica Neue',sans-serif"
        default: "Georgia,'Times New Roman',serif"
        }
    }
}

struct PDFReader: NSViewRepresentable {
    let theme: ReadingTheme
    let book: Book
    let library: Library
    let jump: UUID
    let zoom: Int
    let find: FindRequest
    let feedback: (String) -> Void
    let onZoom: (Int) -> Void

    @MainActor final class Coordinator: NSObject {
        let parent: PDFReader
        var jump: UUID
        var zoom: Int
        var find: UUID
        var findText = ""
        var findIndex = 0
        var findTotal = 0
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
        if zoom != c.zoom {
            let previous = c.zoom
            c.zoom = zoom
            if zoom == 0 {
                v.autoScales = true
            } else if zoom > previous {
                for _ in 0..<(zoom - previous) { v.zoomIn(nil) }
            } else {
                for _ in 0..<(previous - zoom) { v.zoomOut(nil) }
            }
            let fit = v.scaleFactorForSizeToFit
            let percent = fit > 0 ? Int((v.scaleFactor / fit * 100).rounded()) : 100
            DispatchQueue.main.async { onZoom(percent) }
        }
        if find.id != c.find {
            c.find = find.id
            guard let doc = v.document else { return }
            let options: NSString.CompareOptions = find.forward ? [.caseInsensitive] : [.caseInsensitive, .backwards]
            if find.text != c.findText {
                c.findText = find.text
                c.findTotal = Self.matchCount(of: find.text, in: doc)
                c.findIndex = 0
            }
            var selection = doc.findString(find.text, fromSelection: v.currentSelection, withOptions: options)
            var wrapped = false
            if selection == nil {
                selection = doc.findString(find.text, fromSelection: nil, withOptions: options)
                wrapped = true
            }
            if let selection {
                v.setCurrentSelection(selection, animate: false)
                v.scrollSelectionToVisible(nil)
                let total = max(1, c.findTotal)
                c.findIndex = wrapped
                    ? (find.forward ? 1 : total)
                    : min(max(1, c.findIndex + (find.forward ? 1 : -1)), total)
                let message = c.findTotal > 0 ? "\(c.findIndex) of \(c.findTotal)" : ""
                DispatchQueue.main.async { feedback(message) }
            } else {
                DispatchQueue.main.async { feedback("No match") }
            }
        }
    }

    static func matchCount(of text: String, in doc: PDFDocument) -> Int {
        let needle = text.lowercased()
        guard !needle.isEmpty else { return 0 }
        var total = 0
        for index in 0..<doc.pageCount {
            guard let page = doc.page(at: index)?.string?.lowercased() else { continue }
            total += page.components(separatedBy: needle).count - 1
        }
        return total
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
            var data = try Data(contentsOf: file, options: .mappedIfSafe)
            let ext = file.pathExtension.lowercased()
            if ext == "xhtml", let html = String(data: data, encoding: .utf8) {
                data = Data(FlowReader.expandSelfClosingContainers(in: html).utf8)
            }
            let mime = [
                "xhtml": "text/html", "html": "text/html", "htm": "text/html",
                "css": "text/css", "svg": "image/svg+xml",
                "jpg": "image/jpeg", "jpeg": "image/jpeg", "png": "image/png",
                "gif": "image/gif", "webp": "image/webp"
            ][ext] ?? UTType(filenameExtension: ext)?.preferredMIMEType ?? "application/octet-stream"
            let encoding = (mime.hasPrefix("text/") || mime == "image/svg+xml") ? "utf-8" : nil
            task.didReceive(URLResponse(url: url, mimeType: mime, expectedContentLength: data.count, textEncodingName: encoding))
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
    let layout: ReadingLayout
    let find: FindRequest
    let feedback: (String) -> Void
    private static let emptyContainerTag = try? NSRegularExpression(
        pattern: #"<(a|div)\b((?:"[^"]*"|'[^']*'|[^'">])*?)/\s*>"#,
        options: [.caseInsensitive]
    )
    /// HTML5 ignores trailing slashes on non-void tags like `<a id="chap01"/>`, leaving
    /// the anchor open across following text when `.xhtml` is served as `text/html`.
    static func expandSelfClosingContainers(in html: String) -> String {
        guard let regex = emptyContainerTag else { return html }
        return regex.stringByReplacingMatches(
            in: html,
            range: NSRange(location: 0, length: (html as NSString).length),
            withTemplate: "<$1$2></$1>"
        )
    }
    static func themeCSS(_ theme: ReadingTheme) -> String {
        let page = hex(theme.paper), ink = hex(theme.ink), link = hex(theme.accent)
        let scheme = theme.scheme == .dark ? "dark" : "light"
        return "html{--page:\(page);--ink:\(ink);--link:\(link);--width:38rem;--spacing:1.65;--font:Georgia,serif;--align:left;color-scheme:\(scheme)}"
            + "html,body{background:var(--page)!important;color:var(--ink)!important}"
            + "body :where(p,div,section,article,header,footer,main,nav,aside,span,li,ul,ol,dl,dt,dd,blockquote,h1,h2,h3,h4,h5,h6,pre,code,table,thead,tbody,tr,th,td,caption,figcaption,em,strong,i,b,small,cite,q,sub,sup,label,summary,mark){background-color:transparent!important;color:inherit!important}"
            + "body a,body a:hover,body a:active,body a:focus{color:inherit!important}"
            + "body a:any-link,body a:any-link:hover,body a:any-link:active,body a:any-link:focus{color:var(--link)!important;text-decoration-thickness:1px;text-underline-offset:2px}"
            + "body a:any-link:hover{opacity:0.78}"
            + "body{box-sizing:border-box!important;max-width:var(--width)!important;margin:0 auto!important;padding:2.2rem 2rem 18vh!important;line-height:var(--spacing)!important;font-family:var(--font)!important;text-align:var(--align)!important;overflow-wrap:break-word;hyphens:auto;-webkit-hyphens:auto}"
            + "div.chapter{margin-top:0.75rem!important}"
            + "h1{font-size:1.75em!important;line-height:1.25!important;margin-top:0.5em!important;margin-bottom:0.6em!important;letter-spacing:0.04em!important;word-spacing:normal!important}"
            + "h2{font-size:1.38em!important;line-height:1.3!important;margin-top:0.9em!important;margin-bottom:0.7em!important;padding-top:0!important}"
            + "h3{font-size:1.18em!important;line-height:1.35!important;margin-top:1.1em!important;margin-bottom:0.5em!important}"
            + "h4,h5{font-size:1.05em!important;line-height:1.4!important;margin-top:0.8em!important;margin-bottom:0.4em!important}"
            + "p{margin-top:0!important;margin-bottom:0.68em!important;text-indent:0!important}"
            + "p.poem{text-indent:0!important;margin-left:1.6em!important;margin-bottom:0.9em!important}"
            + "hr{border:none!important;border-top:1px solid currentColor!important;opacity:0.25;margin:1.8em auto!important}"
            + "table{border-collapse:collapse;margin:1em auto;max-width:100%}td,th{padding:0.2em 0.6em;vertical-align:top}"
            + "img,svg,video{max-width:100%!important;height:auto!important}"
            + "pre{font-size:0.86em!important;line-height:1.45!important;white-space:pre!important;overflow-x:auto!important;margin:1em 0!important}"
            + "#pg-header #pg-header-authlist,#pg-footer li{font-family:inherit!important;font-size:inherit!important;line-height:inherit!important;color:inherit!important}"
            + "#pg-header #pg-machine-header p{text-indent:0!important;margin-left:0!important;font-size:0.92em!important}"
            + "#pg-header div,#pg-footer div{margin-left:0!important;margin-right:0!important}"
            + "body.x-ebookmaker-coverpage{max-width:none!important;padding:1.5rem 2rem!important;min-height:100vh!important;display:flex!important;align-items:center!important;justify-content:center!important}"
            + ".x-ebookmaker-cover{width:auto!important;height:auto!important;max-width:100%!important;max-height:calc(100vh - 3rem)!important}"
            + ".x-ebookmaker-cover svg,.x-ebookmaker-cover img{display:block!important;width:auto!important;height:auto!important;max-width:100%!important;max-height:calc(100vh - 3rem)!important;margin:0 auto!important}"
    }
    static func themeScript(_ theme: ReadingTheme) -> String {
        let page = hex(theme.paper), ink = hex(theme.ink), link = hex(theme.accent)
        let scheme = theme.scheme == .dark ? "dark" : "light"
        let css = themeCSS(theme).replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "'", with: "\\'")
        return """
    function applySisyphusStyle(){
      let style=document.getElementById('sisyphus-style');
      if(!style){style=document.createElementNS('http://www.w3.org/1999/xhtml','style');style.id='sisyphus-style';}
      style.textContent='\(css)';
      if(document.documentElement){document.documentElement.appendChild(style);}
    }
    function setTheme(page,ink,link){if(!document.documentElement)return;document.documentElement.style.setProperty('--page',page);document.documentElement.style.setProperty('--ink',ink);document.documentElement.style.setProperty('--link',link);document.documentElement.style.setProperty('color-scheme','\(scheme)')}
    applySisyphusStyle();
    setTheme('\(page)','\(ink)','\(link)');
    """
    }
    static func script(_ theme: ReadingTheme) -> String {
        return """
    \(themeScript(theme))
    document.addEventListener('DOMContentLoaded',applySisyphusStyle);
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
    function readingLayout(font,width,spacing,align){let s=document.documentElement.style;s.setProperty('--font',font);s.setProperty('--width',width+'rem');s.setProperty('--spacing',spacing);s.setProperty('--align',align)}
    function matchCount(t){if(!t)return 0;let s=document.body.innerText.toLowerCase(),n=t.toLowerCase(),c=0,i=0;while((i=s.indexOf(n,i))!==-1){c++;i+=Math.max(1,n.length)}return c}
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
        var layout: ReadingLayout
        var ready = false
        var configured = false
        var pending: Place
        var pendingAnchor: String?
        var world = WKContentWorld.world(name: "SisyphusReader")
        init(_ parent: FlowReader) { p = parent; token = p.jump; size = p.size; layout = p.layout; pending = p.book.place; findID = p.find.id }
        static func layoutScript(_ layout: ReadingLayout) -> String {
            let font = (try? JSONEncoder().encode(layout.cssFamily)).flatMap { String(data: $0, encoding: .utf8) } ?? "\"Georgia,serif\""
            return "readingLayout(\(font),\(layout.width),\(layout.lineHeight),'\(layout.align)')"
        }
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
            var script = "\(Coordinator.layoutScript(layout));resize(\(size));restore(\(pending.character),\(pending.offset))"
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
        config.userContentController.addUserScript(WKUserScript(source: Self.themeScript(theme), injectionTime: .atDocumentStart, forMainFrameOnly: true, in: c.world))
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
        if c.layout != layout {
            c.layout = layout
            if c.ready { c.run(v, "var readingAnchor=locate();\(Coordinator.layoutScript(layout));restore(readingAnchor)") }
        }
        if c.findID != find.id {
            c.findID = find.id
            let config = WKFindConfiguration()
            config.wraps = true
            config.backwards = !find.forward
            config.caseSensitive = false
            let query = (try? JSONEncoder().encode(find.text)).flatMap { String(data: $0, encoding: .utf8) } ?? "\"\""
            v.find(find.text, configuration: config) { result in
                guard result.matchFound else { feedback("No match in section"); return }
                v.evaluateJavaScript("matchCount(\(query))", in: nil, in: c.world) { result in
                    guard case .success(let value) = result else { return }
                    let total = (value as? NSNumber)?.intValue ?? 0
                    DispatchQueue.main.async { feedback(total > 0 ? "\(total) in this section" : "") }
                }
            }
        }
    }
}
