import Foundation

/// Where we open a link from the chat.
enum LinkDestination: Equatable {
  case inAppBrowser
  case system
  case ignored

  init(url: URL) {
    switch url.scheme?.lowercased() {
    case "http", "https":
      // SFSafariViewController raises an exception for any other scheme, so we compare the scheme
      // exactly.
      self = .inAppBrowser

    case "mailto", "tel":
      self = .system

    default:
      // WebKit reports a link that a script clicks like a link the user taps, also for a script in
      // an iframe. We ignore every other scheme, so that embedded content can't open a deeplink
      // of the host app or of another app.
      self = .ignored
    }
  }
}
