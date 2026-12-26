#if os(macOS)
import AppKit
import WebKit

@MainActor
final class ExternalURLHandler {
  private struct Permission: Hashable {
    let origin: String
    let scheme: String
    let application: URL
  }

  // TODO: Figure out how to persist this.
  private var permissions: Set<Permission> = []
  private var isPrompting = false

  private let internalSchemes: Set<String> = [
    "http",
    "https",
    "file",
    "about",
    "data",
    "blob",
    "javascript",
    "ws",
    "wss"
  ]

  private let blockedSchemes: Set<String> = [
    "x-apple.systempreferences"
  ]

  /// Returns true if the URL should not be handled by WebKit.
  func shouldIntercept(_ url: URL) -> Bool {
    guard let scheme = url.scheme?.lowercased() else {
      return false
    }

    return !internalSchemes.contains(scheme)
  }

  func open(
    _ url: URL,
    from sourceOrigin: WKSecurityOrigin,
    in window: NSWindow?,
    isPrivate: Bool = false
  ) async {
    guard
      let scheme = url.scheme?.lowercased(),
      shouldIntercept(url),
      !blockedSchemes.contains(scheme),
      !isPrompting
    else {
      return
    }

    let workspace = NSWorkspace.shared

    guard let appURL = workspace.urlForApplication(toOpen: url) else {
      // No registered application for this URL.
      return
    }

    let origin = originString(sourceOrigin)

    let permission = origin.map {
      Permission(
        origin: $0,
        scheme: scheme,
        application: appURL
      )
    }

    if
      !isPrivate,
      let permission,
      permissions.contains(permission)
    {
      await launch(url, using: appURL)
      return
    }

    guard let window, window.attachedSheet == nil else {
      return
    }

    let appName =
      Bundle(url: appURL)?
        .object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
      ?? Bundle(url: appURL)?
        .object(forInfoDictionaryKey: "CFBundleName") as? String
      ?? appURL.deletingPathExtension().lastPathComponent

    let alert = NSAlert()

    alert.messageText = "Open \(appName)?"
    alert.informativeText = "\(origin ?? "This page") wants to open \(appName)."

    alert.icon = workspace.icon(forFile: appURL.path)

    alert.addButton(withTitle: "Open \(appName)")
    alert.addButton(withTitle: "Cancel")

    alert.showsSuppressionButton = permission != nil && !isPrivate

    alert.suppressionButton?.title = "Always allow this site to open \(appName)"

    // Make cancellation the default keyboard action.
    alert.buttons[0].keyEquivalent = ""
    alert.buttons[1].keyEquivalent = "\r"

    isPrompting = true
    let response = await alert.beginSheetModal(for: window)
    isPrompting = false

    guard response == .alertFirstButtonReturn else {
      return
    }

    if
      alert.showsSuppressionButton,
      alert.suppressionButton?.state == .on,
      let permission
    {
      permissions.insert(permission)
    }

    await launch(url, using: appURL)
  }

  private func launch(_ url: URL, using appURL: URL) async {
    let configuration = NSWorkspace.OpenConfiguration()
    configuration.activates = true

    do {
      _ = try await NSWorkspace.shared.open(
        [url],
        withApplicationAt: appURL,
        configuration: configuration
      )
    } catch {
      // Replace with your browser's error reporting.
      print("Failed to open external application: \(error)")
    }
  }

  private func originString(
    _ origin: WKSecurityOrigin
  ) -> String? {
    let scheme = origin.protocol.lowercased()

    guard scheme == "https" || scheme == "http", !origin.host.isEmpty else {
      return nil
    }

    var components = URLComponents()
    components.scheme = scheme
    components.host = origin.host.lowercased()

    let defaultPort = scheme == "https" ? 443 : 80

    if origin.port != 0 && origin.port != defaultPort {
      components.port = origin.port
    }

    return components.string
  }

  func resetPermissions() {
    permissions.removeAll()
  }
}

#endif