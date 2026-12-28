import Foundation

/// The extension's scripts talk to the server themselves, so there is nothing to answer here.
final class SafariHandler: NSObject, NSExtensionRequestHandling {
    func beginRequest(with context: NSExtensionContext) { context.completeRequest(returningItems: nil) }
}
