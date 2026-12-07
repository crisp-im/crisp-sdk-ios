@testable import CrispChatBoxFFI
import Foundation
import Testing
import WebKit

@MainActor
struct JSEventBusOriginTests {
  @Test func deliversMessagesFromTheChatPage() async {
    let received = await self.receivedEvents(
      html: "<script>\(Self.postEvent)\(Self.postDone)</script>",
      baseURL: .chatPage,
    )

    #expect(received == 1)
  }

  @Test func dropsMessagesFromAnotherOrigin() async {
    let received = await self.receivedEvents(
      html: "<script>\(Self.postEvent)\(Self.postDone)</script>",
      baseURL: URL(string: "https://example.com/"),
    )

    #expect(received == 0)
  }

  @Test func dropsMessagesFromAnIframeOfTheChatPage() async {
    let received = await self.receivedEvents(
      html: """
      <iframe srcdoc="<script>\(Self.postEvent)parent.postMessage('posted', '*')</script>"></iframe>
      <script>window.addEventListener('message', () => { \(Self.postDone) })</script>
      """,
      baseURL: .chatPage,
    )

    #expect(received == 0)
  }
}

private extension JSEventBusOriginTests {
  static let postEvent = "window.webkit.messageHandlers.event.postMessage('{}');"
  static let postDone = "window.webkit.messageHandlers.done.postMessage('{}');"

  /// Loads the page and returns how many `event` messages the live bus delivered by the time the
  /// page posted `done`.
  func receivedEvents(html: String, baseURL: URL?) async -> Int {
    let contentController = WKUserContentController()
    let configuration = WKWebViewConfiguration()
    configuration.userContentController = contentController
    configuration.setURLSchemeHandler(
      LocalFileSchemeHandler(baseDir: FileManager.default.temporaryDirectory),
      forURLScheme: LocalFileSchemeHandler.scheme,
    )
    let webView = WKWebView(frame: .zero, configuration: configuration)

    var received = 0
    let bus = JSEventBus.live(controller: contentController)
    bus.register("event", JSEventHandler { received += 1 })

    await withCheckedContinuation { continuation in
      contentController.add(UncheckedMessageHandler { continuation.resume() }, name: "done")
      webView.loadHTMLString("<html><body>\(html)</body></html>", baseURL: baseURL)
    }

    _ = webView
    return received
  }
}

/// Accepts messages from any frame and origin, so that every test page can signal that it ran.
private final class UncheckedMessageHandler: NSObject, WKScriptMessageHandler {
  let onMessage: () -> Void

  init(onMessage: @escaping () -> Void) {
    self.onMessage = onMessage
  }

  func userContentController(_: WKUserContentController, didReceive _: WKScriptMessage) {
    self.onMessage()
  }
}

extension URL {
  @MainActor static var chatPage: URL? {
    URL(string: "\(LocalFileSchemeHandler.scheme)://\(LocalFileSchemeHandler.host)/")
  }
}
