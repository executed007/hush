import Foundation

public let whatsAppHost = "web.whatsapp.com"

public enum LinkAction { case stay, openInBrowser, block }

public func linkAction(for url: URL) -> LinkAction {
    switch url.scheme?.lowercased() {
    case "https" where url.host?.lowercased() == whatsAppHost: return .stay
    case "http", "https": return .openInBrowser
    default: return .block
    }
}
