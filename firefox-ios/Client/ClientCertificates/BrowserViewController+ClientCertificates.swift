// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Shared
import WebKit

@MainActor
private final class PromptRecord {
    var wasAsked = false
}

extension BrowserViewController {
    func handleClientCertificateChallenge(
        _ challenge: URLAuthenticationChallenge,
        webView: WKWebView
    ) async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        guard let tab = tabManager[webView] else { return (.performDefaultHandling, nil) }

        let origin = ClientCertificateOrigin(host: challenge.protectionSpace.host,
                                             port: challenge.protectionSpace.port)
        let request = ClientCertificateRequest(
            origin: origin,
            mainFrameOrigin: ClientCertificateOrigin(url: webView.url),
            isPrivate: tab.isPrivate,
            isInSelectedTab: tabManager.selectedTab === tab
        )
        let prompt = PromptRecord()
        let response = await clientCertificateManager.response(to: request) { [weak self] origin, certificates in
            guard let self else { return nil }
            prompt.wasAsked = true
            return await ClientCertificatePrompt.ask(from: self,
                                                     windowUUID: self.windowUUID,
                                                     origin: origin,
                                                     certificates: certificates) {
                // A rebuilt web view sends its own challenge, which makes this one obsolete.
                self.tabManager.selectedTab === tab && tab.webView === webView
            }
        }

        // Declining isn't cancelling: sites where the certificate is optional must still load, and
        // WebKit reports a cancellation as `-999`, for which no error page is shown.
        switch response {
        case .notHandled:
            return (.performDefaultHandling, nil)
        case .notSent:
            recordClientCertificateAttempt(tab: tab, request: request, didSend: false)
            return (.performDefaultHandling, nil)
        case let .send(credential):
            recordClientCertificateAttempt(tab: tab, request: request, didSend: true)
            // Only once per prompt, so that a failing site can't cause a reload loop.
            if prompt.wasAsked, !webView.isLoading,
               let url = Self.clientCertificateRetryURL(currentURL: webView.url, origin: origin) {
                webView.load(URLRequest(url: url))
            }
            return (.useCredential, credential)
        }
    }

    /// The page to load again when it timed out, and showed an error, while the user was choosing.
    static func clientCertificateRetryURL(currentURL: URL?, origin: ClientCertificateOrigin) -> URL? {
        guard let currentURL,
              let internalURL = InternalURL(currentURL),
              internalURL.isErrorPage,
              let originalURL = internalURL.originalURLFromErrorPage,
              ClientCertificateOrigin(url: originalURL) == origin
        else { return nil }
        return originalURL
    }

    func clientCertificateDownloadAuthenticator(for tab: Tab?) -> ClientCertificateDownloadAuthenticator? {
        guard let tab else { return nil }
        return clientCertificateManager.downloadAuthenticator(isPrivate: tab.isPrivate)
    }

    /// Describes a failed page load in terms of client certificates when the site asked for one.
    func explainClientCertificateFailure(_ error: NSError, url: URL, tab: Tab) -> NSError {
        guard let attempt = tab.clientCertificateAttempt,
              let explained = attempt.explain(error,
                                              failingURL: url,
                                              certificateSentMessage: .ClientCertificates.Error.CertificateSent,
                                              notSentMessage: .ClientCertificates.Error.CertificateNotSent)
        else { return error }

        // The server may have rejected the certificate, so let the user pick again on reload.
        if attempt.didSendCertificate {
            clientCertificateManager.forgetChoice(for: attempt.origin)
        }
        tab.clientCertificateAttempt = nil
        return explained
    }

    private func recordClientCertificateAttempt(tab: Tab, request: ClientCertificateRequest, didSend: Bool) {
        guard request.origin == request.mainFrameOrigin else { return }
        let didSendEarlier = tab.clientCertificateAttempt?.origin == request.origin
            && tab.clientCertificateAttempt?.didSendCertificate == true
        tab.clientCertificateAttempt = ClientCertificateNavigationAttempt(
            origin: request.origin,
            didSendCertificate: didSend || didSendEarlier
        )
    }
}
