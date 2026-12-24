import EcoFlow
import StationUI
import SwiftUI
import WebKit

/// Accounts live in one of two regions, and each has its own sign-in page.
enum EcoFlowRegion {
    case europe, america

    /// By the time zone: many people outside the US keep the American formats in System Settings.
    static var likely: Self { TimeZone.current.identifier.hasPrefix("America/") ? .america : .europe }

    var other: Self { self == .europe ? .america : .europe }
    var name: Phrase { self == .europe ? .regionEurope : .regionAmerica }

    /// EcoFlow's own "Sign in with Apple". It goes on to appleid.apple.com and comes back to EcoFlow's site.
    var appleSignIn: URL {
        let (server, site) = self == .europe ? ("api-e", "eu") : ("api-a", "us")
        return URL(string: "https://\(server).ecoflow.com/auth/oauth/webLogin/apple4website?returnTo=https://\(site).ecoflow.com/")!
    }
}

/// What the web view tells the window around it.
struct WebPageStatus: Equatable {
    var host = ""
    var isLoading = true
    var error: String?
}

/// Shows EcoFlow's sign-in until the site knows the account. The app reads nothing of the page but the account cookie,
/// and all cookies are gone when the view closes.
struct EcoFlowWebPage: NSViewRepresentable {
    let region: EcoFlowRegion
    let crashMessage: String
    @Binding var status: WebPageStatus
    let onAccountID: (String) -> Void

    /// A sign-in window has no business on other sites.
    nonisolated static func isAllowed(_ url: URL) -> Bool {
        let host = ".\(url.host() ?? "")"
        return url.scheme == "https" && (host.hasSuffix(".ecoflow.com") || host.hasSuffix(".apple.com"))
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        view.load(URLRequest(url: region.appleSignIn))
        context.coordinator.watchCookies(of: view)
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) { context.coordinator.page = self }

    static func dismantleNSView(_ view: WKWebView, coordinator: Coordinator) {
        coordinator.stopWatching()
        view.navigationDelegate = nil
        view.stopLoading()
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        var page: EcoFlowWebPage
        private var watch: Task<Void, Never>?

        init(_ page: EcoFlowWebPage) { self.page = page }

        /// Looks once a second: an observer of the cookie store stops getting calls after the first few.
        func watchCookies(of view: WKWebView) {
            let store = view.configuration.websiteDataStore.httpCookieStore
            watch = Task { [weak self] in
                while !Task.isCancelled, self != nil {
                    let ids = await store.allCookies().lazy.compactMap {
                        AccountCookie.accountID(name: $0.name, domain: $0.domain, value: $0.value)
                    }
                    if let id = ids.first(where: AccountLink.isAccountID), !Task.isCancelled {
                        self?.page.onAccountID(id)
                        return
                    }
                    try? await Task.sleep(for: .seconds(1))
                }
            }
        }

        func stopWatching() { watch?.cancel() }

        func webView(_ view: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard action.targetFrame?.isMainFrame == true, let url = action.request.url else { return .allow }
            return EcoFlowWebPage.isAllowed(url) ? .allow : .cancel
        }

        func webView(_ view: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            page.status.isLoading = true
            page.status.error = nil
        }

        func webView(_ view: WKWebView, didCommit navigation: WKNavigation!) { page.status.host = view.url?.host() ?? "" }
        func webView(_ view: WKWebView, didFinish navigation: WKNavigation!) { page.status.isLoading = false }

        func webView(_ view: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) { fail(error) }
        func webView(_ view: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
            fail(error)
        }

        /// Without this the window would stay empty.
        func webViewWebContentProcessDidTerminate(_ view: WKWebView) {
            page.status.isLoading = false
            page.status.error = page.crashMessage
        }

        private func fail(_ error: any Error) {
            page.status.isLoading = false
            // The rest means that another page took over or that the address was not allowed.
            let error = error as NSError
            if error.domain == NSURLErrorDomain, error.code != NSURLErrorCancelled {
                page.status.error = error.localizedDescription
            }
        }
    }
}
