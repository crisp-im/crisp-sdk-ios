import CrispChatBoxFFI
import Foundation
import WebKit

enum ChatNavigationDecision: Equatable {
  case allow
  case cancel
  case openExternally(URL)
}

extension WKNavigationAction {
  var crisp_chatNavigationDecision: ChatNavigationDecision {
    ChatNavigationDecision(
      navigationType: self.navigationType,
      // WebKit sets no target frame for a navigation that opens a new window. We treat it as a
      // navigation outside the main frame, so that WebKit asks our UI delegate to open the link.
      targetsMainFrame: self.targetFrame?.isMainFrame ?? false,
      url: self.request.url,
    )
  }
}

@MainActor extension ChatNavigationDecision {
  init(navigationType: WKNavigationType, targetsMainFrame: Bool, url: URL?) {
    if navigationType == .linkActivated, let url {
      self = .openExternally(url)
    } else if targetsMainFrame, url?.crisp_isChatPage != true {
      // The web client never navigates the main frame away from the chat page. We cancel any such
      // navigation, because WebKit would attach our message handlers to the page it leads to.
      self = .cancel
    } else {
      self = .allow
    }
  }
}

@MainActor private extension URL {
  var crisp_isChatPage: Bool {
    self.scheme?.lowercased() == LocalFileSchemeHandler.scheme
      && self.host == LocalFileSchemeHandler.host
  }
}
