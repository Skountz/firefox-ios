// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Foundation

/// Records that the site being loaded asked for a client certificate. The network errors WebKit
/// reports afterwards don't say so, which makes this the only way to explain the failure.
struct ClientCertificateNavigationAttempt: Equatable {
    private static let relatedErrorCodes: Set<Int> = [
        NSURLErrorNetworkConnectionLost,
        NSURLErrorSecureConnectionFailed,
        NSURLErrorClientCertificateRejected,
        NSURLErrorClientCertificateRequired
    ]

    let origin: ClientCertificateOrigin
    let didSendCertificate: Bool

    /// Returns `error` described with a message about client certificates, or `nil` if it isn't related.
    func explain(_ error: NSError, failingURL: URL, certificateSentMessage: String, notSentMessage: String) -> NSError? {
        guard error.domain == NSURLErrorDomain,
              Self.relatedErrorCodes.contains(error.code),
              ClientCertificateOrigin(url: failingURL) == origin
        else { return nil }

        var userInfo = error.userInfo
        userInfo[NSLocalizedDescriptionKey] = didSendCertificate ? certificateSentMessage : notSentMessage
        return NSError(domain: error.domain, code: error.code, userInfo: userInfo)
    }
}
