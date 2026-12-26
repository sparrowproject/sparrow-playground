#if os(macOS)
import Combine
import SparrowUIFoundation
import WebKit

final class WebContentWK: NSObject, WebContent {
  typealias Dependencies = WebHistoryProviding

  init(
    dependencies: Dependencies,
    configuration: WKWebViewConfiguration,
    model: WebContentModel,
  ) {
    // TODO: Setup properly.
    self.dependencies = dependencies
    self.model = model
    webView = .init(frame: .zero, configuration: configuration)

    super.init()

    webView.allowsMagnification = true
    webView.navigationDelegate = self
    webView.uiDelegate = self
    webView.perform(NSSelectorFromString("_setIconLoadingDelegate:"), with: self)

    if let interactionState = model.interactionState {
      webView.interactionState = interactionState
    } else if let url = model.url {
      load(url: url)
    }

    // This must come last as it will overwrite model fields.
    setUpObservers()
  }

  let webView: WKWebView
  let model: WebContentModel
  var action: ((WebContentAction) -> Void)?

  var backForwardList: any WebContentBackForwardList {
    webView.backForwardList
  }

  var isForeground = false {
    didSet {
      updateInteractionState()
    }
  }

  func load(url: URL) {
    // TODO: Handle case of provisional URL during loading.
    webView.load(.init(url: url))
  }

  var inputDisabled = false {
    didSet {
      guard inputDisabled != oldValue else { return }
      let selector = NSSelectorFromString("_setIgnoresMouseMoveEvents:")
      guard webView.responds(to: selector), let implementation = webView.method(for: selector) else {
        return
      }
      // This private setter takes a BOOL, so it cannot be invoked with perform(_:with:).
      typealias Setter = @convention(c) (AnyObject, Selector, Bool) -> Void
      let setter = unsafeBitCast(implementation, to: Setter.self)
      setter(webView, selector, inputDisabled)
    }
  }

  func goBack() {
    webView.goBack()
  }

  func goForward() {
    webView.goForward()
  }

  func goTo(_ item: WebContentBackForwardListItem) {
    webView.go(to: item as! WKBackForwardListItem)
  }

  func reload() {
    webView.reload()
  }

  func stop() {
    webView.stopLoading()
  }

  func find(_ string: String, backwards: Bool, completion: @escaping (Bool) -> Void) {
    guard !string.isEmpty else {
      // TODO: Clear the selection!
      completion(false)
      return
    }
    let config = WKFindConfiguration()
    config.backwards = backwards
    config.caseSensitive = false
    config.wraps = true
    webView.find(
      string,
      configuration: config,
      completionHandler: { result in
        completion(result.matchFound)
      },
    )
  }

  private static let externalURLHandler = ExternalURLHandler()
  private var bag = Set<AnyCancellable>()
  private let dependencies: Dependencies

  private func setUpObservers() {
    webView.publisher(for: \.url, options: [.initial, .new])
      .sink { [model, weak self] in
        model.url = $0
        self?.updateInteractionState()
      }
      .store(in: &bag)

    webView.publisher(for: \.title, options: [.initial, .new])
      .sink { [model] in
        model.title = $0
      }
      .store(in: &bag)

    Publishers.CombineLatest(
      webView.publisher(for: \.isLoading, options: [.initial, .new]),
      webView.publisher(for: \.estimatedProgress, options: [.initial, .new]),
    )
    .sink { [model] in
      model.loadingProgress = $0 ? $1 : nil
    }
    .store(in: &bag)

    webView.publisher(for: \.canGoBack, options: [.initial, .new])
      .sink { [model, weak self] in
        model.canGoBack = $0
        self?.updateInteractionState()
      }
      .store(in: &bag)

    webView.publisher(for: \.canGoForward, options: [.initial, .new])
      .sink { [model, weak self] in
        model.canGoForward = $0
        self?.updateInteractionState()
      }
      .store(in: &bag)
  }

  private func updateInteractionState() {
    model.interactionState = webView.interactionState as? Data
  }
}

extension WebContentWK: WKNavigationDelegate {
  func webView(
    _ webView: WKWebView,
    didStartProvisionalNavigation navigation: WKNavigation!
  ) {
    // print(">>> started:", webView.url as Any)
  }

  func webView(
    _ webView: WKWebView,
    decidePolicyFor navigationAction: WKNavigationAction,
    decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
  ) {
    // Make sure downloads are not interfered with.
    guard !navigationAction.shouldPerformDownload else {
      decisionHandler(.download)
      return
    }

    if
      let url = navigationAction.request.url,
      Self.externalURLHandler.shouldIntercept(url)
    {
      let origin = navigationAction.sourceFrame.securityOrigin
      let window = webView.window

      // TODO: This should be handled by sending up an action instead.

      Task { @MainActor in
        await Self.externalURLHandler.open(
          url,
          from: origin,
          in: window
        )
      }

      decisionHandler(.cancel)
      return
    }

    // Redirect Cmd/Shift link clicks.
    if
      navigationAction.navigationType == .linkActivated,
      navigationAction.targetFrame === navigationAction.sourceFrame,
      (navigationAction.modifierFlags.contains(.command) || navigationAction.modifierFlags.contains(.shift))
    {
      decisionHandler(.cancel)
      let newWebView = (self as WKUIDelegate).webView?(
        webView,
        createWebViewWith: webView.configuration,
        for: navigationAction,
        windowFeatures: WKWindowFeatures(),
      )
      newWebView?.load(navigationAction.request)
    } else { 
      decisionHandler(.allow)
    }
  }

  func webView(
    _ webView: WKWebView,
    decidePolicyFor navigationResponse: WKNavigationResponse,
    decisionHandler: @escaping @MainActor @Sendable (WKNavigationResponsePolicy) -> Void
  ) {
    if navigationResponse.canShowMIMEType {
      decisionHandler(.allow)
    } else {
      decisionHandler(.download)
    }
  }

  func webView(
    _ webView: WKWebView,
    didCommit navigation: WKNavigation!
  ) {
    // print(">>> committed:", webView.url as Any)
  }

  func webView(
    _ webView: WKWebView,
    didFinish navigation: WKNavigation!
  ) {
    // print(">>> finished:", webView.url as Any)
    updateInteractionState()
  }

  func webView(
    _ webView: WKWebView,
    didFailProvisionalNavigation navigation: WKNavigation!,
    withError error: Error
  ) {
    print(">>> PROVISIONAL ERROR:", error)
  }

  func webView(
      _ webView: WKWebView,
      didFail navigation: WKNavigation!,
      withError error: Error
  ) {
    print(">>> NAVIGATION ERROR:", error)
  }

  func webView(
    _ webView: WKWebView,
    navigationResponse: WKNavigationResponse,
    didBecome download: WKDownload
  ) {
    print(">>> navigationResponse didBecome download")
    action?(.downloadStarting(WrappedDownload(download: download)))
  }

  func webView(
    _ webView: WKWebView,
    navigationAction: WKNavigationAction,
    didBecome download: WKDownload
  ) {
    print(">>> navigationAction didBecome download")
    action?(.downloadStarting(WrappedDownload(download: download)))
  }

  // This private selector is implemented so we can learn when the URL of the
  // page changes without the underlying document changing. This way we can
  // associate the new page URL with the same favicon.
  @objc(_webView:navigation:didSameDocumentNavigation:)
  func _webView(
      _ webView: WKWebView,
      navigation: WKNavigation?,
      didSameDocumentNavigation type: Int
  ) {
    if let pageURL = webView.url, let faviconURL = model.faviconURL {
      dependencies.webHistory.storeFaviconURL(
        faviconURL,
        forPageURL: pageURL,
        withColorScheme: .from(webView.effectiveAppearance),
      )
    }
  }

  @objc(_webView:contextMenuDidCreateDownload:)
  func _webView(
      _ webView: WKWebView,
      contextMenuDidCreateDownload download: WKDownload
  ) {
    print(">>> contextMenuDidCreateDownload")
    action?(.downloadStarting(WrappedDownload(download: download)))
  }
}

extension WebContentWK: WKUIDelegate {
  func webView(
    _ webView: WKWebView,
    runJavaScriptAlertPanelWithMessage message: String,
    initiatedByFrame frame: WKFrameInfo,
    completionHandler: @escaping @MainActor () -> Void
  ) {
    guard let window = webView.window else {
      completionHandler()
      return
    }

    let alert = javaScriptAlert(message: message, frame: frame)
    alert.beginSheetModal(for: window) { _ in
      completionHandler()
    }
  }

  func webView(
    _ webView: WKWebView,
    runJavaScriptConfirmPanelWithMessage message: String,
    initiatedByFrame frame: WKFrameInfo,
    completionHandler: @escaping @MainActor (Bool) -> Void
  ) {
    guard let window = webView.window else {
      completionHandler(false)
      return
    }

    let alert = javaScriptAlert(message: message, frame: frame)
    alert.addButton(withTitle: "Cancel")
    alert.beginSheetModal(for: window) { response in
      completionHandler(response == .alertFirstButtonReturn)
    }
  }

  func webView(
    _ webView: WKWebView,
    runJavaScriptTextInputPanelWithPrompt prompt: String,
    defaultText: String?,
    initiatedByFrame frame: WKFrameInfo,
    completionHandler: @escaping @MainActor (String?) -> Void
  ) {
    guard let window = webView.window else {
      completionHandler(nil)
      return
    }

    let alert = javaScriptAlert(message: prompt, frame: frame)
    alert.addButton(withTitle: "Cancel")
    let textField = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
    textField.stringValue = defaultText ?? ""
    alert.accessoryView = textField
    alert.window.initialFirstResponder = textField
    alert.beginSheetModal(for: window) { response in
      completionHandler(response == .alertFirstButtonReturn ? textField.stringValue : nil)
    }
  }

  private func javaScriptAlert(message: String, frame: WKFrameInfo) -> NSAlert {
    let alert = NSAlert()
    alert.alertStyle = .informational
    alert.messageText = frame.request.url?.host ?? "JavaScript"
    alert.informativeText = message
    alert.addButton(withTitle: "OK")
    return alert
  }

  func webView(
    _ webView: WKWebView,
    runOpenPanelWith parameters: WKOpenPanelParameters,
    initiatedByFrame frame: WKFrameInfo,
    completionHandler: @escaping @MainActor @Sendable ([URL]?) -> Void
  ) {
    guard let window = webView.window else {
      completionHandler(nil)
      return
    }

    let panel = NSOpenPanel()
    panel.allowsMultipleSelection = parameters.allowsMultipleSelection
    panel.canChooseDirectories = parameters.allowsDirectories
    panel.canChooseFiles = !parameters.allowsDirectories
    panel.beginSheetModal(for: window) { response in
      completionHandler(response == .OK ? panel.urls : nil)
    }
  }

  func webView(
    _ webView: WKWebView,
    createWebViewWith configuration: WKWebViewConfiguration,
    for navigationAction: WKNavigationAction,
    windowFeatures: WKWindowFeatures
  ) -> WKWebView? {
    guard let action else { return nil }

    let webContent = WebContentWK(
      dependencies: dependencies,
      configuration: configuration,
      model: .init(),
    )
    action(.createdNew(webContent, modifierFlags: navigationAction.modifierFlags))
    return webContent.webView
  }

  func webViewDidClose(_ webView: WKWebView) {
    print(">>> webViewDidClose")
    action?(.close)
  }

  @objc(_webView:saveDataToFile:suggestedFilename:mimeType:originatingURL:)
  func webView(
    _ webView: WKWebView,
    saveDataToFile data: Data,
    suggestedFilename: String,
    mimeType _: String,
    originatingURL: URL
  ) {
    print(">>> saveDataToFile")
    action?(.downloadStarting(DataDownload(
      data: data,
      suggestedFilename: suggestedFilename,
      sourceURL: originatingURL,
    )))
  }
}

extension WebContentWK {
  /// Support `window.print()`.
  /// The frame is WebKit's private _WKFrameHandle, passed through unchanged.
  @objc(_webView:printFrame:)
  func _webView(_ webView: WKWebView, printFrame frame: NSObject) {
    let selector = NSSelectorFromString("_printOperationWithPrintInfo:forFrame:")
    guard webView.responds(to: selector) else { return }
    guard let operation = webView.perform(
      selector,
      with: NSPrintInfo.shared,
      with: frame,
    )?.takeUnretainedValue() as? NSPrintOperation else { return }

    operation.run()
  }
}

// These declarations mirror WebKit's private _WKIconLoadingDelegate protocol.
// Keeping them here avoids depending on private SDK headers while still exposing
// the Objective-C selector WebKit looks up on its delegate.
@objc(_WKIconLoadingDelegate)
@MainActor
private protocol WKIconLoadingDelegate: NSObjectProtocol {
  @objc(webView:shouldLoadIconWithParameters:completionHandler:)
  optional func webView(
    _ webView: WKWebView,
    shouldLoadIconWithParameters parameters: NSObject,
    completionHandler: @escaping (@escaping (Data) -> Void) -> Void
  )
}

extension WebContentWK: WKIconLoadingDelegate {
  func webView(
    _ webView: WKWebView,
    shouldLoadIconWithParameters parameters: NSObject,
    completionHandler: @escaping (@escaping (Data) -> Void) -> Void
  ) {
    guard
      let pageURL = webView.url,
      let faviconURL = parameters.value(forKey: "url") as? URL
    else {
      completionHandler { _ in }
      return
    }

    completionHandler { [weak self] data in
      guard let self else { return }

      Task<Void, Never> {
        // Avoid redundant work. Assume the data for a given favicon URL is idempotent.
        // TODO: Figure out a way to ensure that old images get replaced, and minimize
        // the work done here.
        if await dependencies.webHistory.queryImage(forFaviconURL: faviconURL) == nil {
          dependencies.webHistory.storeImage(
            DecodingImageProvider(data: data, codec: ImageCodecs.lossless),
            forFaviconURL: faviconURL
          )
        }
        dependencies.webHistory.storeFaviconURL(
          faviconURL,
          forPageURL: pageURL,
          withColorScheme: .from(webView.effectiveAppearance),
        )
        model.faviconURL = faviconURL
      }
    }
  }
}

extension WKBackForwardListItem: WebContentBackForwardListItem {}
extension WKBackForwardList: WebContentBackForwardList {}

#endif
