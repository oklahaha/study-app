import SafariServices
import SwiftUI

struct SafariDestination: Identifiable {
    let url: URL
    var id: URL { url }
}

/// Presents an http(s) reference link inside the app without kicking the user out to Safari.
struct SafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
    }

    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}
