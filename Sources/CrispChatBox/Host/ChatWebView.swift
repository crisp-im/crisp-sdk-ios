import UIKit
import WebKit

final class ChatWebView: WKWebView {
  enum Action {
    case cut
    case paste
    case select
    case selectAll
  }

  var disabledActions = Set<Action>()

  /// The height at the bottom of the web view that the keyboard covers. We subtract it from the
  /// bottom safe area inset, so that WebKit sets `env(safe-area-inset-bottom)` in the page only to
  /// the part of the inset that stays visible above the keyboard.
  var keyboardOverlap: CGFloat = 0 {
    didSet {
      if self.keyboardOverlap != oldValue {
        // WebKit reads the insets again when they change, so we notify it ourselves because
        // UIKit sees no change.
        self.safeAreaInsetsDidChange()
      }
    }
  }

  override var safeAreaInsets: UIEdgeInsets {
    var insets = super.safeAreaInsets
    insets.bottom = max(0, insets.bottom - self.keyboardOverlap)
    return insets
  }

  /// Hide the inputAccessoryView with its prev/next buttons which gives away that this
  /// is a web page.
  override var inputAccessoryView: UIView? {
    nil
  }

  /// Allows us to hide default menu items when displaying the "Copy" menu for
  /// a long-pressed message.
  override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
    if action == #selector(cut(_:)), self.disabledActions.contains(.cut) {
      return false
    }
    if action == #selector(paste(_:)), self.disabledActions.contains(.paste) {
      return false
    }
    if action == #selector(select(_:)), self.disabledActions.contains(.select) {
      return false
    }
    if action == #selector(selectAll(_:)), self.disabledActions.contains(.selectAll) {
      return false
    }
    return super.canPerformAction(action, withSender: sender)
  }
}
