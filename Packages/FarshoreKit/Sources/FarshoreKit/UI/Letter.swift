import LinkPresentation
import SwiftUI

/// The link to an island, on its way to somebody.
///
/// Only the link goes out. Some messengers take nothing that has a text with it. What it is called is for whoever sends it: left to itself the phone says that it is something
/// in iCloud.
final class Letter: NSObject, Identifiable, UIActivityItemSource {
    let link: URL, title: String

    init(_ link: URL, to title: String) { (self.link, self.title) = (link, title) }

    func activityViewControllerPlaceholderItem(_ controller: UIActivityViewController) -> Any { link }
    func activityViewController(_ controller: UIActivityViewController, itemForActivityType type: UIActivity.ActivityType?) -> Any? { link }
    func activityViewControllerLinkMetadata(_ controller: UIActivityViewController) -> LPLinkMetadata? {
        let paper = LPLinkMetadata()
        (paper.originalURL, paper.url, paper.title) = (link, link, title)
        paper.iconProvider = UIImage.gameIcon.map(NSItemProvider.init)
        return paper
    }
}

/// The phone's own page for sending something to somebody.
struct Sending: UIViewControllerRepresentable {
    let letter: Letter

    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: [letter], applicationActivities: nil) }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

extension UIImage {
    /// As it is on the home screen. The biggest comes last.
    static var gameIcon: UIImage? {
        let icon = (Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any])?["CFBundlePrimaryIcon"] as? [String: Any]
        return (icon?["CFBundleIconFiles"] as? [String])?.last.flatMap { UIImage(named: $0) }
    }
}
