@testable import CrispChatBox
import CrispChatBoxFFI
import Foundation
import Testing
import WebKit

@MainActor
struct ChatNavigationDecisionTests {
  @Test(arguments: [
    "crisp-local://file/",
    "crisp-local://file/index.html",
  ])
  func allowsMainFrameToLoadTheChatPage(link: String) {
    #expect(self.decision(.other, targetsMainFrame: true, link) == .allow)
    #expect(self.decision(.reload, targetsMainFrame: true, link) == .allow)
  }

  @Test(arguments: [
    "https://example.com/",
    "crisp-local://other/index.html",
    "crisp-local-2://file/",
    "about:blank",
    "data:text/html,<script></script>",
    "file:///etc/hosts",
  ])
  func cancelsMainFrameNavigationAwayFromTheChatPage(link: String) {
    #expect(self.decision(.other, targetsMainFrame: true, link) == .cancel)
    #expect(self.decision(.formSubmitted, targetsMainFrame: true, link) == .cancel)
  }

  @Test func cancelsMainFrameNavigationWithoutURL() {
    #expect(
      ChatNavigationDecision(navigationType: .other, targetsMainFrame: true, url: nil) == .cancel,
    )
  }

  @Test(arguments: ["https://www.youtube.com/embed/abc", "about:blank", "about:srcdoc"])
  func allowsNavigationOutsideTheMainFrame(link: String) {
    #expect(self.decision(.other, targetsMainFrame: false, link) == .allow)
  }

  @Test(arguments: [true, false])
  func opensTappedLinksExternally(targetsMainFrame: Bool) throws {
    let url = try #require(URL(string: "https://example.com/article"))

    #expect(
      ChatNavigationDecision(
        navigationType: .linkActivated,
        targetsMainFrame: targetsMainFrame,
        url: url,
      ) == .openExternally(url),
    )
  }

  /// Checks the decisions against the navigation actions that WebKit reports for a real page.
  @Test func cancelsScriptNavigationOfARealPage() async throws {
    let recorder = NavigationRecorder()
    let configuration = WKWebViewConfiguration()
    configuration.setURLSchemeHandler(
      LocalFileSchemeHandler(baseDir: FileManager.default.temporaryDirectory),
      forURLScheme: LocalFileSchemeHandler.scheme,
    )
    let webView = WKWebView(frame: .zero, configuration: configuration)
    webView.navigationDelegate = recorder

    let html = """
    <html><body>
    <iframe srcdoc="<p>frame</p>"></iframe>
    <script>window.addEventListener('load', () => { location.href = 'https://example.com/' })</script>
    </body></html>
    """
    webView.loadHTMLString(html, baseURL: URL(string: "crisp-local://file/"))

    // On a freshly booted simulator, the first web content process can stay unresponsive for
    // several minutes, as it does on CI. We wait far longer than the default so that the test
    // also passes when it loads the first page of a run.
    await waitUntil(timeout: 15 * 60 * NSEC_PER_SEC) {
      recorder.navigations.contains { $0.url == "https://example.com/" }
    }

    #expect(recorder.navigations == [
      // WebKit asks about the initial load of the chat page first. We must allow it, or the chat
      // never loads.
      Navigation(url: "crisp-local://file/", decision: .allow),
      // The iframe loads its document. We must allow it, because the web client shows helpdesk
      // articles and embeds in iframes.
      Navigation(url: "about:srcdoc", decision: .allow),
      // The script navigates the main frame away from the chat page. This is the navigation we
      // cancel.
      Navigation(url: "https://example.com/", decision: .cancel),
    ])
    // The main frame still shows the chat page, so cancelling took effect in WebKit.
    #expect(try await webView.evaluateJavaScript("location.href") as? String == "crisp-local://file/")

    // WKWebView holds its navigation delegate weakly, so we keep the recorder alive until here.
    withExtendedLifetime(recorder) {}
  }
}

private extension ChatNavigationDecisionTests {
  func decision(
    _ navigationType: WKNavigationType,
    targetsMainFrame: Bool,
    _ link: String,
  ) -> ChatNavigationDecision? {
    URL(string: link).map {
      ChatNavigationDecision(
        navigationType: navigationType,
        targetsMainFrame: targetsMainFrame,
        url: $0,
      )
    }
  }
}

private struct Navigation: Equatable {
  let url: String?
  let decision: ChatNavigationDecision
}

private final class NavigationRecorder: NSObject, WKNavigationDelegate {
  var navigations: [Navigation] = []

  func webView(
    _: WKWebView,
    decidePolicyFor navigationAction: WKNavigationAction,
  ) async -> WKNavigationActionPolicy {
    let decision = navigationAction.crisp_chatNavigationDecision
    self.navigations.append(
      Navigation(url: navigationAction.request.url?.absoluteString, decision: decision),
    )
    return decision == .allow ? .allow : .cancel
  }
}
