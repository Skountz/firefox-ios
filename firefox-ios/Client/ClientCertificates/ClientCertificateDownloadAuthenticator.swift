// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Foundation

/// Answers client certificate challenges of the app's own `URLSession`s, which don't share what
/// web views were allowed to send.
struct ClientCertificateDownloadAuthenticator: Sendable {
    let allowedCredential: @MainActor @Sendable (ClientCertificateOrigin) -> URLCredential?

    /// Returns `false`, without calling `completionHandler`, for any other kind of challenge.
    func respond(
        to challenge: URLAuthenticationChallenge,
        completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) -> Bool {
        let space = challenge.protectionSpace
        guard space.authenticationMethod == NSURLAuthenticationMethodClientCertificate else { return false }

        let origin = ClientCertificateOrigin(host: space.host, port: space.port)
        Task { @MainActor in
            if let credential = allowedCredential(origin) {
                completionHandler(.useCredential, credential)
            } else {
                completionHandler(.performDefaultHandling, nil)
            }
        }
        return true
    }
}

extension ClientCertificateManager {
    /// `nil` unless a certificate may be needed, so that downloads otherwise behave as before.
    func downloadAuthenticator(isPrivate: Bool) -> ClientCertificateDownloadAuthenticator? {
        guard !isPrivate, isAvailable, hasAllowedOrigins else { return nil }
        return ClientCertificateDownloadAuthenticator { [weak self] origin in
            self?.allowedCredential(for: origin)
        }
    }
}
