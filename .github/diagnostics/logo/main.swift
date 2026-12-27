import AppKit
import WebKit
func page(_ svg: Data) -> String {
"""
<!doctype html><meta name="viewport" content="width=device-width">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src data:; style-src 'unsafe-inline'">
<style>html,body{margin:0;height:100%}img{display:block;width:100%;height:100%;object-fit:contain}</style>
<img alt="" src="data:image/svg+xml;base64,\(svg.base64EncodedString())">
"""
}
@MainActor final class Loader: NSObject, WKNavigationDelegate {
    var done: CheckedContinuation<Void, Never>?
    func webView(_: WKWebView, didFinish _: WKNavigation!) { done?.resume(); done = nil }
}
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
Task { @MainActor in
    let files = CommandLine.arguments.dropFirst().sorted()
    let side = 88, across = 8
    let rows = (files.count + across - 1) / across
    let sheet = NSImage(size: NSSize(width: across * 100, height: rows * 100))
    for (i, f) in files.enumerated() {
        let c = WKWebViewConfiguration()
        c.websiteDataStore = .nonPersistent()
        c.defaultWebpagePreferences.allowsContentJavaScript = false
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: side, height: side), styleMask: .borderless, backing: .buffered, defer: false)
        let v = WKWebView(frame: NSRect(x: 0, y: 0, width: side, height: side), configuration: c)
        w.contentView = v; w.orderFront(nil)
        let l = Loader(); v.navigationDelegate = l
        let start = Date()
        await withCheckedContinuation { l.done = $0; v.loadHTMLString(page(try! Data(contentsOf: URL(fileURLWithPath: f))), baseURL: nil) }
        let took = Date().timeIntervalSince(start)
        try? await Task.sleep(for: .milliseconds(300))
        let image = try? await v.takeSnapshot(configuration: nil)
        print(i, (f as NSString).lastPathComponent, image == nil ? "NO IMAGE" : "ok", Int(took * 1000), "ms")
        sheet.lockFocus()
        image?.draw(in: NSRect(x: (i % across) * 100 + 6, y: (rows - 1 - i / across) * 100 + 6, width: side, height: side))
        sheet.unlockFocus()
    }
    let rep = NSBitmapImageRep(data: sheet.tiffRepresentation!)!
    try! rep.representation(using: .jpeg, properties: [.compressionFactor: 0.7])!.write(to: URL(fileURLWithPath: "/tmp/sheet.jpg"))
    exit(0)
}
app.run()
