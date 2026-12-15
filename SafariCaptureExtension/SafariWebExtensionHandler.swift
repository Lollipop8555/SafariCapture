import SafariServices
import os.log

final class SafariWebExtensionHandler: NSObject, NSExtensionRequestHandling {

    func beginRequest(with context: NSExtensionContext) {
        let request = context.inputItems.first as? NSExtensionItem

        let message: [String: Any]
        if let payload = request?.userInfo?[SFExtensionMessageKey] as? [String: Any] {
            message = payload
        } else {
            message = [:]
        }

        DispatchQueue.global(qos: .userInitiated).async {
            let response = ScreenshotService.handle(message: message)

            let reply = NSExtensionItem()
            reply.userInfo = [SFExtensionMessageKey: response]
            DispatchQueue.main.async {
                context.completeRequest(returningItems: [reply], completionHandler: nil)
            }
        }
    }
}
