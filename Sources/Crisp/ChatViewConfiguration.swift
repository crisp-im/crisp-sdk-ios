internal import CrispChatBox
import Foundation

/// Configuration options that control the appearance and behavior of a ChatViewController/ChatView.
public final class ChatViewConfiguration: Sendable {
  private struct Inner {
    var activatesTextFieldOnAppear: Bool
    var colorMode: ColorMode?
    var isInspectable: Bool
  }

  private let inner: LockIsolated<Inner>

  /// Determines whether the message input field automatically becomes first responder when the
  /// ChatViewController/ChatView appears. When set to `true`, the keyboard will be shown
  /// immediately after the ChatViewController/ChatView is presented. Default value is `true`.
  public var activatesTextFieldOnAppear: Bool {
    get { self.inner.activatesTextFieldOnAppear }
    set { self.inner.withValue { $0.activatesTextFieldOnAppear = newValue } }
  }

  /// Overrides the color mode set in the Crisp dashboard. Default value is `nil`, which keeps the
  /// dashboard's color mode.
  public var colorMode: ColorMode? {
    get { self.inner.colorMode }
    set { self.inner.withValue { $0.colorMode = newValue } }
  }

  /// Determines whether Safari's Web Inspector can attach to the chat's web view. Web Inspector
  /// can read the conversation and run JavaScript in the chat, so leave this off in builds you
  /// ship to the App Store. Takes effect for chats presented afterwards, on iOS 16.4 and later.
  /// Default value is `false`.
  @_documentation(visibility: private)
  public var isInspectable: Bool {
    get { self.inner.isInspectable }
    set { self.inner.withValue { $0.isInspectable = newValue } }
  }

  private init(activatesTextFieldOnAppear: Bool, colorMode: ColorMode?, isInspectable: Bool) {
    self.inner = .init(.init(
      activatesTextFieldOnAppear: activatesTextFieldOnAppear,
      colorMode: colorMode,
      isInspectable: isInspectable,
    ))
  }
}

public extension ChatViewConfiguration {
  static let `default` = ChatViewConfiguration(
    activatesTextFieldOnAppear: true,
    colorMode: nil,
    isInspectable: false,
  )
}

extension ChatViewConfiguration {
  var chatBoxConfiguration: CrispChatBox.ChatViewConfiguration {
    .init(
      activatesTextFieldOnAppear: self.activatesTextFieldOnAppear,
      colorMode: self.colorMode?.chatBoxColorMode,
      isInspectable: self.isInspectable,
    )
  }
}
