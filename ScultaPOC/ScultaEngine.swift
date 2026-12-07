import SwiftUI
import WebKit

// MARK: - Public API

struct ScultaResult {
    let png: Data          // 4-view studio render
    let stl: Data          // binary STL, Z-up, units = script units (default metres)
    let report: String     // engine's invariants report (volume, bbox, watertight, ...)
    let warnings: [String]
    let engineMs: Double   // time spent inside the WASM engine
}

enum ScultaError: LocalizedError {
    case notReady
    case engine(String)
    case badPayload

    var errorDescription: String? {
        switch self {
        case .notReady:        return "Engine is not ready yet."
        case .engine(let m):   return m
        case .badPayload:      return "Unexpected response from the engine."
        }
    }
}

/// Hosts the Sculta WASM engine inside a hidden WKWebView and exposes it as an async Swift API.
///
/// Why WKWebView: Sculta ships a zero-import ~1.4 MB .wasm plus a dependency-free ES module (`edge.mjs`).
/// WebKit's JIT-enabled WASM runtime executes it unmodified, so there is no Rust/iOS cross-compile step.
@MainActor
final class ScultaEngine: NSObject, ObservableObject {
    enum Status: Equatable {
        case loading
        case ready
        case failed(String)
    }

    @Published private(set) var status: Status = .loading
    let webView: WKWebView

    override init() {
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(BundleSchemeHandler(), forURLScheme: BundleSchemeHandler.scheme)

        let proxy = StatusProxy()
        config.userContentController.add(proxy, name: "scultaStatus")

        webView = WKWebView(frame: .zero, configuration: config)
        super.init()

        proxy.onMessage = { [weak self] body in self?.handleStatus(body) }
        webView.navigationDelegate = self
        #if DEBUG
        if #available(iOS 16.4, *) { webView.isInspectable = true } // Safari ▸ Develop ▸ Simulator
        #endif

        webView.load(URLRequest(url: URL(string: "\(BundleSchemeHandler.scheme)://local/engine.html")!))

        // Don't wait forever if something is misconfigured (e.g. Web/ folder not added to the target).
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 10_000_000_000)
            if self?.status == .loading {
                self?.status = .failed("Timed out loading the engine. Is the Web/ folder in the app bundle as a folder reference?")
            }
        }
    }

    /// Evaluate a Sculta-Pipe script and return render + mesh.
    func run(_ script: String, strict: Bool = true, size: Int = 640, view: String = "quad") async throws -> ScultaResult {
        guard status == .ready else { throw ScultaError.notReady }

        let raw = try await webView.callAsyncJavaScript(
            "return await window.scultaRun(script, options);",
            arguments: [
                "script": Self.sanitize(script),
                "options": ["strict": strict, "size": size, "view": view] as [String: Any],
            ],
            in: nil,
            contentWorld: .page
        )

        guard let dict = raw as? [String: Any] else { throw ScultaError.badPayload }
        if let message = dict["error"] as? String { throw ScultaError.engine(message) }

        guard
            let pngB64 = dict["png"] as? String, let png = Data(base64Encoded: pngB64),
            let stlB64 = dict["stl"] as? String, let stl = Data(base64Encoded: stlB64)
        else { throw ScultaError.badPayload }

        return ScultaResult(
            png: png,
            stl: stl,
            report: dict["report"] as? String ?? "",
            warnings: dict["warnings"] as? [String] ?? [],
            engineMs: (dict["elapsedMs"] as? NSNumber)?.doubleValue ?? 0
        )
    }

    /// iOS keyboards happily turn " into “ ” — undo that so scripts still parse.
    private static func sanitize(_ s: String) -> String {
        s.replacingOccurrences(of: "\u{201C}", with: "\"")
         .replacingOccurrences(of: "\u{201D}", with: "\"")
         .replacingOccurrences(of: "\u{2018}", with: "'")
         .replacingOccurrences(of: "\u{2019}", with: "'")
    }

    fileprivate func handleStatus(_ body: Any) {
        guard let d = body as? [String: Any], let state = d["state"] as? String else { return }
        switch state {
        case "ready": status = .ready
        case "error": status = .failed(d["detail"] as? String ?? "Unknown engine error")
        default: break
        }
    }
}

// MARK: - WKNavigationDelegate

extension ScultaEngine: WKNavigationDelegate {
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        status = .failed(error.localizedDescription)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        // iOS can kill the web process under memory pressure; reload to recover.
        status = .loading
        webView.reload()
    }
}

// MARK: - JS → Swift status messages

@MainActor
private final class StatusProxy: NSObject, WKScriptMessageHandler {
    var onMessage: (@MainActor (Any) -> Void)?

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        onMessage?(message.body)
    }
}

// MARK: - Serves Bundle/Web over sculta-app://local/…
//
// ES modules and fetch() don't work from file:// in WKWebView, so we serve the bundled
// files through a custom URL scheme with correct MIME types.

final class BundleSchemeHandler: NSObject, WKURLSchemeHandler {
    static let scheme = "sculta-app"

    private static let mime: [String: String] = [
        "html": "text/html; charset=utf-8",
        "mjs": "text/javascript; charset=utf-8",
        "js": "text/javascript; charset=utf-8",
        "wasm": "application/wasm",
        "json": "application/json",
    ]

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard
            let url = urlSchemeTask.request.url,
            let root = Bundle.main.resourceURL?.appendingPathComponent("Web").standardizedFileURL
        else {
            urlSchemeTask.didFailWithError(URLError(.badURL)); return
        }

        let file = root.appendingPathComponent(String(url.path.dropFirst())).standardizedFileURL
        guard
            file.path.hasPrefix(root.path),                      // no path traversal
            let data = try? Data(contentsOf: file)
        else {
            urlSchemeTask.didFailWithError(URLError(.fileDoesNotExist)); return
        }

        let type = Self.mime[file.pathExtension.lowercased()] ?? "application/octet-stream"
        let response = HTTPURLResponse(
            url: url, statusCode: 200, httpVersion: "HTTP/1.1",
            headerFields: [
                "Content-Type": type,
                "Content-Length": String(data.count),
                "Access-Control-Allow-Origin": "*",
            ]
        )!
        urlSchemeTask.didReceive(response)
        urlSchemeTask.didReceive(data)
        urlSchemeTask.didFinish()
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {}
}

// MARK: - Keeps the WKWebView alive in the view hierarchy (iOS may throttle detached web views)

struct WebViewHost: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
