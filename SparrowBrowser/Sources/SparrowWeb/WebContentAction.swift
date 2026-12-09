import SparrowUIFoundation

@MainActor
public enum WebContentAction {
  case close
  case createdNew(WebContent, modifierFlags: Keystroke.ModifierFlags)
  case downloadStarting(WebDownload)
}