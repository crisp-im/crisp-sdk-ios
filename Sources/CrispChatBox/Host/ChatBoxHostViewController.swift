import CrispChatBoxFFI
import CrispDomain
import CrispLogging
import CrispUtils
import SafariServices
import UIKit
import UniformTypeIdentifiers
import WebKit

final class ChatBoxHostViewController: ContainerViewController {
  private let model: ChatBoxHostModel
  private let config: ChatViewConfiguration
  private var webView: ChatWebView?
  private var keyboardFrame: CGRect?

  private var overlayViewController: UIViewController?

  private var cancellables = Set<AnyCancellable>()

  init(model: ChatBoxHostModel, config: ChatViewConfiguration) {
    self.model = model
    self.config = config

    super.init()

    NotificationCenter.default.addObserver(
      forName: UIMenuController.willHideMenuNotification,
      object: nil,
      queue: nil,
    ) { [weak self] _ in
      Task { @MainActor in
        self?.webView?.disabledActions = []
        model.onMenuDismissed()
      }
    }.store(in: &self.cancellables)
  }

  override func viewDidLoad() {
    super.viewDidLoad()

    do {
      try self.installWebView()
    } catch {
      self.model.onError(error)
    }

    self.model.onRouteChange = { [weak self] in
      self?.handleRouteChange()
    }

    self.model.onClose = { [weak self] in
      self?.dismiss(animated: true)
    }

    self.model.onLoadTemplate = { [weak self, weak model] template in
      do throws(CrispHostError) {
        try self?.load(template: template)
      } catch {
        model?.onError(error)
      }
    }
  }

  override func viewWillLayoutSubviews() {
    super.viewWillLayoutSubviews()

    guard let screen = self.view.window?.screen else { return }

    // UIKit gives the keyboard frame in screen coordinates.
    let overlap = self.keyboardFrame.map { frame -> CGFloat in
      let bounds = self.view.bounds
      let covered = bounds.intersection(self.view.convert(frame, from: screen.coordinateSpace))
      // We count only a keyboard that reaches our bottom edge. A floating keyboard on iPad
      // doesn't, and UIKit can report a hidden keyboard at the top of the screen when Prefer
      // Cross-Fade Transitions is on.
      guard !covered.isEmpty, covered.maxY >= bounds.maxY - 1 else { return 0 }
      return covered.height
    } ?? 0

    self.webView?.keyboardOverlap = overlap
  }

  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)

    // We have to wait until viewWillAppear to start the chat (which loads the HTML) since we need
    // to know if we're being presented or not to properly configure the JS widget. The same goes
    // for updating the state:
    // The Loading- and FailureViewControllers show a cancel button conditionally if we're being
    // presented, since these buttons otherwise wouldn't do anything because we have no means of
    // dismissing a non(-modally)-presented ViewController.

    self.model.onAppear(isPresented: self.presentingViewController != nil)

    self.model.onStateChange = { [weak self] in
      self?.handleStateChange()
    }

    self.handleStateChange()

    // UIKit runs no layout pass when the view comes back unchanged, so we request one to apply
    // keyboard changes that happened while the view was off screen.
    self.view.setNeedsLayout()
  }
}

private extension ChatBoxHostViewController {
  func handleStateChange() {
    // Mask the web view with `alpha`, not `isHidden`: a hidden WKWebView is treated as
    // non-visible, so WebKit suspends its rendering and iOS may reap its WebContent
    // process — either of which leaves a blank surface once it's revealed. Keeping it at
    // alpha 0 behind the opaque loading/failure overlays lets it keep rendering.
    switch self.model.state {
    case .pending:
      self.contentViewController = nil
      self.webView?.alpha = 0

    case let .loading(model):
      self.contentViewController = LoadingViewController(model: model)
      self.webView?.alpha = 0

    case .loaded:
      self.revealWebView()

    case let .error(model):
      self.contentViewController = FailureViewController(model: model)
      self.webView?.alpha = 0
    }
  }

  func revealWebView() {
    guard
      let loadingCtrl = self.contentViewController as? LoadingViewController,
      self.view.window != nil
    else {
      self.contentViewController = nil
      self.webView?.alpha = 1
      return
    }

    UIView.animate(
      withDuration: LoadingViewController.fadeDuration,
      delay: 0,
      options: [.curveEaseInOut, .allowUserInteraction],
      animations: {
        self.webView?.alpha = 1
        loadingCtrl.view.alpha = 0
      },
      completion: { [weak self, weak loadingCtrl] _ in
        // Skip if the state changed meanwhile, the overlay has then already been replaced
        guard
          let self,
          let loadingCtrl,
          self.contentViewController === loadingCtrl
        else {
          return
        }
        self.contentViewController = nil
      },
    )
  }

  func handleRouteChange() {
    if let overlayViewController {
      overlayViewController.willMove(toParent: nil)
      overlayViewController.view.removeFromSuperview()
      overlayViewController.removeFromParent()
    }

    self.overlayViewController = nil

    switch self.model.route {
    case let .externalURL(url):
      let ctrl = SFSafariViewController(url: url)
      self.present(ctrl, animated: true)

    case let .downloading(model):
      let ctrl = DownloadProgressViewController(model: model)
      self.overlayViewController = ctrl
      ctrl.view.frame = self.view.bounds
      self.addChild(ctrl)
      self.view.addSubview(ctrl.view)
      ctrl.didMove(toParent: self)

      var excludedActivityTypes: [UIActivity.ActivityType] = [
        .addToReadingList,
      ]
      if #available(iOS 16.4, *) {
        excludedActivityTypes.append(.addToHomeScreen)
      }

      let activityVC = UIActivityViewController(
        activityItems: [model.itemProvider],
        applicationActivities: nil,
      )
      activityVC.excludedActivityTypes = excludedActivityTypes

      activityVC.completionWithItemsHandler = { [weak self, weak model] _, _, _, _ in
        self?.model.onDownloadFinished(error: model?.itemProvider.downloadError)
      }

      if UIDevice.current.userInterfaceIdiom == .pad {
        activityVC.modalPresentationStyle = .popover
        activityVC.popoverPresentationController?.sourceView = self.webView
        activityVC.popoverPresentationController?.sourceRect = CGRect(
          origin: model.origin,
          size: CGSize(width: 1, height: 1),
        )
      }

      self.present(activityVC, animated: true)

    case let .copyMessage(_, origin):
      guard let webView else { return }

      webView.disabledActions = [.cut, .paste, .select, .selectAll]

      let menu = UIMenuController.shared
      menu.menuItems = [
        UIMenuItem(
          title: NSLocalizedString(
            "sdk.action_copy",
            bundle: .module,
            value: "Copy",
            comment: "Copy-message context menu action",
          ),
          action: #selector(self.copyMessage),
        ),
      ]
      let rect = CGRect(
        origin: origin,
        size: CGSize(width: 1, height: 1),
      )
      menu.showMenu(from: webView, rect: rect)

    case .none:
      break
    }
  }

  func installWebView() throws(CrispHostError) {
    let schemeHandler: LocalFileSchemeHandler
    do {
      schemeHandler = try LocalFileSchemeHandler(baseDir: distBundleURL())
    } catch {
      throw .client(error)
    }

    let contentController = WKUserContentController()

    let configuration = WKWebViewConfiguration()
    configuration.userContentController = contentController
    configuration.setURLSchemeHandler(schemeHandler, forURLScheme: LocalFileSchemeHandler.scheme)
    configuration.allowsInlineMediaPlayback = true
    configuration.mediaTypesRequiringUserActionForPlayback = []
    if #available(iOS 14.0, *) {
      configuration.limitsNavigationsToAppBoundDomains = false
    }

    let webView = ChatWebView(frame: .zero, configuration: configuration)
    webView.translatesAutoresizingMaskIntoConstraints = false
    if #available(iOS 16.4, *) {
      webView.isInspectable = self.config.isInspectable
    }
    webView.navigationDelegate = self
    webView.uiDelegate = self
    webView.allowsLinkPreview = false
    webView.scrollView.contentInsetAdjustmentBehavior = .never
    webView.scrollView.alwaysBounceVertical = false
    if #available(iOS 17.4, *) {
      webView.scrollView.bouncesVertically = false
    }
    self.view.addSubview(webView)
    self.webView = webView

    let client = CrispClient(
      evaluator: webView.crisp_makeJSEvaluator(),
      events: .live(controller: contentController),
    )
    self.model.onClientInitialized(
      client,
      colorMode: self.config.colorMode,
    )

    NSLayoutConstraint.activate([
      webView.leadingAnchor.constraint(equalTo: self.view.leadingAnchor),
      webView.trailingAnchor.constraint(equalTo: self.view.trailingAnchor),
      webView.heightAnchor.constraint(equalTo: self.view.heightAnchor),
      webView.widthAnchor.constraint(equalTo: self.view.widthAnchor),
    ])

    // WebKit reports the web view's bottom safe area inset to the page as
    // `env(safe-area-inset-bottom)`, and the web client pads the composer by it. UIKit doesn't
    // reduce that inset when the keyboard covers a tab bar, so the page would show a gap above the
    // keyboard. We track the keyboard frame so that the web view can subtract the covered height.
    NotificationCenter.default.addObserver(
      forName: UIResponder.keyboardWillChangeFrameNotification,
      object: nil,
      queue: nil,
    ) { [weak self] notification in
      guard
        let endFrame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect
      else {
        return
      }

      MainActor.assumeIsolated {
        guard let self else { return }

        // We store the frame even while our view is off screen, so that the next layout pass
        // after the view comes back uses the current keyboard.
        self.keyboardFrame = endFrame
        guard self.view.window != nil else { return }

        // We lay out immediately so that WebKit gets the new inset while the keyboard animates,
        // not after the animation ends.
        self.view.setNeedsLayout()
        self.view.layoutIfNeeded()
      }
    }.store(in: &self.cancellables)
  }

  func load(template: String) throws(CrispHostError) {
    guard let webView else {
      throw .webViewNotInstalled
    }

    guard let baseURL = URL(
      string: "\(LocalFileSchemeHandler.scheme)://\(LocalFileSchemeHandler.host)/",
    ) else {
      fatalError("Could not construct baseURL")
    }

    // We introduce our own URL scheme to prevent CORS errors
    webView.loadHTMLString(template, baseURL: baseURL)
  }

  @objc func copyMessage() {
    self.model.onCopyMessageButtonPressed()
  }
}

extension ChatBoxHostViewController: WKNavigationDelegate {
  func webView(_: WKWebView, didFinish _: WKNavigation) {}

  func webViewWebContentProcessDidTerminate(_: WKWebView) {
    self.model.onWebContentProcessTerminated()
  }

  func webView(
    _ webView: WKWebView,
    decidePolicyFor navigationAction: WKNavigationAction,
  ) async -> WKNavigationActionPolicy {
    switch navigationAction.crisp_chatNavigationDecision {
    case .allow:
      return .allow

    case .cancel:
      log.warn("Cancelled a navigation of the chat's main frame away from the chat page.")
      return .cancel

    case let .openExternally(url):
      self.model.onExternalLinkTapped(url: url)
      return .cancel
    }
  }

  func webView(
    _: WKWebView,
    decidePolicyFor navigationResponse: WKNavigationResponse,
  ) async -> WKNavigationResponsePolicy {
    // WebKit can't display this response, and the chat has no UI to save it as a file, so we
    // cancel it.
    guard navigationResponse.canShowMIMEType else {
      log.warn("Cancelled a response that the chat's web view can't display.")
      return .cancel
    }

    return .allow
  }
}

extension ChatBoxHostViewController: WKUIDelegate {
  func webView(
    _: WKWebView,
    createWebViewWith _: WKWebViewConfiguration,
    for navigationAction: WKNavigationAction,
    windowFeatures _: WKWindowFeatures,
  ) -> WKWebView? {
    guard let url = navigationAction.request.url else {
      return nil
    }
    self.model.onExternalLinkTapped(url: url)
    return nil
  }

  @available(iOS 15.0, *)
  func webView(
    _: WKWebView,
    decideMediaCapturePermissionsFor origin: WKSecurityOrigin,
    initiatedBy _: WKFrameInfo,
    type _: WKMediaCaptureType,
  ) async -> WKPermissionDecision {
    // The chatbox is only ever served from our own bundle over the custom scheme,
    // so grant camera/microphone capture (used for calls) to that origin only.
    origin.protocol == LocalFileSchemeHandler.scheme ? .grant : .deny
  }
}
