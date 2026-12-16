import SwiftUI
import UIKit

/// Entry point of the share extension: «Спрятать в сейф» or «Сжать» for photos and videos
/// shared from Photos (or anywhere else).
final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        VaultStore.clearScratch()
        let providers = (extensionContext?.inputItems as? [NSExtensionItem] ?? [])
            .flatMap { $0.attachments ?? [] }
        let root = ShareFlowView(providers: providers) { [weak self] in
            VaultStore.clearScratch()
            self?.extensionContext?.completeRequest(returningItems: nil)
        }
        let host = UIHostingController(rootView: root)
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.view.backgroundColor = .clear
        view.addSubview(host.view)
        host.didMove(toParent: self)
    }
}
