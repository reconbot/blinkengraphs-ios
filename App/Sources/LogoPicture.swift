#if os(iOS)
import SwiftUI
import WebKit

/// A domain's brand logo. White is behind it because a logo should bring its own background, and most inboxes are white.
struct LogoPicture: View {
    let svg: Data

    var body: some View {
        SVGPicture(svg: svg)
            .id(svg)
            .frame(width: 88, height: 88)
            .background(.white)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .accessibilityElement()
            .accessibilityLabel("The logo")
            .accessibilityAddTraits(.isImage)
    }
}

/// iOS has no public API that draws an SVG file, so WebKit does. As an `<img>` it can't run scripts or load
/// anything (https://www.w3.org/TR/SVG2/conform.html#secure-static-mode); the policy says so again.
private struct SVGPicture: UIViewRepresentable {
    let svg: Data

    func makeCoordinator() -> Coordinator { Coordinator(page: Self.page(svg)) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.isOpaque = false
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        view.navigationDelegate = context.coordinator
        view.loadHTMLString(context.coordinator.page, baseURL: nil)
        return view
    }

    func updateUIView(_: WKWebView, context _: Context) {}

    static func page(_ svg: Data) -> String {
        """
        <!doctype html><meta name="viewport" content="width=device-width">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src data:; style-src 'unsafe-inline'">
        <style>html,body{margin:0;height:100%}img{display:block;width:100%;height:100%;object-fit:contain}</style>
        <img alt="" src="data:image/svg+xml;base64,\(svg.base64EncodedString())">
        """
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        let page: String
        init(page: String) { self.page = page }

        /// iOS ends WebKit's process while the app is in the background, which leaves the view blank.
        func webViewWebContentProcessDidTerminate(_ view: WKWebView) { view.loadHTMLString(page, baseURL: nil) }
    }
}
#endif
