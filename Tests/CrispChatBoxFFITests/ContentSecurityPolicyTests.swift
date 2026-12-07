@testable import CrispChatBoxFFI
import Foundation
import Testing
import WebKit

/// Runs a real page under the chat page's policy and checks what WebKit lets it do. Every page
/// calls `report(value)` once, and the tests compare the reported value.
@MainActor
struct ContentSecurityPolicyTests {
  @Test func runsInlineScriptWithTheNonce() async throws {
    let result = try await self.run(body: "<script nonce='test-nonce'>report('ran')</script>")

    #expect(result == "ran")
  }

  @Test func blocksInlineScriptWithoutTheNonce() async throws {
    let result = try await self.run(body: """
    \(Self.reportViolation)
    <script>report('ran')</script>
    """)

    #expect(result == "script-src-elem inline")
  }

  @Test func blocksInlineEventHandler() async throws {
    let result = try await self.run(body: """
    \(Self.reportViolation)
    <img src='data:,' onerror="report('ran')">
    """)

    #expect(result == "script-src-attr inline")
  }

  @Test func blocksEval() async throws {
    let result = try await self.run(body: """
    <script nonce='test-nonce'>
      try { eval("report('ran')") } catch (error) { report('blocked') }
    </script>
    """)

    #expect(result == "blocked")
  }

  @Test func importsModuleFromTheBundle() async throws {
    let result = try await self.run(body: """
    <script type="module" nonce='test-nonce'>
      import { value } from './module.js'
      report(value)
    </script>
    """)

    #expect(result == "from the bundle")
  }

  @Test func blocksScriptFromAnotherHost() async throws {
    let result = try await self.run(body: """
    \(Self.reportViolation)
    <script nonce='test-nonce'>
      const script = document.createElement('script')
      script.src = 'https://example.com/script.js'
      document.head.appendChild(script)
    </script>
    """)

    #expect(result == "script-src-elem https://example.com/script.js")
  }

  @Test func blocksRequestToAnotherHost() async throws {
    let result = try await self.run(body: """
    \(Self.reportViolation)
    <script nonce='test-nonce'>
      fetch('https://example.com/collect').catch(() => {})
    </script>
    """)

    #expect(result == "connect-src https://example.com/collect")
  }
}

private extension ContentSecurityPolicyTests {
  /// Reports the first policy violation on the page as `effectiveDirective blockedURI`, the two
  /// fields of WebKit's `securitypolicyviolation` event. WebKit names the directive
  /// `script-src-elem` for a script element and `script-src-attr` for an inline event handler, and
  /// sets the blocked URI to `inline` for code that has no URL.
  static let reportViolation = """
  <script nonce='test-nonce'>
    document.addEventListener('securitypolicyviolation', (event) => {
      report(`${event.effectiveDirective} ${event.blockedURI}`)
    })
  </script>
  """

  /// Loads a page with the given body at the chat page's URL and returns the first value the page
  /// passes to `report`. Returns nil when the page reports nothing within 15 minutes. The limit is
  /// that long because on a freshly booted simulator, the first web content process can stay
  /// unresponsive for several minutes.
  func run(body: String) async throws -> String? {
    let bundle = FileManager.default.temporaryDirectory
      .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: bundle, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: bundle) }
    try "export const value = 'from the bundle'"
      .write(to: bundle.appendingPathComponent("module.js"), atomically: true, encoding: .utf8)

    let reportHandler = ReportHandler()
    let configuration = WKWebViewConfiguration()
    configuration.userContentController.add(reportHandler, name: "report")
    configuration.setURLSchemeHandler(
      LocalFileSchemeHandler(baseDir: bundle),
      forURLScheme: LocalFileSchemeHandler.scheme,
    )
    let webView = WKWebView(frame: .zero, configuration: configuration)

    let policy = contentSecurityPolicy(scriptNonce: "test-nonce").htmlAttributeEscaped
    let html = """
    <html>
    <head>
      <meta http-equiv="Content-Security-Policy" content="\(policy)" />
      <script nonce='test-nonce'>
        window.report = (value) => window.webkit.messageHandlers.report.postMessage(value)
      </script>
    </head>
    <body>\(body)</body>
    </html>
    """

    let result: String? = await withCheckedContinuation { continuation in
      reportHandler.onReport = { continuation.resume(returning: $0) }
      webView.loadHTMLString(html, baseURL: .chatPage)

      Task {
        try? await Task.sleep(nanoseconds: 15 * 60 * NSEC_PER_SEC)
        reportHandler.report(nil)
      }
    }

    _ = webView
    return result
  }
}

/// Passes on the first report only, because a continuation can be resumed once.
@MainActor
private final class ReportHandler: NSObject, WKScriptMessageHandler {
  var onReport: ((String?) -> Void)?

  func report(_ value: String?) {
    self.onReport?(value)
    self.onReport = nil
  }

  func userContentController(_: WKUserContentController, didReceive message: WKScriptMessage) {
    self.report(message.body as? String)
  }
}
