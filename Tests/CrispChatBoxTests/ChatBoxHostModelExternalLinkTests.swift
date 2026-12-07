@testable import CrispChatBox
import Foundation
import Testing

/// `LinkDestinationTests` covers which link goes where. These tests cover what the model does for
/// each destination.
@Suite("External link tests")
@MainActor struct ChatBoxHostModelExternalLinkTests {
  @Test func routesWebLinkToTheInAppBrowser() throws {
    let model = ChatBoxHostModel { _ in }

    let url = try #require(URL(string: "https://example.com/article"))
    model.onExternalLinkTapped(url: url)

    guard case let .externalURL(routedURL) = model.route else {
      Issue.record("Expected route == .externalURL(url); got \(String(describing: model.route))")
      return
    }
    #expect(routedURL == url)
  }

  @Test func handsMailLinkToTheSystem() async throws {
    let recorder = OpenURLRecorder()
    let model = ChatBoxHostModel { $0.openURL = .recording(into: recorder) }

    let url = try #require(URL(string: "mailto:foo@bar.com"))
    model.onExternalLinkTapped(url: url)

    // The model calls `openURL` from a Task, so we poll until the call arrives.
    await waitUntil { !recorder.openedURLs.isEmpty }

    #expect(recorder.openedURLs == [url])
    #expect(model.route == nil)
  }

  @Test func doesNothingForIgnoredLink() async throws {
    let recorder = OpenURLRecorder()
    let model = ChatBoxHostModel { $0.openURL = .recording(into: recorder) }

    try model.onExternalLinkTapped(url: #require(URL(string: "hostapp://settings")))

    // The model would call `openURL` from a Task, so we wait before we check that no call arrived.
    try await Task.sleep(nanoseconds: NSEC_PER_MSEC * 100)

    #expect(recorder.openedURLs.isEmpty)
    #expect(model.route == nil)
  }
}
